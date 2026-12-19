//! Uploads: the SHA-1 checksum, the duplicate check, and the streamed upload, in one multipart request or, for a
//! large file on Immich 4.0, in parts.
//!
//! The sequence the mount runs (ARCHITECTURE.md, "Uploads"): SHA-1 over the staging file, then
//! [`Client::bulk_upload_check`] (a trashed duplicate fails there, before any bytes move), then
//! [`Client::upload_asset`]. Immich identifies an Asset by its checksum, so an upload retried after a lost
//! answer comes back as a duplicate of the first, never as a second Asset; that is why uploads are retried.
//!
//! A file larger than [`PART_SIZE`] goes to v4's resumable uploads (`/uploads`, the IETF's resumable uploads for
//! HTTP; Alpha in v4): `POST /uploads` with no bytes opens it (or answers a duplicate at once), and each part is a
//! `PATCH` at the offset the server's copy ends at, so a dropped connection costs one part, not the file, and no
//! request is larger than a part. A server without them answers 404, and the file goes in one request after all.
//!
//! Wire details of the multipart upload (as of v3.3.5; adapted from immich-rs `upload.rs`):
//! - required multipart fields are `assetData`, `fileCreatedAt` and `fileModifiedAt`; the text fields go first
//! - the `filename` text field carries the real UTF-8 name, because a multipart part's own file name does not
//!   survive non-ASCII characters reliably; the server lets the field override the part
//! - `deviceAssetId` and `deviceId` are not sent: no supported version reads them
//! - the file is streamed with its length, never read into memory; the checksum goes in `x-immich-checksum`
//! - 201 `created` is a new Asset; 200 `duplicate` returns the existing id, and if that Asset is in the trash it
//!   **stays** trashed, so the outcome says so
//! - checksums are accepted as hex or base64; Assets carry base64

use std::fmt::Write as _;
use std::io::SeekFrom;
use std::path::Path;
use std::time::Duration;

use base64::Engine;
use bytes::Bytes;
use chrono::{DateTime, Utc};
use reqwest::header::{HeaderMap, CONTENT_LENGTH, CONTENT_TYPE, LOCATION};
use reqwest::multipart::{Form, Part};
use reqwest::{Method, Request, Response, StatusCode};
use serde::Deserialize;
use serde_json::json;
use sha1::{Digest, Sha1};
use tokio::io::{AsyncRead, AsyncReadExt, AsyncSeekExt};

use crate::asset::non_blank;
use crate::client::{check, read_json, Client, REQUEST_TIMEOUT};
use crate::dates::format_utc;
use crate::error::{from_transport, ApiError, RequestShape};

/// How much of the file is read per step, both for hashing and for streaming.
const CHUNK_SIZE: usize = 256 * 1024;

/// A file larger than this goes to a resumable upload in parts of at most this size, where the server takes them:
/// under a proxy's limit on one request (Cloudflare's is 100 MB), and resumed from the server's copy after a dropped
/// connection rather than sent again from the start. A smaller file goes in one request, on every version.
pub(crate) const PART_SIZE: u64 = 50 * 1024 * 1024;

/// How many times in a row a part may fail before the upload does; before each try the server says where its copy
/// ends.
const PART_ATTEMPTS: u32 = 5;

/// A SHA-1 digest, as Immich uses to recognise identical files.
#[derive(Clone, Copy, PartialEq, Eq, Hash)]
pub struct Sha1Checksum([u8; 20]);

impl std::fmt::Debug for Sha1Checksum {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(formatter, "Sha1Checksum({})", self.to_hex())
    }
}

impl Sha1Checksum {
    /// The checksum of some bytes.
    pub fn of_bytes(bytes: &[u8]) -> Sha1Checksum {
        Sha1Checksum(Sha1::digest(bytes).into())
    }

