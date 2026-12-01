//! Content: byte ranges of originals, their size and ETag, and server-made thumbnails.
//!
//! Range requests work on v3.3.5, byte-exact, HEAD included. Quirks handled here:
//! - only single ranges are sent: a multi-range request falls back to 200 with the whole file
//! - a 200 answer to a range request means something on the way ignored `Range`; it is refused (and its body
//!   left unread) rather than downloading a whole video for one block
//! - a range past the end answers **404** with `Content-Range: bytes */<size>`, not 416; that is
//!   [`ApiError::RangeNotSatisfiable`] and means our size is stale. A 404 **without** `Content-Range` is an
//!   unknown Asset ([`ApiError::NotFound`]): `/original` answers 404, not 400, for those
//! - the ETag is weak (`W/"<size hex>-<mtime hex>"`) and is returned verbatim; HTTP forbids weak ETags in
//!   `If-Range`, so callers compare it themselves
//!
//! Whole originals: `download_original` streams one into a file, for a platform that asks for whole files (the
//! macOS edition's File Provider). It has no limit on the whole download, which for a long video takes minutes, only
//! on the wait for the answer and on a stall.
//!
//! Videos as a player reads them: `video_playback_range` fetches one range whole, and `video_playback_stream` hands
//! over a range as it arrives, from one request, with the same limits as a whole download: a player that reads a range
//! at its own pace (a paused video, say) holds it as long as it likes.
//!
//! Thumbnails: `thumbnail` is a WebP with a 250 px short side, `preview` a JPEG with a 1440 px short side.
//! `fullsize` redirects to the original for JPEG sources, so it is not offered.

use std::path::Path;
use std::time::Duration;

use bytes::Bytes;
use reqwest::header::{CONTENT_LENGTH, CONTENT_RANGE, CONTENT_TYPE, ETAG, RANGE};
use reqwest::{Method, Response, StatusCode};
use tokio::io::AsyncWriteExt;

use crate::client::{check, header_text, Client, REQUEST_TIMEOUT};
use crate::error::{from_transport, ApiError, RequestShape};

/// How long a whole download may wait for its next bytes before it fails.
const DOWNLOAD_STALL_LIMIT: Duration = Duration::from_secs(60);

/// Some bytes of an original.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RangeResponse {
    /// The bytes from the requested start. Shorter than asked when the range runs past the end of the file.
    pub bytes: Bytes,
    /// The size of the whole original, from `Content-Range`.
    pub total_size: u64,
    /// The original's (weak) ETag, verbatim.
    pub etag: Option<String>,
}

/// Part of a video's playback file, handed over as it arrives ([`Client::video_playback_stream`]).
#[derive(Debug)]
pub struct PlaybackStream {
    response: Response,
    /// The first byte's offset in the file.
    pub first: u64,
    /// The last byte's offset in the file: the range asked for, or the file's end where that comes first.
    pub last: u64,
    /// The size of the whole file.
    pub total_size: u64,
    /// The file's media type as the server gives it (`video/mp4`, say).
    pub content_type: Option<String>,
}

impl PlaybackStream {
    /// The next bytes, `None` once the range has come whole. A minute without bytes is [`ApiError::Transient`]; a
    /// range that ends short is an error from the connection.
    pub async fn next_chunk(&mut self) -> Result<Option<Bytes>, ApiError> {
        tokio::time::timeout(DOWNLOAD_STALL_LIMIT, self.response.chunk())
            .await
            .map_err(|_| ApiError::Transient { retry_after: None })?
            .map_err(|error| from_transport(&error))
    }
}

/// Which server-made thumbnail to fetch.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum ThumbnailSize {
    /// WebP, 250 px on the short side.
    Thumbnail,
    /// JPEG, 1440 px on the short side, never upscaled.
    Preview,
}

impl ThumbnailSize {
    fn as_str(self) -> &'static str {
        match self {
            ThumbnailSize::Thumbnail => "thumbnail",
            ThumbnailSize::Preview => "preview",
        }
    }
}

