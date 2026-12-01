//! The loopback server videos stream through under GTK 4.20 and older (`video_stream`; ARCHITECTURE.md, "Videos
//! stream through the window's own client"). That GTK's player takes only an address and connects by itself, with
//! GStreamer's `souphttpsrc`, without the credential and without the certificate's pin, so the window serves each
//! video on the loopback, on a port of its own, and fetches every range GStreamer asks for from Immich through its
//! client: playback starts with the first bytes, and a seek asks for the range it needs.
//!
//! Only what this window hands out is served: each video it plays gets an address of its own, a random token of 256
//! bits under `http://127.0.0.1:<port>/`, which only the player is given, and the newest few stay. Anything else is
//! 404. One request per connection, as GStreamer's `souphttpsrc` asks: `GET` and `HEAD`, with or without a single
//! `Range: bytes=<first>-[<last>]`, answered with `206 Partial Content` (or `200` without a range), `Content-Range`,
//! `Content-Length`, `Accept-Ranges: bytes` and the playback file's type.

use std::collections::VecDeque;
use std::net::Ipv4Addr;
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;

use immich_api::{ApiError, Client};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::{TcpListener, TcpStream};

/// How many videos keep their address: the one playing and the few before it, whose players may still ask.
const KEPT: usize = 8;
/// The most a request's head may take, and how long it may take to come.
const HEAD_LIMIT: usize = 16 * 1024;
const HEAD_WAIT: Duration = Duration::from_secs(10);

/// The videos handed out, newest last: their token, the client that fetches them, and the asset.
type Videos = Mutex<VecDeque<(String, Client, String)>>;

struct Server {
    port: u16,
    videos: Arc<Videos>,
}

static SERVER: OnceLock<Result<Server, String>> = OnceLock::new();

/// Listen on the loopback, on a port the system picks, for as long as the window runs.
fn start() -> Result<Server, String> {
    let failed = |error: std::io::Error| format!("the video server could not start: {error}");
    let listener = std::net::TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).map_err(failed)?;
    listener.set_nonblocking(true).map_err(failed)?;
    let port = listener.local_addr().map_err(failed)?.port();
    let runtime = crate::tasks::runtime();
    let listener = {
        let _entered = runtime.enter();
        TcpListener::from_std(listener).map_err(failed)?
    };
    let videos = Arc::new(Videos::default());
    runtime.spawn(accept(listener, videos.clone()));
    Ok(Server { port, videos })
}

/// The address GStreamer plays the video `id` from, fetched through `client`.
pub fn address(client: &Client, id: &str) -> Result<String, String> {
    let server = SERVER.get_or_init(start).as_ref().map_err(Clone::clone)?;
    let mut bytes = [0u8; 32];
    getrandom::fill(&mut bytes).map_err(|error| error.to_string())?;
    let token: String = bytes.iter().map(|byte| format!("{byte:02x}")).collect();
    let mut videos = server.videos.lock().expect("videos lock");
    if videos.len() == KEPT {
        videos.pop_front();
    }
    videos.push_back((token.clone(), client.clone(), id.to_owned()));
    Ok(format!("http://127.0.0.1:{}/{token}", server.port))
}

/// Forget every address handed out (signing out), so none fetches through that account's client again.
pub fn forget() {
    if let Some(Ok(server)) = SERVER.get() {
        server.videos.lock().expect("videos lock").clear();
    }
}

async fn accept(listener: TcpListener, videos: Arc<Videos>) {
    loop {
        match listener.accept().await {
            Ok((connection, _)) => {
                tokio::spawn(serve(connection, videos.clone()));
            }
            // Out of descriptors, say: wait a moment rather than spin.
            Err(_) => tokio::time::sleep(Duration::from_millis(100)).await,
        }
    }
}

/// What a request asks for.
#[derive(Debug, PartialEq, Eq)]
struct Request {
    head_only: bool,
    token: String,
    /// The first byte and, if given, the last; `None` for the whole file.
    range: Option<(u64, Option<u64>)>,
}