    /// The checksum of a file, read in chunks.
    pub async fn of_file(path: &Path) -> Result<Sha1Checksum, ApiError> {
        let mut file = tokio::fs::File::open(path)
            .await
            .map_err(|error| local_file_error(path, &error))?;
        let mut hasher = Sha1::new();
        let mut buffer = vec![0u8; CHUNK_SIZE];
        loop {
            let read = file
                .read(&mut buffer)
                .await
                .map_err(|error| local_file_error(path, &error))?;
            if read == 0 {
                break;
            }
            hasher.update(&buffer[..read]);
        }
        Ok(Sha1Checksum(hasher.finalize().into()))
    }

    /// The form Immich reports on Assets: base64, 28 characters.
    pub fn to_base64(&self) -> String {
        base64::engine::general_purpose::STANDARD.encode(self.0)
    }

    /// Lowercase hex, 40 characters.
    pub fn to_hex(&self) -> String {
        self.0.iter().map(|byte| format!("{byte:02x}")).collect()
    }

    /// The raw digest.
    pub fn as_bytes(&self) -> &[u8; 20] {
        &self.0
    }
}

fn local_file_error(path: &Path, error: &std::io::Error) -> ApiError {
    ApiError::LocalFile(format!("{}: {error}", path.display()))
}

/// How an upload ended.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum UploadOutcome {
    /// A new Asset, with its id.
    Created(String),
    /// The library already had these bytes ("Already in library"). `trashed` is true when that Asset is in the
    /// trash, where it stays: the user must restore it to see it.
    Duplicate { id: String, trashed: bool },
}

/// What the server would do with a file, judged by its checksum alone.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum UploadCheck {
    /// Not in the library yet: upload it.
    Accept,
    /// Already in the library, possibly in the trash.
    Duplicate { asset_id: String, trashed: bool },
    /// Refused for another reason, verbatim (`unsupported-format`, or something newer).
    Reject { reason: String },
}

#[derive(Deserialize, Default)]
#[serde(default)]
struct UploadAnswerWire {
    id: Option<String>,
    status: Option<String>,
}

#[derive(Deserialize, Default)]
#[serde(default)]
struct BulkCheckAnswerWire {
    results: Vec<BulkCheckResultWire>,
}

#[derive(Deserialize, Default)]
#[serde(default, rename_all = "camelCase")]
struct BulkCheckResultWire {
    id: Option<String>,
    action: Option<String>,
    reason: Option<String>,
    asset_id: Option<String>,
    is_trashed: Option<bool>,
}

impl BulkCheckResultWire {
    fn into_check(self) -> Result<UploadCheck, ApiError> {
        match (self.action.as_deref(), self.reason.as_deref()) {
            (Some("accept"), _) => Ok(UploadCheck::Accept),
            (Some("reject"), Some("duplicate")) => Ok(UploadCheck::Duplicate {
                asset_id: non_blank(self.asset_id).ok_or_else(|| {
                    ApiError::Protocol("a duplicate in the upload check without an asset id".to_owned())
                })?,
                trashed: self.is_trashed.unwrap_or(false),
            }),
            (Some("reject"), reason) => Ok(UploadCheck::Reject {
                reason: reason.unwrap_or("unknown").to_owned(),
            }),
            (action, _) => Err(ApiError::Protocol(format!(
                "an upload check result with action {action:?}"
            ))),
        }
    }
}

/// Match bulk-check results to the checksums sent, by the index we used as each item's id.
fn into_checks(answer: BulkCheckAnswerWire, sent: usize) -> Result<Vec<UploadCheck>, ApiError> {
    let mut checks: Vec<Option<UploadCheck>> = vec![None; sent];
    for result in answer.results {
        let index = result
            .id
            .as_deref()
            .and_then(|id| id.parse::<usize>().ok())
            .filter(|index| *index < sent)
            .ok_or_else(|| ApiError::Protocol(format!("an upload check result for unknown item {:?}", result.id)))?;
        checks[index] = Some(result.into_check()?);
    }
    checks
        .into_iter()
        .enumerate()
        .map(|(index, check)| {
            check.ok_or_else(|| ApiError::Protocol(format!("the upload check left out item {index}")))
        })
        .collect()
}

