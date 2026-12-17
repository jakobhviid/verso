//! Dragging photos out to Files, an email or an editor: the drop gets the originals as files. The paths are found
//! only when the drop asks for them: in the drive, where it is mounted, so the program reads the original as it
//! reads any file and nothing is downloaded first; else the originals are downloaded to the cache. With Shift held as
//! the drag starts, HEIC, HEIF and AVIF photos go as JPEG files (`jpeg`), made into a folder of the drag's own in the
//! cache. Files asks for the files as the pointer enters its window, before the drop, and GNOME tells the program
//! nothing of the keys during a drag: Shift counts only when held as the drag starts. Let go over an album in Verso's
//! own window, the photos join the album by their IDs, read from the drag itself (`dragged_photos`), and no file is
//! asked for.

use std::cell::RefCell;
use std::future::Future;
use std::path::PathBuf;
use std::pin::Pin;

use gtk::prelude::*;
use gtk::subclass::prelude::*;
use gtk::{gdk, gio, glib};
use immich_api::Client;
use verso_desktop::links;
use verso_core::links::ImmichItem;

/// What finding the files needs: the account, and where the photos were seen.
#[derive(Clone)]
pub struct Resolver {
    pub client: Client,
    pub server: String,
    pub user_id: Option<String>,
    /// The account's cache, where originals are downloaded when the drive cannot give them.
    pub cache: PathBuf,
    pub within: Option<ImmichItem>,
}

impl Resolver {
    /// One photo as a local file for a drag: its original (`file`), or, for `as_jpeg` (a folder of the drag's own,
    /// and whether the JPEG keeps the colour profile), a JPEG made of a HEIC, HEIF or AVIF original. A photo of
    /// another format goes as its original.
    pub async fn file_as(&self, id: &str, as_jpeg: Option<(PathBuf, bool)>) -> Result<PathBuf, verso_desktop::errors::Failure> {
        let original = self.file(id).await?;
        let Some((folder, with_profile)) = as_jpeg else { return Ok(original) };
        let name = original.file_name().map(|name| name.to_string_lossy().into_owned()).unwrap_or_default();
        if !verso_desktop::jpeg::converts(&name) {
            return Ok(original);
        }
        // A folder for each photo, so two photos of one name never meet.
        let target = folder.join(id).join(verso_desktop::jpeg::jpeg_name(&name));
        if target.exists() {
            return Ok(target);
        }
        let made = target.clone();
        tokio::task::spawn_blocking(move || {
            std::fs::create_dir_all(made.parent().unwrap_or(&made)).map_err(|error| error.to_string())?;
            let partial = verso_desktop::images::partial_path(&made);
            crate::jpeg::convert(&original, &partial, with_profile).and_then(|()| std::fs::rename(&partial, &made).map_err(|error| error.to_string())).inspect_err(|_| {
                let _ = std::fs::remove_file(&partial);
            })
        })
        .await
        .map_err(|error| error.to_string())??;
        Ok(target)
    }

    /// The original of one photo as a local file: the drive's path, else a download into the cache.
    pub async fn file(&self, id: &str) -> Result<PathBuf, verso_desktop::errors::Failure> {
        let link = links::crosslink(&self.server, self.user_id.as_deref(), &links::asset(id, self.within.clone()));
        if let Some((result, path)) = verso_linux::dbus::show_link(&link, false, false).await {
            if result == "show" && std::path::Path::new(&path).is_file() {
                return Ok(PathBuf::from(path));
            }
        }
        let details = self.client.asset_details(id).await.map_err(|error| verso_desktop::errors::said(&error))?;
        let name = std::path::Path::new(&details.original_file_name).file_name().map(|name| name.to_string_lossy().into_owned()).unwrap_or_else(|| id.to_owned());
        let folder = self.cache.join(verso_desktop::images::ORIGINALS).join(id);
        let target = folder.join(name);
        if !target.exists() {
            tokio::fs::create_dir_all(&folder).await.map_err(|error| error.to_string())?;
            let partial = verso_desktop::images::partial_path(&target);
            if let Err(error) = self.client.download_original(id, &partial).await {
                let _ = tokio::fs::remove_file(&partial).await;
                return Err(error.into());
            }
            verso_desktop::images::settle(&partial, &target).map_err(|error| error.to_string())?;
        }
        Ok(target)
    }
}

mod imp {
    use super::*;

    #[derive(Default)]
    pub struct PhotoFiles {
        pub ids: RefCell<Vec<String>>,
        pub resolver: RefCell<Option<Resolver>>,
        /// Shift was held as the drag started.
        pub shift: std::cell::Cell<bool>,
        /// The drag's own folder for its JPEG files, made at its first request.
        pub folder: RefCell<Option<PathBuf>>,
        /// Told already that this computer cannot make JPEG files: a drop may ask for the files more than once.
        pub told: std::cell::Cell<bool>,
        pub window: glib::WeakRef<crate::window::Window>,
    }

