//! Videos stream through the window's own client (ARCHITECTURE.md, "Videos stream through the window's own client"),
//! so every byte goes over the connection that holds the credential and the certificate's pin, and playback starts
//! with the first bytes rather than the last.
//!
//! GTK 4.22 and newer read a `GtkMediaFile` through GIO, and take a seekable input stream: there the player reads a
//! `PlaybackInput`, which fetches through the client from where a read is to the file's end, and asks again from
//! wherever a seek lands. GTK 4.20 and older stop the program on an input stream and fetch an address
//! themselves, with GStreamer's `souphttpsrc`: there the player is given an address on the window's loopback server
//! (`video_server`), which fetches the ranges `souphttpsrc` asks for the same way.

use std::sync::Mutex;

use bytes::Bytes;
use gtk::gio;
use gtk::glib;
use gtk::prelude::*;
use gtk::subclass::prelude::*;
use immich_api::{ApiError, Client, PlaybackStream};

/// How far ahead of what has come a read may land and still be read on to, rather than asked for anew.
const READ_ON_LIMIT: u64 = 512 * 1024;

/// The video `id`, fetched through `client`, for GTK's player.
pub fn media_file(client: &Client, id: &str) -> Result<gtk::MediaFile, String> {
    if reads_input_streams(gtk::major_version(), gtk::minor_version()) {
        Ok(gtk::MediaFile::for_input_stream(&PlaybackInput::new(client.clone(), id.to_owned())))
    } else {
        let address = crate::video_server::address(client, id)?;
        Ok(gtk::MediaFile::for_file(&gio::File::for_uri(&address)))
    }
}

/// Whether this GTK's GStreamer player reads an input stream (GTK 4.21.2 and newer, so the 4.22 release on).
fn reads_input_streams(major: u32, minor: u32) -> bool {
    (major, minor) >= (4, 22)
}

glib::wrapper! {
    /// A video's playback file as a seekable input stream, read range by range through the window's client.
    pub struct PlaybackInput(ObjectSubclass<imp::PlaybackInput>) @extends gio::InputStream, @implements gio::Seekable;
}

impl PlaybackInput {
    fn new(client: Client, id: String) -> PlaybackInput {
        let input: PlaybackInput = glib::Object::new();
        input.imp().source.set((client, id)).ok();
        input
    }
}

/// Where a read is, and what has come for it.
#[derive(Default)]
struct Position {
    /// The next byte a read returns.
    offset: u64,
    /// The file's size, once a fetch has said it.
    size: Option<u64>,
    /// The range being fetched, and the bytes it gave that were not read yet, which start at `waiting_at`.
    fetch: Option<PlaybackStream>,
    waiting: Bytes,
    waiting_at: u64,
}

impl Position {
    /// Where the fetch's next bytes go, after those waiting.
    fn fetched_to(&self) -> u64 {
        self.waiting_at + self.waiting.len() as u64
    }
}

/// Run `work` on the runtime, from the player's thread, giving up when `cancellable` is cancelled (a seek or a stop).
fn wait<Output>(work: impl std::future::Future<Output = Output>, cancellable: Option<&gio::Cancellable>) -> Result<Output, glib::Error> {
    let cancelled = || glib::Error::new(gio::IOErrorEnum::Cancelled, "cancelled");
    let Some(cancellable) = cancellable else { return Ok(crate::tasks::runtime().block_on(work)) };
    let (tell, told) = tokio::sync::oneshot::channel::<()>();
    let Some(handler) = cancellable.connect_cancelled(move |_| {
        let _ = tell.send(());
    }) else {
        return Err(cancelled());
    };
    let outcome = crate::tasks::runtime().block_on(async {
        tokio::select! {
            outcome = work => Ok(outcome),
            _ = told => Err(cancelled()),
        }
    });
    cancellable.disconnect_cancelled(handler);
    outcome
}

fn failed(error: &ApiError) -> glib::Error {
    glib::Error::new(gio::IOErrorEnum::Failed, verso_desktop::errors::said(error).text())
}

mod imp {
    use super::*;

    #[derive(Default)]
    pub struct PlaybackInput {
        pub(super) source: std::sync::OnceLock<(Client, String)>,
        pub(super) position: Mutex<Position>,
    }

    #[glib::object_subclass]
    impl ObjectSubclass for PlaybackInput {
        const NAME: &'static str = "VersoPlaybackInput";
        type Type = super::PlaybackInput;
        type ParentType = gio::InputStream;
        type Interfaces = (gio::Seekable,);
    }

    impl ObjectImpl for PlaybackInput {}