pub(crate) const ENDPOINTS: &[crate::wire::Endpoint] = crate::wire::endpoints![
    POST "/assets/bulk-upload-check" "asset.upload",
    POST "/assets" "asset.upload",
    POST "/uploads" "asset.upload" since "v4.0.0",
    GET "/uploads/{id}" "asset.upload" since "v4.0.0",
    PATCH "/uploads/{id}" "asset.upload" since "v4.0.0",
    DELETE "/uploads/{id}" "asset.upload" since "v4.0.0",
];

impl Client {
    /// Ask whether files with these checksums (hex or base64) are already in the library
    /// (`POST /assets/bulk-upload-check`). Results come back in the order given. Needs `asset.upload`.
    pub async fn bulk_upload_check(&self, checksums: &[String]) -> Result<Vec<UploadCheck>, ApiError> {
        if checksums.is_empty() {
            return Ok(Vec::new());
        }
        let items: Vec<_> = checksums
            .iter()
            .enumerate()
            .map(|(index, checksum)| json!({ "id": index.to_string(), "checksum": checksum }))
            .collect();
        let answer: BulkCheckAnswerWire = self
            .post_json(&["assets", "bulk-upload-check"], &json!({ "assets": items }))
            .await?;
        into_checks(answer, checksums.len())
    }

    /// Upload the file at `path` as a new Asset named `file_name`: in one streamed multipart request
    /// (`POST /assets`), or, when it is larger than a part ([`Client::with_upload_part_size`]) and the server takes
    /// resumable uploads (v4), in parts (`/uploads`).
    ///
    /// `file_created_at` is the capture date (the server re-reads EXIF anyway); `file_modified_at` becomes the
    /// original's `Last-Modified`. No request timeout applies; bound the call. Needs `asset.upload`.
    ///
    /// A retried attempt whose first try did reach the server comes back as [`UploadOutcome::Duplicate`] of the
    /// Asset that try created. A caller that checked with [`Client::bulk_upload_check`] first (and got
    /// `Accept`) can read a non-trashed duplicate as its own upload.
    pub async fn upload_asset(
        &self,
        path: &Path,
        file_name: &str,
        file_created_at: DateTime<Utc>,
        file_modified_at: DateTime<Utc>,
    ) -> Result<UploadOutcome, ApiError> {
        let checksum = Sha1Checksum::of_file(path).await?;
        let created = format_utc(&file_created_at);
        let modified = format_utc(&file_modified_at);
        let length = tokio::fs::metadata(path)
            .await
            .map_err(|error| local_file_error(path, &error))?
            .len();
        if length > self.upload_part_size() {
            let file = UploadFile { path, length, name: file_name, created: &created, modified: &modified, checksum: &checksum };
            if let Some(answer) = self.upload_in_parts(&file).await? {
                return self.upload_outcome(answer, &checksum).await;
            }
        }
        let response = self
            .execute_with(|| self.upload_request(path, file_name, &created, &modified, &checksum))
            .await?;
        self.upload_outcome(response, &checksum).await
    }

    /// What an upload's answer says: a new Asset, or a duplicate, and whether that one is in the trash.
    async fn upload_outcome(&self, response: Response, checksum: &Sha1Checksum) -> Result<UploadOutcome, ApiError> {
        let response = check(response, RequestShape::Plain).await?;
        let status = response.status();
        let answer: UploadAnswerWire = read_json(response, "assets").await?;
        let id = non_blank(answer.id).ok_or_else(|| ApiError::Protocol("an upload answer without an id".to_owned()))?;
        match (status, answer.status.as_deref()) {
            (_, Some("duplicate")) => {
                let trashed = self.is_trashed_duplicate(checksum).await?;
                Ok(UploadOutcome::Duplicate { id, trashed })
            }
            (StatusCode::CREATED, _) | (_, Some("created")) => Ok(UploadOutcome::Created(id)),
            (status, other) => Err(ApiError::Protocol(format!(
                "an upload answered HTTP {} with status {other:?}",
                status.as_u16()
            ))),
        }
    }