/// Read a request's head: its request line and headers, up to the empty line.
async fn read_head(connection: &mut TcpStream) -> Option<String> {
    let mut head = Vec::new();
    let mut buffer = [0u8; 2048];
    while !head.windows(4).any(|window| window == b"\r\n\r\n") {
        let read = connection.read(&mut buffer).await.ok()?;
        if read == 0 || head.len() + read > HEAD_LIMIT {
            return None;
        }
        head.extend_from_slice(&buffer[..read]);
    }
    String::from_utf8(head).ok()
}

/// The method, the token in the path, and a single byte range; `Err` with the status that answers anything else.
fn parse_request(head: &str) -> Result<Request, u16> {
    let mut lines = head.split("\r\n");
    let mut request_line = lines.next().unwrap_or_default().split(' ');
    let head_only = match request_line.next() {
        Some("GET") => false,
        Some("HEAD") => true,
        _ => return Err(405),
    };
    let target = request_line.next().ok_or(400u16)?;
    let token = target
        .strip_prefix('/')
        .filter(|token| token.len() == 64 && token.bytes().all(|byte| byte.is_ascii_hexdigit()))
        .ok_or(404u16)?;
    let mut range = None;
    for line in lines {
        let Some((name, value)) = line.split_once(':') else { continue };
        if name.trim().eq_ignore_ascii_case("range") {
            range = parse_range(value.trim());
        }
    }
    Ok(Request { head_only, token: token.to_owned(), range })
}

/// `bytes=<first>-` or `bytes=<first>-<last>`. Anything else (several ranges, a suffix) is ignored, as HTTP allows,
/// and the whole file answers it.
fn parse_range(value: &str) -> Option<(u64, Option<u64>)> {
    let (first, last) = value.strip_prefix("bytes=")?.split_once('-')?;
    let first = first.trim().parse().ok()?;
    let last = match last.trim() {
        "" => None,
        text => Some(text.parse().ok().filter(|last| *last >= first)?),
    };
    Some((first, last))
}

async fn serve(mut connection: TcpStream, videos: Arc<Videos>) {
    let Ok(Some(head)) = tokio::time::timeout(HEAD_WAIT, read_head(&mut connection)).await else { return };
    let request = match parse_request(&head) {
        Ok(request) => request,
        Err(status) => return answer_empty(&mut connection, status).await,
    };
    let found = videos
        .lock()
        .expect("videos lock")
        .iter()
        .find(|(token, _, _)| *token == request.token)
        .map(|(_, client, id)| (client.clone(), id.clone()));
    let Some((client, id)) = found else { return answer_empty(&mut connection, 404).await };
    let (first, last) = request.range.unwrap_or((0, None));
    let mut stream = match client.video_playback_stream(&id, first, last).await {
        Ok(stream) => stream,
        Err(ApiError::RangeNotSatisfiable) => return answer_empty(&mut connection, 416).await,
        Err(ApiError::NotFound) => return answer_empty(&mut connection, 404).await,
        Err(error) => {
            eprintln!("A video could not be fetched: {error}");
            return answer_empty(&mut connection, 502).await;
        }
    };
    let head = response_head(request.range.is_some(), (stream.first, stream.last, stream.total_size), stream.content_type.as_deref());
    if connection.write_all(head.as_bytes()).await.is_err() || request.head_only {
        return;
    }
    // On to the end of the range, at the player's pace; it hangs up to seek, and then this stops. A fetch that fails
    // on the way ends the answer short, and GStreamer asks again from where it got to.
    while let Ok(Some(chunk)) = stream.next_chunk().await {
        if connection.write_all(&chunk).await.is_err() {
            return;
        }
    }
    let _ = connection.shutdown().await;
}

