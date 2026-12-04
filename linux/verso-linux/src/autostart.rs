//! The AppImage's file and its login entry (ARCHITECTURE.md, "Verso as an AppImage"). The AppImage has no drive, so it
//! runs no service: the autostart entry that started one at login (`dev.hviid.Verso.Service.desktop`) is taken away, by
//! a service that starts without its drive and as it signs out. Only the AppImage's product has one; for every other,
//! `remove` does nothing.

use std::path::PathBuf;

use crate::paths::Paths;

/// The entry's file name, in `~/.config/autostart`.
const ENTRY: &str = "dev.hviid.Verso.Service.desktop";

/// The AppImage file this process runs from, as the runtime says (`APPIMAGE`): where it is now, which is not where it
/// was when it was downloaded, and not its mount, which goes when the process does.
pub fn image() -> Result<PathBuf, String> {
    std::env::var_os("APPIMAGE")
        .map(PathBuf::from)
        .filter(|file| file.is_absolute())
        .ok_or_else(|| "this is not run from an AppImage file (the runtime sets APPIMAGE)".to_owned())
}

/// The entry's place.
fn entry(paths: &Paths) -> PathBuf {
    paths.config_directory.parent().unwrap_or(&paths.home).join("autostart").join(ENTRY)
}

/// Take the entry away, so no service starts at login.
pub fn remove(paths: &Paths) {
    if verso_core::product::current().appimage {
        let _ = std::fs::remove_file(entry(paths));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn it_is_the_appimages_alone() {
        let folder = tempfile::tempdir().unwrap();
        let mut paths = Paths::from_environment();
        paths.home = folder.path().to_path_buf();
        paths.config_directory = folder.path().join("config").join("verso");
        let place = entry(&paths);
        std::fs::create_dir_all(place.parent().unwrap()).unwrap();
        std::fs::write(&place, "[Desktop Entry]\n").unwrap();
        // The test's product is the tarball's Verso: nothing is removed.
        remove(&paths);
        assert!(place.exists());
    }
}