    /// Send a file to a resumable upload, part by part; its answer, or `None` when the server has no resumable
    /// uploads (before v4), so the file goes in one request. A part that fails is tried again from where the server's
    /// copy ends, [`PART_ATTEMPTS`] times in a row at most; an upload that fails for good is cancelled.
    async fn upload_in_parts(&self, file: &UploadFile<'_>) -> Result<Option<Response>, ApiError> {
        let start = self
            .request(Method::POST, &["uploads"])
            .header("repr-digest", format!("sha=:{}:", file.checksum.to_base64()))
            .header("x-immich-asset-data", asset_data(file.name, file.created, file.modified))
            .header("upload-complete", "?0")
            .header("upload-length", file.length.to_string())
            .header(CONTENT_LENGTH, "0")
            .body(Vec::new())
            .timeout(REQUEST_TIMEOUT);
        let started = self.execute(start).await?;
        match started.status() {
            StatusCode::NOT_FOUND => return Ok(None),
            // The library has these bytes already: the answer is the duplicate's.
            StatusCode::OK => return Ok(Some(started)),
            StatusCode::CREATED => {}
            _ => return Err(refusal(started).await),
        }
        let id = started
            .headers()
            .get(LOCATION)
            .and_then(|location| location.to_str().ok())
            .and_then(|location| location.trim_end_matches('/').rsplit('/').next())
            .filter(|id| !id.is_empty())
            .map(str::to_owned)
            .ok_or_else(|| ApiError::Protocol("a resumable upload without its location".to_owned()))?;
        let part_size = part_size(self.upload_part_size(), started.headers());
        let mut offset = 0;
        let mut failures = 0;
        loop {
            let size = part_size.min(file.length - offset);
            let complete = offset + size == file.length;
            let sent = self
                .execute_with(|| self.part_request(file, &id, offset, size, complete))
                .await;
            let error = match sent {
                Ok(response) => match response.status() {
                    StatusCode::OK => return Ok(Some(response)),
                    StatusCode::NO_CONTENT if !complete => {
                        offset = upload_offset(response.headers()).unwrap_or(offset + size);
                        failures = 0;
                        if offset < file.length {
                            continue;
                        }
                        ApiError::Protocol("a resumable upload took every byte but did not finish".to_owned())
                    }
                    // Part of an earlier try arrived: the server says where its copy ends.
                    StatusCode::CONFLICT => match upload_offset(response.headers()) {
                        Some(server) if server <= file.length => {
                            offset = server;
                            failures += 1;
                            if failures < PART_ATTEMPTS {
                                continue;
                            }
                            ApiError::Protocol("a resumable upload kept losing its place".to_owned())
                        }
                        _ => ApiError::Protocol("a resumable upload answered 409 without its offset".to_owned()),
                    },
                    _ => refusal(response).await,
                },
                Err(error) => error,
            };
            failures += 1;
            let worth_again = matches!(error, ApiError::Offline(_) | ApiError::Transient { .. });
            if !worth_again || failures >= PART_ATTEMPTS {
                if !matches!(error, ApiError::NotFound) {
                    self.cancel_upload(&id).await;
                }
                return Err(error);
            }
            tokio::time::sleep(Duration::from_secs(1 << failures.min(4))).await;
            if let Some(server) = self.upload_status(&id).await.filter(|server| *server <= file.length) {
                offset = server;
            }
        }
    }