/// `bytes <first>-<last>/<total>` as numbers.
fn parse_content_range(text: &str) -> Option<(u64, u64, u64)> {
    let range = text.trim().strip_prefix("bytes ")?;
    let (span, total) = range.split_once('/')?;
    let (first, last) = span.split_once('-')?;
    let (first, last, total) = (first.trim().parse().ok()?, last.trim().parse().ok()?, total.trim().parse().ok()?);
    (first <= last && last < total).then_some((first, last, total))
}

/// Check a 206 answer against what was asked.
fn validate_partial(
    start: u64,
    end_inclusive: u64,
    content_range: Option<&str>,
    body_length: usize,
) -> Result<u64, ApiError> {
    let text = content_range.ok_or_else(|| ApiError::Protocol("a 206 answer without Content-Range".to_owned()))?;
    let (first, last, total) = parse_content_range(text)
        .ok_or_else(|| ApiError::Protocol(format!("an unreadable Content-Range `{text}`")))?;
    if first != start || last > end_inclusive {
        return Err(ApiError::Protocol(format!(
            "asked for bytes {start}-{end_inclusive}, got `{text}`"
        )));
    }
    if body_length as u64 != last - first + 1 {
        return Err(ApiError::Protocol(format!(
            "`{text}` announced, but {body_length} bytes arrived"
        )));
    }
    Ok(total)
}

pub(crate) const ENDPOINTS: &[crate::wire::Endpoint] = crate::wire::endpoints![
    GET "/assets/{id}/original" "asset.download",
    GET "/assets/{id}/thumbnail" "asset.view",
    GET "/assets/{id}/video/playback" "asset.view",
];

impl Client {
    /// Bytes `start..=end_inclusive` of an Asset's original (`GET /assets/{id}/original` with `Range`).
    ///
    /// Errors: [`ApiError::RangeNotSatisfiable`] when `start` is past the end (refetch the size), and
    /// [`ApiError::NotFound`] when the Asset is gone.
    /// Needs `asset.download`.
    pub async fn original_range(&self, id: &str, start: u64, end_inclusive: u64) -> Result<RangeResponse, ApiError> {
        self.fetch_range(&["assets", id, "original"], start, end_inclusive).await
    }

    /// Bytes `start..=end_inclusive` of a video as Immich plays it (`GET /assets/{id}/video/playback` with
    /// `Range`): the transcoded version when the server made one, else the original. For a player that reads
    /// ranges. Needs `asset.view`.
    pub async fn video_playback_range(&self, id: &str, start: u64, end_inclusive: u64) -> Result<RangeResponse, ApiError> {
        self.fetch_range(&["assets", id, "video", "playback"], start, end_inclusive).await
    }