    impl PlaybackInput {
        /// Fetch from the current offset to the end, in place of the range fetched so far; `false` when the offset is
        /// past the end.
        fn fetch_from_offset(&self, position: &mut Position, cancellable: Option<&gio::Cancellable>) -> Result<bool, glib::Error> {
            let (client, id) = self.source.get().expect("a playback input has its source");
            let offset = position.offset;
            position.fetch = None;
            position.waiting = Bytes::new();
            position.waiting_at = offset;
            match wait(client.video_playback_stream(id, offset, None), cancellable)? {
                Ok(fetch) => {
                    position.size = Some(fetch.total_size);
                    position.fetch = Some(fetch);
                    Ok(true)
                }
                Err(ApiError::RangeNotSatisfiable) => Ok(false),
                Err(error) => Err(failed(&error)),
            }
        }

        /// The file's size, asking for it if no fetch has said it yet.
        fn size(&self, position: &mut Position, cancellable: Option<&gio::Cancellable>) -> Result<u64, glib::Error> {
            if let Some(size) = position.size {
                return Ok(size);
            }
            self.fetch_from_offset(position, cancellable)?;
            Ok(position.size.unwrap_or_default())
        }
    }

    impl InputStreamImpl for PlaybackInput {
        fn read(&self, buffer: &mut [u8], cancellable: Option<&gio::Cancellable>) -> Result<usize, glib::Error> {
            let mut position = self.position.lock().expect("position lock");
            loop {
                if position.size.is_some_and(|size| position.offset >= size) || buffer.is_empty() {
                    return Ok(0);
                }
                // What came already, where the read is.
                if position.waiting_at <= position.offset && position.offset < position.fetched_to() {
                    let start = (position.offset - position.waiting_at) as usize;
                    let count = buffer.len().min(position.waiting.len() - start);
                    buffer[..count].copy_from_slice(&position.waiting[start..start + count]);
                    position.offset += count as u64;
                    return Ok(count);
                }
                // The read is elsewhere: fetch from there, unless the fetch is about to reach it.
                let reaches = position.fetch.is_some() && position.fetched_to() <= position.offset && position.offset - position.fetched_to() <= READ_ON_LIMIT;
                if !reaches && !self.fetch_from_offset(&mut position, cancellable)? {
                    return Ok(0);
                }
                let fetch = position.fetch.as_mut().expect("a fetch to read");
                let chunk = wait(fetch.next_chunk(), cancellable)?.map_err(|error| failed(&error))?;
                match chunk {
                    Some(chunk) => {
                        position.waiting_at = position.fetched_to();
                        position.waiting = chunk;
                    }
                    // The fetch ended before the read's offset (the server closed it): ask again from there.
                    None => position.fetch = None,
                }
            }
        }

        fn close(&self, _cancellable: Option<&gio::Cancellable>) -> Result<(), glib::Error> {
            let mut position = self.position.lock().expect("position lock");
            position.fetch = None;
            position.waiting = Bytes::new();
            Ok(())
        }
    }

    impl SeekableImpl for PlaybackInput {
        fn tell(&self) -> i64 {
            self.position.lock().expect("position lock").offset as i64
        }

        fn can_seek(&self) -> bool {
            true
        }

        fn seek(&self, offset: i64, type_: glib::SeekType, cancellable: Option<&gio::Cancellable>) -> Result<(), glib::Error> {
            let mut position = self.position.lock().expect("position lock");
            let base = match type_ {
                glib::SeekType::Set => 0,
                glib::SeekType::Cur => position.offset as i64,
                glib::SeekType::End => self.size(&mut position, cancellable)? as i64,
                _ => return Err(glib::Error::new(gio::IOErrorEnum::InvalidArgument, "an unknown seek")),
            };
            let target = base.checked_add(offset).filter(|target| *target >= 0);
            let Some(target) = target else { return Err(glib::Error::new(gio::IOErrorEnum::InvalidArgument, "a seek before the start")) };
            position.offset = target as u64;
            Ok(())
        }

        fn can_truncate(&self) -> bool {
            false
        }

        fn truncate(&self, _offset: i64, _cancellable: Option<&gio::Cancellable>) -> Result<(), glib::Error> {
            Err(glib::Error::new(gio::IOErrorEnum::NotSupported, "a video is read only"))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn input_streams_from_gtk_4_22() {
        assert!(!reads_input_streams(4, 18));
        assert!(!reads_input_streams(4, 20));
        assert!(reads_input_streams(4, 22));
        assert!(reads_input_streams(4, 24));
        assert!(reads_input_streams(5, 0));
    }
}