    /// One attempt at a part: `size` bytes of the file from `offset`, read afresh.
    async fn part_request(
        &self,
        file: &UploadFile<'_>,
        id: &str,
        offset: u64,
        size: u64,
        complete: bool,
    ) -> Result<Request, ApiError> {
        let mut source = tokio::fs::File::open(file.path)
            .await
            .map_err(|error| local_file_error(file.path, &error))?;
        source
            .seek(SeekFrom::Start(offset))
            .await
            .map_err(|error| local_file_error(file.path, &error))?;
        self.request(Method::PATCH, &["uploads", id])
            .header("upload-offset", offset.to_string())
            .header("upload-complete", if complete { "?1" } else { "?0" })
            .header(CONTENT_TYPE, "application/partial-upload")
            .header(CONTENT_LENGTH, size.to_string())
            .body(reqwest::Body::wrap_stream(chunks_of(source.take(size))))
            .build()
            .map_err(|error| from_transport(&error))
    }

    /// Where the server's copy of a resumable upload ends (`GET /uploads/{id}`); `None` when it cannot say.
    async fn upload_status(&self, id: &str) -> Option<u64> {
        let builder = self.request(Method::GET, &["uploads", id]).timeout(REQUEST_TIMEOUT);
        let response = self.execute(builder).await.ok()?;
        response.status().is_success().then(|| upload_offset(response.headers())).flatten()
    }

    /// Cancel a resumable upload that failed, so the server drops what it holds; once, and quietly, as the server
    /// drops an upload left alone anyway (after three days, by default).
    async fn cancel_upload(&self, id: &str) {
        let builder = self.request(Method::DELETE, &["uploads", id]).timeout(REQUEST_TIMEOUT);
        let _ = self.execute_once(builder).await;
    }

    /// Whether the Asset with this checksum is in the trash, from the bulk check (same permission as uploading).
    async fn is_trashed_duplicate(&self, checksum: &Sha1Checksum) -> Result<bool, ApiError> {
        let checks = self.bulk_upload_check(&[checksum.to_base64()]).await?;
        Ok(matches!(checks.first(), Some(UploadCheck::Duplicate { trashed: true, .. })))
    }

    /// One attempt's upload request, with the file opened afresh so a retry streams it from the start.
    async fn upload_request(
        &self,
        path: &Path,
        file_name: &str,
        file_created_at: &str,
        file_modified_at: &str,
        checksum: &Sha1Checksum,
    ) -> Result<Request, ApiError> {
        let file = tokio::fs::File::open(path)
            .await
            .map_err(|error| local_file_error(path, &error))?;
        let length = file
            .metadata()
            .await
            .map_err(|error| local_file_error(path, &error))?
            .len();
        let part = Part::stream_with_length(reqwest::Body::wrap_stream(chunks_of(file)), length)
            .file_name(file_name.to_owned())
            .mime_str("application/octet-stream")
            .map_err(|error| from_transport(&error))?;
        let form = Form::new()
            .text("fileCreatedAt", file_created_at.to_owned())
            .text("fileModifiedAt", file_modified_at.to_owned())
            .text("filename", file_name.to_owned())
            .part("assetData", part);
        self.request(Method::POST, &["assets"])
            .header("x-immich-checksum", checksum.to_base64())
            .multipart(form)
            .build()
            .map_err(|error| from_transport(&error))
    }
}

/// The file a resumable upload sends, and what its start says about it.
struct UploadFile<'a> {
    path: &'a Path,
    length: u64,
    name: &'a str,
    created: &'a str,
    modified: &'a str,
    checksum: &'a Sha1Checksum,
}

/// A reader as a stream of chunks, for a request body that is never held in memory whole.
fn chunks_of<Source: AsyncRead + Unpin + Send + 'static>(
    source: Source,
) -> impl futures_util::Stream<Item = Result<Bytes, std::io::Error>> + Send + 'static {
    futures_util::stream::try_unfold(source, |mut source| async move {
        let mut buffer = vec![0u8; CHUNK_SIZE];
        let read = source.read(&mut buffer).await?;
        if read == 0 {
            return Ok(None);
        }
        buffer.truncate(read);
        Ok(Some((Bytes::from(buffer), source)))
    })
}