    /// A video as Immich plays it, from byte `start` to `end_inclusive` (the file's end when `None`), as it arrives
    /// (`GET /assets/{id}/video/playback` with `Range`): for a player that asks for a range and reads it at its own
    /// pace. A minute without an answer is [`ApiError::Offline`]; a start past the end is
    /// [`ApiError::RangeNotSatisfiable`]. A whole file where a range from the start was asked for is taken; any other
    /// answer that ignores the range is refused, its body unread. Needs `asset.view`.
    pub async fn video_playback_stream(&self, id: &str, start: u64, end_inclusive: Option<u64>) -> Result<PlaybackStream, ApiError> {
        if end_inclusive.is_some_and(|end| end < start) {
            return Err(ApiError::Protocol(format!("an empty range was asked for: {start}-{end_inclusive:?}")));
        }
        let range = match end_inclusive {
            Some(end) => format!("bytes={start}-{end}"),
            None => format!("bytes={start}-"),
        };
        let builder = self.checked_request(Method::GET, &["assets", id, "video", "playback"])?.header(RANGE, range);
        let answer = tokio::time::timeout(DOWNLOAD_STALL_LIMIT, self.execute(builder))
            .await
            .map_err(|_| ApiError::Offline("the server did not answer the video".to_owned()))??;
        let response = check(answer, RequestShape::Ranged).await?;
        let content_type = header_text(&response, CONTENT_TYPE);
        let (first, last, total_size) = if response.status() == StatusCode::PARTIAL_CONTENT {
            let text = header_text(&response, CONTENT_RANGE)
                .ok_or_else(|| ApiError::Protocol("a 206 answer without Content-Range".to_owned()))?;
            let (first, last, total) = parse_content_range(&text)
                .ok_or_else(|| ApiError::Protocol(format!("an unreadable Content-Range `{text}`")))?;
            if first != start || end_inclusive.is_some_and(|end| last > end) {
                return Err(ApiError::Protocol(format!("asked for bytes {start}-{end_inclusive:?}, got `{text}`")));
            }
            (first, last, total)
        } else {
            let whole = header_text(&response, CONTENT_LENGTH).and_then(|text| text.trim().parse::<u64>().ok());
            match whole {
                Some(total) if start == 0 && total > 0 && end_inclusive.is_none_or(|end| end + 1 >= total) => (0, total - 1, total),
                _ => {
                    return Err(ApiError::Protocol(format!(
                        "the server ignored the range request (HTTP {})",
                        response.status().as_u16()
                    )))
                }
            }
        };
        Ok(PlaybackStream { response, first, last, total_size, content_type })
    }

    async fn fetch_range(&self, segments: &[&str], start: u64, end_inclusive: u64) -> Result<RangeResponse, ApiError> {
        if start > end_inclusive {
            return Err(ApiError::Protocol(format!(
                "an empty range was asked for: {start}-{end_inclusive}"
            )));
        }
        let builder = self
            .checked_request(Method::GET, segments)?
            .header(RANGE, format!("bytes={start}-{end_inclusive}"))
            .timeout(REQUEST_TIMEOUT);
        let response = check(self.execute(builder).await?, RequestShape::Ranged).await?;
        if response.status() != StatusCode::PARTIAL_CONTENT {
            // Dropping the response closes the connection without downloading the whole original.
            return Err(ApiError::Protocol(format!(
                "the server ignored the range request (HTTP {})",
                response.status().as_u16()
            )));
        }
        let content_range = header_text(&response, CONTENT_RANGE);
        let etag = header_text(&response, ETAG);
        let bytes = response.bytes().await.map_err(|error| from_transport(&error))?;
        let total_size = validate_partial(start, end_inclusive, content_range.as_deref(), bytes.len())?;
        Ok(RangeResponse {
            bytes,
            total_size,
            etag,
        })
    }

    /// The size and (weak) ETag of an Asset's original, without downloading it (`HEAD /assets/{id}/original`).
    /// Needs `asset.download`.
    pub async fn original_head(&self, id: &str) -> Result<(u64, Option<String>), ApiError> {
        let builder = self
            .request(Method::HEAD, &["assets", id, "original"])
            .timeout(REQUEST_TIMEOUT);
        let response = check(self.execute(builder).await?, RequestShape::Plain).await?;
        let total_size = header_text(&response, CONTENT_LENGTH)
            .and_then(|text| text.trim().parse::<u64>().ok())
            .ok_or_else(|| ApiError::Protocol("HEAD of an original without a Content-Length".to_owned()))?;
        Ok((total_size, header_text(&response, ETAG)))
    }

    /// An Asset's whole original, written to `destination` as it arrives (`GET /assets/{id}/original`). Returns the
    /// number of bytes written. A minute without an answer is [`ApiError::Offline`]; a minute without bytes, or fewer
    /// bytes than announced, is [`ApiError::Transient`], since the server did answer. On any failure the file may hold
    /// part of the original, and the caller removes it.
    /// Needs `asset.download`.
    pub async fn download_original(&self, id: &str, destination: &Path) -> Result<u64, ApiError> {
        let builder = self.request(Method::GET, &["assets", id, "original"]);
        self.download_to(builder, destination).await
    }