    #[glib::object_subclass]
    impl ObjectSubclass for PhotoFiles {
        const NAME: &'static str = "ImmichGalleryPhotoFiles";
        type Type = super::PhotoFiles;
        type ParentType = gdk::ContentProvider;
    }

    impl ObjectImpl for PhotoFiles {}

    impl ContentProviderImpl for PhotoFiles {
        fn formats(&self) -> gdk::ContentFormats {
            gdk::ContentFormats::new(&["text/uri-list"])
        }

        fn write_mime_type_future(
            &self,
            mime_type: &str,
            stream: &gio::OutputStream,
            io_priority: glib::Priority,
        ) -> Pin<Box<dyn Future<Output = Result<(), glib::Error>> + 'static>> {
            let wanted = mime_type == "text/uri-list";
            let (ids, resolver, stream) = (self.ids.borrow().clone(), self.resolver.borrow().clone(), stream.clone());
            let as_jpeg = self.shift.get() && crate::jpeg::shift_drag();
            // Shift held where this computer cannot make JPEG files: the originals go, and the window says why.
            if self.shift.get() && crate::jpeg::decoder() == crate::jpeg::Decoder::Missing && !self.told.replace(true) {
                if let Some(window) = self.window.upgrade() {
                    // Translators: A toast after photos were dragged out of Verso with Shift held, which makes HEIC
                    // photos JPEG files, on a computer that cannot read HEIC: they went as they are. Preferences says
                    // what to install.
                    window.toast(verso_linux::i18n::tr("This computer cannot read HEIC photos, so they went as they are. Preferences says how to add it."));
                }
            }
            let folder = as_jpeg.then(|| self.folder.borrow_mut().get_or_insert_with(|| resolver.as_ref().map(|resolver| drag_folder(&resolver.cache)).unwrap_or_default()).clone());
            let with_profile = crate::jpeg::keeps_profile();
            Box::pin(async move {
                let (true, Some(resolver)) = (wanted, resolver) else {
                    return Err(glib::Error::new(gio::IOErrorEnum::NotSupported, "only file addresses can be given"));
                };
                let found = crate::tasks::runtime().spawn(async move {
                    let mut files = Vec::new();
                    for id in ids {
                        if let Ok(path) = resolver.file_as(&id, folder.clone().map(|folder| (folder, with_profile))).await {
                            files.push(path);
                        }
                    }
                    files
                });
                let files = found.await.unwrap_or_default();
                if files.is_empty() {
                    return Err(glib::Error::new(gio::IOErrorEnum::NotFound, "the photos could not be had as files"));
                }
                let list: String = files.iter().map(|path| format!("{}\r\n", gio::File::for_path(path).uri())).collect();
                stream.write_all_future(list.into_bytes(), io_priority).await.map_err(|(_, error)| error)?;
                Ok(())
            })
        }
    }
}

glib::wrapper! {
    /// The photos being dragged, as the files a drop asks for.
    pub struct PhotoFiles(ObjectSubclass<imp::PhotoFiles>) @extends gdk::ContentProvider;
}

impl PhotoFiles {
    /// The photos `ids`, found with `resolver`; `shift` when Shift was held as the drag started.
    pub fn new(ids: Vec<String>, resolver: Resolver, shift: bool, window: &crate::window::Window) -> PhotoFiles {
        let provider: PhotoFiles = glib::Object::new();
        provider.imp().ids.replace(ids);
        provider.imp().resolver.replace(Some(resolver));
        provider.imp().shift.set(shift);
        provider.imp().window.set(Some(window));
        provider
    }
}

/// The photos a drag from Verso's own grid or viewer brings, read from the drag in this program, so no file is made
/// for them and other apps never see them; `None` for a drag from elsewhere.
pub fn dragged_photos(drop: &gdk::Drop) -> Option<Vec<String>> {
    let provider = drop.drag()?.content().downcast::<PhotoFiles>().ok()?;
    let ids = provider.imp().ids.borrow().clone();
    (!ids.is_empty()).then_some(ids)
}

/// A new folder for one drag's JPEG files, in the cache's `drag` folder, whose folders from an hour ago and more go
/// first: a drop has long been copied by then.
fn drag_folder(cache: &std::path::Path) -> PathBuf {
    let drags = cache.join("drag");
    if let Ok(entries) = std::fs::read_dir(&drags) {
        for entry in entries.flatten() {
            let old = entry.metadata().and_then(|metadata| metadata.modified()).ok().and_then(|modified| modified.elapsed().ok()).is_some_and(|age| age.as_secs() > 3600);
            if old {
                let _ = std::fs::remove_dir_all(entry.path());
            }
        }
    }
    let stamp = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|since| since.as_millis()).unwrap_or_default();
    drags.join(format!("{stamp}-{}", std::process::id()))
}