/// The error an answer that is not the one wanted stands for.
async fn refusal(response: Response) -> ApiError {
    let status = response.status();
    match check(response, RequestShape::Plain).await {
        Err(error) => error,
        Ok(_) => ApiError::Protocol(format!("a resumable upload answered HTTP {}", status.as_u16())),
    }
}

/// `x-immich-asset-data`, an RFC 9651 dictionary of the file's name and dates.
fn asset_data(file_name: &str, created: &str, modified: &str) -> String {
    format!(
        "original-file-name={}, file-created-at={}, file-modified-at={}",
        structured_string(file_name),
        structured_string(created),
        structured_string(modified)
    )
}

/// Text as an RFC 9651 string, or as a display string (`%"..."`, UTF-8 percent-encoded) when it is not printable
/// ASCII, as Immich asks for a name in any other script.
fn structured_string(text: &str) -> String {
    let printable = |byte: u8| (0x20..=0x7e).contains(&byte);
    if text.bytes().all(printable) {
        return format!("\"{}\"", text.replace('\\', "\\\\").replace('"', "\\\""));
    }
    let mut encoded = String::from("%\"");
    for byte in text.bytes() {
        if byte == b'%' || byte == b'"' || !printable(byte) {
            let _ = write!(encoded, "%{byte:02x}");
        } else {
            encoded.push(char::from(byte));
        }
    }
    encoded.push('"');
    encoded
}

/// How large each part is: ours, within the server's `Upload-Limit` on one request.
fn part_size(ours: u64, headers: &HeaderMap) -> u64 {
    let mut size = ours;
    if let Some(smallest) = upload_limit(headers, "min-append-size") {
        size = size.max(smallest);
    }
    if let Some(largest) = upload_limit(headers, "max-append-size") {
        size = size.min(largest);
    }
    size.max(1)
}

/// One integer of the `Upload-Limit` dictionary.
fn upload_limit(headers: &HeaderMap, key: &str) -> Option<u64> {
    let limits = headers.get("upload-limit")?.to_str().ok()?;
    limits.split(',').find_map(|member| {
        let (name, value) = member.trim().split_once('=')?;
        if name.trim() != key {
            return None;
        }
        value.split(';').next()?.trim().parse().ok()
    })
}