    /// Send a request whose answer is a file, and write the file to `destination` as it arrives.
    pub(crate) async fn download_to(&self, builder: reqwest::RequestBuilder, destination: &Path) -> Result<u64, ApiError> {
        let answer = tokio::time::timeout(DOWNLOAD_STALL_LIMIT, self.execute(builder))
            .await
            .map_err(|_| ApiError::Offline("the server did not answer the download".to_owned()))??;
        let mut response = check(answer, RequestShape::Plain).await?;
        let expected = header_text(&response, CONTENT_LENGTH).and_then(|text| text.trim().parse::<u64>().ok());
        let local = |error: std::io::Error| ApiError::LocalFile(format!("{}: {error}", destination.display()));
        let mut file = tokio::fs::File::create(destination).await.map_err(local)?;
        let mut written = 0u64;
        loop {
            let chunk = tokio::time::timeout(DOWNLOAD_STALL_LIMIT, response.chunk())
                .await
                .map_err(|_| ApiError::Transient { retry_after: None })?
                .map_err(|error| from_transport(&error))?;
            let Some(chunk) = chunk else { break };
            file.write_all(&chunk).await.map_err(local)?;
            written += chunk.len() as u64;
        }
        file.flush().await.map_err(local)?;
        if expected.is_some_and(|expected| expected != written) {
            return Err(ApiError::Transient { retry_after: None });
        }
        Ok(written)
    }

    /// A server-made thumbnail and its content type (`GET /assets/{id}/thumbnail?size=...`).
    /// Needs `asset.view`.
    pub async fn thumbnail(&self, id: &str, size: ThumbnailSize) -> Result<(Bytes, String), ApiError> {
        let media = self.get_media(&["assets", id, "thumbnail"], &[("size", size.as_str())]).await?;
        Ok((media.bytes, media.content_type))
    }