/// The head of an answer with the video's bytes `first..=last` of `total`.
fn response_head(ranged: bool, (first, last, total): (u64, u64, u64), content_type: Option<&str>) -> String {
    let mut head = if ranged {
        format!("HTTP/1.1 206 Partial Content\r\nContent-Range: bytes {first}-{last}/{total}\r\n")
    } else {
        "HTTP/1.1 200 OK\r\n".to_owned()
    };
    let content_type = content_type.filter(|kind| !kind.contains(['\r', '\n'])).unwrap_or("application/octet-stream");
    head.push_str(&format!(
        "Content-Type: {content_type}\r\nContent-Length: {}\r\nAccept-Ranges: bytes\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n",
        last - first + 1
    ));
    head
}

async fn answer_empty(connection: &mut TcpStream, status: u16) {
    let reason = match status {
        400 => "Bad Request",
        404 => "Not Found",
        405 => "Method Not Allowed",
        416 => "Range Not Satisfiable",
        _ => "Bad Gateway",
    };
    let head = format!("HTTP/1.1 {status} {reason}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
    let _ = connection.write_all(head.as_bytes()).await;
    let _ = connection.shutdown().await;
}

#[cfg(test)]
mod tests {
    use super::*;

    const TOKEN: &str = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";

    #[test]
    fn a_request_names_its_token_and_range() {
        let head = format!("GET /{TOKEN} HTTP/1.1\r\nHost: 127.0.0.1\r\nRange: bytes=100-\r\n\r\n");
        assert_eq!(parse_request(&head), Ok(Request { head_only: false, token: TOKEN.to_owned(), range: Some((100, None)) }));
        let head = format!("HEAD /{TOKEN} HTTP/1.1\r\nrange: bytes=0-99\r\n\r\n");
        assert_eq!(parse_request(&head), Ok(Request { head_only: true, token: TOKEN.to_owned(), range: Some((0, Some(99))) }));
        let head = format!("GET /{TOKEN} HTTP/1.1\r\n\r\n");
        assert_eq!(parse_request(&head).map(|request| request.range), Ok(None));
    }

    #[test]
    fn anything_else_is_refused() {
        assert_eq!(parse_request(&format!("POST /{TOKEN} HTTP/1.1\r\n\r\n")), Err(405));
        assert_eq!(parse_request("GET / HTTP/1.1\r\n\r\n"), Err(404));
        assert_eq!(parse_request("GET /../etc/passwd HTTP/1.1\r\n\r\n"), Err(404));
        assert_eq!(parse_request(&format!("GET /{TOKEN}/more HTTP/1.1\r\n\r\n")), Err(404));
    }

    #[test]
    fn only_a_single_range_from_a_byte_is_taken() {
        assert_eq!(parse_range("bytes=5-"), Some((5, None)));
        assert_eq!(parse_range("bytes=5-9"), Some((5, Some(9))));
        assert_eq!(parse_range("bytes=-500"), None);
        assert_eq!(parse_range("bytes=0-1,5-9"), None);
        assert_eq!(parse_range("bytes=9-5"), None);
        assert_eq!(parse_range("items=0-1"), None);
    }

    #[test]
    fn answers_say_what_souphttpsrc_reads() {
        let partial = response_head(true, (100, 999, 1000), Some("video/mp4"));
        assert!(partial.starts_with("HTTP/1.1 206 Partial Content\r\n"), "{partial}");
        assert!(partial.contains("Content-Range: bytes 100-999/1000\r\n"));
        assert!(partial.contains("Content-Length: 900\r\n"));
        assert!(partial.contains("Accept-Ranges: bytes\r\n"));
        assert!(partial.contains("Content-Type: video/mp4\r\n"));
        assert!(partial.ends_with("\r\n\r\n"));
        let whole = response_head(false, (0, 999, 1000), Some("video/quicktime\r\nX-Evil: 1"));
        assert!(whole.starts_with("HTTP/1.1 200 OK\r\n"), "{whole}");
        assert!(!whole.contains("Content-Range"));
        assert!(whole.contains("Content-Length: 1000\r\n"));
        assert!(whole.contains("Content-Type: application/octet-stream\r\n"));
    }
}