/// The `Upload-Offset` header: how many bytes the server holds.
fn upload_offset(headers: &HeaderMap) -> Option<u64> {
    headers.get("upload-offset")?.to_str().ok()?.trim().parse().ok()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_server::{CannedResponse, FakeServer};

    fn ten_bytes() -> tempfile::NamedTempFile {
        let file = tempfile::Builder::new().suffix(".jpg").tempfile().unwrap();
        std::fs::write(file.path(), b"0123456789").unwrap();
        file
    }

    #[tokio::test]
    async fn a_large_file_goes_in_parts_from_where_the_servers_copy_ends() {
        let id = "8a4e2b4c-1d2f-4a3b-9c8d-0123456789ab";
        let server = FakeServer::start(vec![
            CannedResponse::bytes(201, "text/plain", b"")
                .with_header("location", &format!("/api/uploads/{id}"))
                .with_header("upload-limit", "min-size=1, max-append-size=4, max-age=259200"),
            CannedResponse::bytes(204, "text/plain", b"").with_header("upload-offset", "4"),
            // Two bytes of an earlier try arrived: the server says where its copy ends.
            CannedResponse::bytes(409, "application/problem+json", b"{}").with_header("upload-offset", "6"),
            CannedResponse::json(200, r#"{"id":"asset-1","status":"created"}"#),
        ])
        .await;
        let client = Client::new(&server.url, None, "test").unwrap().with_upload_part_size(8);
        let file = ten_bytes();
        let taken = DateTime::parse_from_rfc3339("2024-01-01T00:00:00Z").unwrap().to_utc();
        let outcome = client.upload_asset(file.path(), "タテ.jpg", taken, taken).await.unwrap();
        assert_eq!(outcome, UploadOutcome::Created("asset-1".to_owned()));
        let requests = server.requests();
        let start = &requests[0];
        assert_eq!((start.method.as_str(), start.target.as_str()), ("POST", "/api/uploads"));
        assert_eq!(start.header("upload-length").as_deref(), Some("10"));
        assert_eq!(start.header("upload-complete").as_deref(), Some("?0"));
        assert_eq!(
            start.header("repr-digest"),
            Some(format!("sha=:{}:", Sha1Checksum::of_bytes(b"0123456789").to_base64()))
        );
        assert!(start.header("x-immich-asset-data").unwrap().starts_with("original-file-name=%\"%e3%82%bf"));
        assert!(start.body.is_empty());
        let parts: Vec<_> = requests[1..]
            .iter()
            .map(|part| {
                assert_eq!((part.method.as_str(), part.target.as_str()), ("PATCH", format!("/api/uploads/{id}").as_str()));
                assert_eq!(part.header("content-type").as_deref(), Some("application/partial-upload"));
                (part.header("upload-offset").unwrap(), part.header("upload-complete").unwrap(), part.body_text())
            })
            .collect();
        let expected = [("0", "?0", "0123"), ("4", "?0", "4567"), ("6", "?1", "6789")];
        let expected: Vec<_> = expected.iter().map(|(offset, complete, body)| (offset.to_string(), complete.to_string(), body.to_string())).collect();
        assert_eq!(parts, expected);
    }

    #[tokio::test]
    async fn a_server_without_resumable_uploads_takes_the_file_in_one_request() {
        let server = FakeServer::start(vec![
            CannedResponse::json(404, r#"{"message":"Cannot POST /api/uploads"}"#),
            CannedResponse::json(201, r#"{"id":"asset-1","status":"created"}"#),
        ])
        .await;
        let client = Client::new(&server.url, None, "test").unwrap().with_upload_part_size(4);
        let file = ten_bytes();
        let taken = DateTime::parse_from_rfc3339("2024-01-01T00:00:00Z").unwrap().to_utc();
        let outcome = client.upload_asset(file.path(), "a.jpg", taken, taken).await.unwrap();
        assert_eq!(outcome, UploadOutcome::Created("asset-1".to_owned()));
        let requests = server.requests();
        assert_eq!(requests.len(), 2);
        assert_eq!((requests[1].method.as_str(), requests[1].target.as_str()), ("POST", "/api/assets"));
        assert!(requests[1].body_text().contains("0123456789"));
    }

    #[tokio::test]
    async fn a_refused_part_cancels_the_upload() {
        let id = "8a4e2b4c-1d2f-4a3b-9c8d-0123456789ab";
        let server = FakeServer::start(vec![
            CannedResponse::bytes(201, "text/plain", b"").with_header("location", &format!("/api/uploads/{id}")),
            CannedResponse::json(400, r#"{"message":"File on server does not match provided checksum"}"#),
            CannedResponse::bytes(204, "text/plain", b""),
        ])
        .await;
        let client = Client::new(&server.url, None, "test").unwrap().with_upload_part_size(8);
        let file = ten_bytes();
        let taken = DateTime::parse_from_rfc3339("2024-01-01T00:00:00Z").unwrap().to_utc();
        assert!(client.upload_asset(file.path(), "a.jpg", taken, taken).await.is_err());
        let requests = server.requests();
        let methods: Vec<_> = requests.iter().map(|request| request.method.as_str()).collect();
        assert_eq!(methods, ["POST", "PATCH", "DELETE"]);
        assert_eq!(requests[2].target, format!("/api/uploads/{id}"));
    }

    #[test]
    fn checksums_in_both_encodings() {
        let checksum = Sha1Checksum::of_bytes(b"abc");
        assert_eq!(checksum.to_hex(), "a9993e364706816aba3e25717850c26c9cd0d89d");
        assert_eq!(checksum.to_base64(), "qZk+NkcGgWq6PiVxeFDCbJzQ2J0=");
        assert_eq!(checksum.to_base64().len(), 28);
    }

    #[tokio::test]
    async fn file_checksum_matches_bytes_checksum() {
        let path = std::env::temp_dir().join(format!("immich-api-checksum-{}", std::process::id()));
        let content: Vec<u8> = (0..(CHUNK_SIZE * 2 + 17)).map(|index| (index % 251) as u8).collect();
        tokio::fs::write(&path, &content).await.unwrap();
        let from_file = Sha1Checksum::of_file(&path).await.unwrap();
        tokio::fs::remove_file(&path).await.unwrap();
        assert_eq!(from_file, Sha1Checksum::of_bytes(&content));
    }

    #[tokio::test]
    async fn a_missing_file_is_a_local_file_error() {
        let error = Sha1Checksum::of_file(Path::new("/nonexistent/immich-api/x.jpg"))
            .await
            .unwrap_err();
        assert!(matches!(error, ApiError::LocalFile(_)), "{error:?}");
    }

    #[test]
    fn bulk_check_results_map_back_in_order() {
        let answer = r#"{"results":[
            {"id":"1","action":"reject","reason":"duplicate","assetId":"a-trashed","isTrashed":true},
            {"id":"0","action":"accept"},
            {"id":"2","action":"reject","reason":"duplicate","assetId":"a-live","isTrashed":false},
            {"id":"3","action":"reject","reason":"unsupported-format"}]}"#;
        let checks = into_checks(serde_json::from_str(answer).unwrap(), 4).unwrap();
        assert_eq!(
            checks,
            [
                UploadCheck::Accept,
                UploadCheck::Duplicate {
                    asset_id: "a-trashed".to_owned(),
                    trashed: true
                },
                UploadCheck::Duplicate {
                    asset_id: "a-live".to_owned(),
                    trashed: false
                },
                UploadCheck::Reject {
                    reason: "unsupported-format".to_owned()
                },
            ]
        );
    }

    #[test]
    fn bulk_check_with_a_missing_result_is_an_error() {
        let answer = r#"{"results":[{"id":"0","action":"accept"}]}"#;
        assert!(matches!(
            into_checks(serde_json::from_str(answer).unwrap(), 2),
            Err(ApiError::Protocol(_))
        ));
    }

    #[test]
    fn names_go_as_strings_or_display_strings() {
        assert_eq!(structured_string("IMG_1.JPG"), "\"IMG_1.JPG\"");
        assert_eq!(structured_string(r#"a "b" \c.jpg"#), r#""a \"b\" \\c.jpg""#);
        assert_eq!(structured_string("タテ.jpg"), "%\"%e3%82%bf%e3%83%86.jpg\"");
        assert_eq!(structured_string("50% \"off\" é.jpg"), "%\"50%25 %22off%22 %c3%a9.jpg\"");
        assert_eq!(
            asset_data("a.jpg", "2024-01-01T00:00:00.000Z", "2024-01-02T00:00:00.000Z"),
            "original-file-name=\"a.jpg\", file-created-at=\"2024-01-01T00:00:00.000Z\", \
             file-modified-at=\"2024-01-02T00:00:00.000Z\""
        );
    }

    #[test]
    fn parts_keep_within_the_servers_limits() {
        let mut headers = HeaderMap::new();
        assert_eq!(part_size(PART_SIZE, &headers), PART_SIZE);
        headers.insert("upload-limit", "max-size=1000000000, min-size=1, max-append-size=1000, max-age=259200".parse().unwrap());
        assert_eq!(upload_limit(&headers, "max-age"), Some(259_200));
        assert_eq!(part_size(PART_SIZE, &headers), 1000);
        headers.insert("upload-limit", "min-size=1, min-append-size=4096".parse().unwrap());
        assert_eq!(part_size(1024, &headers), 4096);
        headers.insert("upload-offset", "123".parse().unwrap());
        assert_eq!(upload_offset(&headers), Some(123));
    }
}