    /// [`Client::thumbnail`] as Immich's web app shows the Asset, its edits applied (turned, cropped): `edited=true`.
    /// Without it Immich serves the unedited picture, which is what the drive wants, its files being the originals.
    /// Needs `asset.view`.
    pub async fn edited_thumbnail(&self, id: &str, size: ThumbnailSize) -> Result<(Bytes, String), ApiError> {
        let media = self.get_media(&["assets", id, "thumbnail"], &[("size", size.as_str()), ("edited", "true")]).await?;
        Ok((media.bytes, media.content_type))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_server::{CannedResponse, FakeServer};

    #[test]
    fn content_range_parses() {
        assert_eq!(parse_content_range("bytes 0-4095/1376749"), Some((0, 4095, 1_376_749)));
        assert_eq!(parse_content_range("bytes */1376749"), None);
        assert_eq!(parse_content_range("bytes 10-5/100"), None);
        assert_eq!(parse_content_range("bytes 0-100/100"), None);
    }

    #[test]
    fn partial_answers_are_checked() {
        assert_eq!(validate_partial(0, 4095, Some("bytes 0-4095/1376749"), 4096), Ok(1_376_749));
        // A range straddling the end comes back short, which is fine.
        assert_eq!(validate_partial(1_000_000, 1_999_999, Some("bytes 1000000-1012519/1012520"), 12_520), Ok(1_012_520));
        assert!(validate_partial(0, 4095, Some("bytes 1-4095/1376749"), 4095).is_err());
        assert!(validate_partial(0, 4095, Some("bytes 0-4095/1376749"), 100).is_err());
        assert!(validate_partial(0, 4095, None, 4096).is_err());
    }

    #[tokio::test]
    async fn range_request_returns_bytes_size_and_etag() {
        let server = FakeServer::start(vec![CannedResponse::bytes(206, "image/jpeg", b"\xff\xd8\xff\xe0")
            .with_header("content-range", "bytes 0-3/1012520")
            .with_header("etag", "W/\"f7328-196689abeb0\"")])
        .await;
        let client = Client::new(&server.url, None, "test").unwrap();
        let range = client.original_range("asset-1", 0, 3).await.unwrap();
        assert_eq!(&range.bytes[..], b"\xff\xd8\xff\xe0");
        assert_eq!(range.total_size, 1_012_520);
        assert_eq!(range.etag.as_deref(), Some("W/\"f7328-196689abeb0\""));
        let request = &server.requests()[0];
        assert_eq!(request.target, "/api/assets/asset-1/original");
        assert_eq!(request.header("range").as_deref(), Some("bytes=0-3"));
    }

    #[tokio::test]
    async fn range_past_the_end_is_range_not_satisfiable() {
        let server = FakeServer::start(vec![
            CannedResponse::json(404, r#"{"message":"Not Found"}"#).with_header("content-range", "bytes */1012520")
        ])
        .await;
        let client = Client::new(&server.url, None, "test").unwrap();
        let error = client.original_range("asset-1", 99_999_999, 100_000_000).await.unwrap_err();
        assert_eq!(error, ApiError::RangeNotSatisfiable);
    }

    #[tokio::test]
    async fn unknown_asset_on_a_range_is_not_found() {
        let server = FakeServer::start(vec![CannedResponse::json(404, r#"{"message":"Not Found"}"#)]).await;
        let client = Client::new(&server.url, None, "test").unwrap();
        let error = client.original_range("gone", 0, 10).await.unwrap_err();
        assert_eq!(error, ApiError::NotFound);
    }

    #[tokio::test]
    async fn an_ignored_range_is_refused() {
        let server = FakeServer::start(vec![CannedResponse::bytes(200, "image/jpeg", b"whole file")]).await;
        let client = Client::new(&server.url, None, "test").unwrap();
        let error = client.original_range("asset-1", 0, 3).await.unwrap_err();
        assert!(matches!(error, ApiError::Protocol(_)), "{error:?}");
    }

    /// Every byte a playback stream hands over.
    async fn read_whole(mut stream: PlaybackStream) -> Vec<u8> {
        let mut bytes = Vec::new();
        while let Some(chunk) = stream.next_chunk().await.unwrap() {
            bytes.extend_from_slice(&chunk);
        }
        bytes
    }

    #[tokio::test]
    async fn a_playback_stream_starts_where_it_was_asked_to() {
        let server = FakeServer::start(vec![
            CannedResponse::bytes(206, "video/mp4", b"456789").with_header("content-range", "bytes 4-9/10")
        ])
        .await;
        let client = Client::new(&server.url, None, "test").unwrap();
        let stream = client.video_playback_stream("video-1", 4, None).await.unwrap();
        assert_eq!((stream.first, stream.last, stream.total_size), (4, 9, 10));
        assert_eq!(stream.content_type.as_deref(), Some("video/mp4"));
        assert_eq!(read_whole(stream).await, b"456789");
        let request = &server.requests()[0];
        assert_eq!(request.target, "/api/assets/video-1/video/playback");
        assert_eq!(request.header("range").as_deref(), Some("bytes=4-"));
    }

    #[tokio::test]
    async fn a_playback_stream_asks_for_a_closed_range() {
        let server = FakeServer::start(vec![
            CannedResponse::bytes(206, "video/mp4", b"23").with_header("content-range", "bytes 2-3/10")
        ])
        .await;
        let client = Client::new(&server.url, None, "test").unwrap();
        let stream = client.video_playback_stream("video-1", 2, Some(3)).await.unwrap();
        assert_eq!((stream.first, stream.last, stream.total_size), (2, 3, 10));
        assert_eq!(server.requests()[0].header("range").as_deref(), Some("bytes=2-3"));
    }

    #[tokio::test]
    async fn a_whole_file_is_taken_for_a_stream_from_the_start_only() {
        let server = FakeServer::start(vec![
            CannedResponse::bytes(200, "video/mp4", b"0123456789"),
            CannedResponse::bytes(200, "video/mp4", b"0123456789"),
        ])
        .await;
        let client = Client::new(&server.url, None, "test").unwrap();
        let stream = client.video_playback_stream("video-1", 0, None).await.unwrap();
        assert_eq!((stream.first, stream.last, stream.total_size), (0, 9, 10));
        assert_eq!(read_whole(stream).await, b"0123456789");
        let error = client.video_playback_stream("video-1", 4, None).await.unwrap_err();
        assert!(matches!(error, ApiError::Protocol(_)), "{error:?}");
    }

    #[tokio::test]
    async fn a_playback_stream_past_the_end_is_range_not_satisfiable() {
        let server = FakeServer::start(vec![
            CannedResponse::json(404, r#"{"message":"Not Found"}"#).with_header("content-range", "bytes */10")
        ])
        .await;
        let client = Client::new(&server.url, None, "test").unwrap();
        let error = client.video_playback_stream("video-1", 10, None).await.unwrap_err();
        assert_eq!(error, ApiError::RangeNotSatisfiable);
    }

    #[tokio::test]
    async fn a_playback_stream_from_another_start_is_refused() {
        let server = FakeServer::start(vec![
            CannedResponse::bytes(206, "video/mp4", b"0123").with_header("content-range", "bytes 0-3/10")
        ])
        .await;
        let client = Client::new(&server.url, None, "test").unwrap();
        let error = client.video_playback_stream("video-1", 4, None).await.unwrap_err();
        assert!(matches!(error, ApiError::Protocol(_)), "{error:?}");
    }

    #[tokio::test]
    async fn a_whole_original_is_written_to_the_file() {
        let server = FakeServer::start(vec![CannedResponse::bytes(200, "image/jpeg", b"\xff\xd8 a whole photo")]).await;
        let client = Client::new(&server.url, None, "test").unwrap();
        let directory = tempfile::tempdir().unwrap();
        let destination = directory.path().join("original");
        assert_eq!(client.download_original("asset-1", &destination).await.unwrap(), 16);
        assert_eq!(std::fs::read(&destination).unwrap(), b"\xff\xd8 a whole photo");
        let request = &server.requests()[0];
        assert_eq!(request.target, "/api/assets/asset-1/original");
        assert_eq!(request.header("range"), None, "a whole download asks for no range");
    }

    #[tokio::test]
    async fn thumbnails_return_their_content_type() {
        let server = FakeServer::start(vec![CannedResponse::bytes(200, "image/webp", b"RIFF")]).await;
        let client = Client::new(&server.url, None, "test").unwrap();
        let (bytes, content_type) = client.thumbnail("asset-1", ThumbnailSize::Thumbnail).await.unwrap();
        assert_eq!(&bytes[..], b"RIFF");
        assert_eq!(content_type, "image/webp");
        assert_eq!(server.requests()[0].target, "/api/assets/asset-1/thumbnail?size=thumbnail");
    }

    #[tokio::test]
    async fn the_drive_asks_for_the_unedited_picture_and_a_gallery_for_the_edited_one() {
        let server = FakeServer::start(vec![CannedResponse::bytes(200, "image/jpeg", b"\xff\xd8"), CannedResponse::bytes(200, "image/jpeg", b"\xff\xd8")]).await;
        let client = Client::new(&server.url, None, "test").unwrap();
        client.thumbnail("asset-1", ThumbnailSize::Preview).await.unwrap();
        client.edited_thumbnail("asset-1", ThumbnailSize::Preview).await.unwrap();
        let targets: Vec<String> = server.requests().into_iter().map(|request| request.target).collect();
        assert_eq!(targets, ["/api/assets/asset-1/thumbnail?size=preview", "/api/assets/asset-1/thumbnail?size=preview&edited=true"]);
    }
}
