//! Which Verso the shared code runs as: the tarball's, the rpm's and the deb's, which also tell of a newer release, the
//! Flatpak's, whose sandbox leaves the drive out (ARCHITECTURE.md, "What Verso is"), or the AppImage's, which leaves it
//! out as the Flatpak does but is no sandbox. Every name the service and the window share comes from here: the folders,
//! the keyring's items, the service's D-Bus name, user service and program, the tray, and Verso's own defaults.
//!
//! A program says which it is once, first thing in `main` ([`set`]); unset, it is the tarball's Verso. Immich Mount,
//! whose account Verso takes over, is described here too ([`IMMICH_MOUNT`]), so Verso can read its settings and
//! sign-in and never touch them; nothing runs as it.

use std::sync::OnceLock;

/// This build's version: the release it is a candidate for (`VERSO_VERSION`, from `ci/version.sh`, which
/// `linux/packaging/verso-tarball.sh` and the Flatpak's build set), with no channel in it, as the same files go to beta
/// and to stable; else Cargo's, 0.0.0 for a build of one's own.
pub const VERSION: &str = match option_env!("VERSO_VERSION") {
    Some(version) if !version.is_empty() => version,
    _ => env!("CARGO_PKG_VERSION"),
};

/// This build's number (`VERSO_BUILD`): the build's UTC time to the minute (`202612271530`), which the release gives
/// every platform's build alike; none for a build of one's own.
pub const BUILD: Option<&str> = match option_env!("VERSO_BUILD") {
    Some(build) if !build.is_empty() => Some(build),
    _ => None,
};

/// The version and the build number as `--version` prints them, untranslated: `1.3.1 (build 202612271530)`, the
/// version alone where there is no build number.
pub fn version_line() -> &'static str {
    static LINE: OnceLock<String> = OnceLock::new();
    LINE.get_or_init(|| with_build(VERSION, BUILD, "{version} (build {build})"))
}

/// A version with its build number beside it, as `pattern` places them (`{version} (build {build})`, or its
/// translation): the version alone where the build number is unknown.
pub fn with_build(version: &str, build: Option<&str>, pattern: &str) -> String {
    match build {
        Some(build) => pattern.replace("{version}", version).replace("{build}", build),
        None => version.to_owned(),
    }
}

/// A command of the product's program as its messages name it (`verso-service login`): the program that is running,
/// which is the one the person can run.
pub fn command(arguments: &str) -> String {
    format!("{} {arguments}", current().program)
}

/// What the product's program tells a server it is: its name and version (`verso-service/0.6.0`).
pub fn user_agent() -> String {
    format!("{}/{VERSION}", current().program)
}

#[derive(Debug, PartialEq, Eq)]
pub struct Product {
    /// The name people see: notifications, the tray, the thumbnails' `Software` tag.
    pub name: &'static str,
    /// The application id: the icon's name, the keyring items' `application`, the stem of the daemon's D-Bus name.
    pub id: &'static str,
    /// The folders' name under the XDG base directories, the tray item's id, and the user service's name.
    pub folder: &'static str,
    /// The program that runs the daemon and the command line.
    pub program: &'static str,
    /// The drive's icon: in a file manager, a dock, and on the mount point's folder. Verso's has a badge of its own, so
    /// the drive is not taken for the app.
    pub drive_icon: &'static str,
    /// The names the drive may take in a file manager's sidebar (`mount.name`'s choices), the first by default.
    pub drive_names: &'static [&'static str],
    /// Defaults that differ from the settings table's, which are Verso's, by key.
    pub defaults: &'static [(&'static str, &'static str)],
    /// Settings its windows leave out, and read as the product's own defaults: Verso's service starts at login while
    /// signed in, whether its drive is on or not, and only the rpm and the deb look for a newer release.
    pub hidden_settings: &'static [&'static str],
    /// Verso Drive is part of this build. The Flatpak's and the AppImage's leave it out (ARCHITECTURE.md, "Verso as a
    /// Flatpak", "Verso as an AppImage").
    pub drive: bool,
    /// In a Flatpak's sandbox (`VERSO_FLATPAK`): its service runs as an instance of the sandbox of its own and
    /// starts at login through the portals, no announcements are written at run time, no other app's account can be
    /// taken over, and the keyring is the Secret portal's (ARCHITECTURE.md, "Verso as a Flatpak").
    pub sandboxed: bool,
    /// Run as an AppImage (`VERSO_APPIMAGE`): its programs are in a mount that goes with the process that started
    /// it, so no systemd unit, desktop entry or announcement can name them; its service runs as an AppImage of its own
    /// and starts at login through an autostart entry (ARCHITECTURE.md, "Verso as an AppImage").
    pub appimage: bool,
}

/// Immich Mount, the app Verso's drive comes from, as Verso reads it to take its account over: its folders, its keyring
/// items' `application` and its own defaults. Nothing runs as it.
pub const IMMICH_MOUNT: Product = Product {
    name: "Immich Mount",
    id: "dev.hviid.ImmichMount",
    folder: "immich-mount",
    program: "immich-mount",
    drive_icon: "dev.hviid.ImmichMount",
    drive_names: &["immich-mount", "immich-drive", "immich"],
    defaults: &[("mount.enabled", "true"), ("mount.path", "~/Immich"), ("mount.name", "immich-mount"), ("updates.check", "true")],
    hidden_settings: &[],
    drive: true,
    sandboxed: false,
    appimage: false,
};

/// Verso, with the settings table's defaults: the drive is its to switch on (`mount.enabled`), and mounts at its own
/// place under its own name ("Verso", at `~/Verso`), apart from Immich Mount's.
pub const VERSO: Product = Product {
    name: "Verso",
    id: "dev.hviid.Verso",
    folder: "verso",
    program: "verso-service",
    drive_icon: "dev.hviid.Verso.Drive",
    drive_names: &["verso", "verso-drive", "immich"],
    defaults: &[],
    hidden_settings: &["mount.at_login", "updates.check", "updates.beta"],
    drive: true,
    sandboxed: false,
    appimage: false,
};

/// Verso from its own rpm or deb (its programs in /usr; ARCHITECTURE.md, "Updates on Linux"): the same
/// app, names and folders, which tells of a newer release, as nothing else updates a package downloaded from a release
/// page. The look is on until switched off in Preferences (`updates.check`), and takes the betas too where Get Beta
/// Versions is on (`updates.beta`). Homebrew's tarball and the Flatpak are updated by their own channels, and keep both
/// off and hidden.
pub const VERSO_PACKAGE: Product = Product {
    defaults: &[("updates.check", "true")],
    hidden_settings: &["mount.at_login"],
    ..VERSO
};

/// Verso's window, which the tray opens and the service's `app` command runs.
pub const WINDOW: &str = "verso";

/// The settings a build without a drive leaves out: the drive's and its top bar icon's, the launcher's look (the
/// Flatpak's and the AppImage's launcher is not Verso's to change), and the look for a release (the channel that
/// delivers each updates it).
const WITHOUT_DRIVE: &[&str] = &[
    "mount.enabled",
    "mount.at_login",
    "mount.path",
    "mount.name",
    "mount.unmount_button",
    "cache.limit",
    "thumbnails.sharp",
    "updates.check",
    "updates.beta",
    "tray.show",
    "tray.double_click",
    "tray.colour",
    "app.icon",
    "app.icon_dark",
];

/// Verso as a Flatpak (in its sandbox): the same app, names and folders, with what a
/// sandbox cannot reach left out. The drive is off for good, its settings unread; the app icon is its own (Mist, and
/// Mist Night in the dark style), as a sandboxed app cannot change its launcher.
pub const VERSO_FLATPAK: Product = Product { hidden_settings: WITHOUT_DRIVE, drive: false, sandboxed: true, ..VERSO };

/// Verso as an AppImage (run from its mount): the Flatpak's feature set, without a sandbox,
/// so it keeps the sign-in in the session's keyring as the tarball does and reads Immich Mount's account.
pub const VERSO_APPIMAGE: Product = Product { hidden_settings: WITHOUT_DRIVE, drive: false, appimage: true, ..VERSO };

static CURRENT: OnceLock<&'static Product> = OnceLock::new();

/// Say which product this program is. Only the first call counts.
pub fn set(product: &'static Product) {
    let _ = CURRENT.set(product);
}

/// The product this program is: the tarball's Verso unless [`set`] said otherwise (on Linux, as it was installed:
/// `verso_linux::installed`).
pub fn current() -> &'static Product {
    CURRENT.get().copied().unwrap_or(&VERSO)
}

impl Product {
    /// The user service that runs the daemon.
    pub fn service(&self) -> String {
        format!("{}.service", self.folder)
    }

    /// The daemon's well-known name on the session bus.
    pub fn bus_name(&self) -> String {
        format!("{}.Daemon", self.id)
    }

    /// The symbolic icon, for the tray.
    pub fn symbolic_icon(&self) -> String {
        format!("{}-symbolic", self.id)
    }

    /// The app icon of one of its looks (`app.icon`, `app.icon_dark`): the product's own for Mist's Day look in colour,
    /// else the look's beside it (`dev.hviid.Verso-sand`, `dev.hviid.Verso-mist-night`).
    pub fn app_icon(&self, look: &str) -> String {
        if look == crate::settings::DEFAULT_APP_ICON { self.id.to_owned() } else { format!("{}-{look}", self.id) }
    }

    /// Whether this is an install on the host: the programs stay where the install put them, so a systemd user unit
    /// runs the service, desktop entries Verso writes may name them, and the launcher's entry is Verso's to change.
    /// Not the Flatpak's, whose sandbox has none of it, nor the AppImage's, whose programs are in a mount that goes.
    pub fn installed(&self) -> bool {
        !self.sandboxed && !self.appimage
    }

    /// Whether its windows show the setting `key`.
    pub fn shows(&self, key: &str) -> bool {
        !self.hidden_settings.contains(&key)
    }

    /// The product's own default for `key`, where it differs from the settings table's.
    pub fn default_for(&self, key: &str) -> Option<&'static str> {
        self.defaults.iter().find(|(overridden, _)| *overridden == key).map(|(_, value)| *value)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_two_products_share_no_name() {
        assert_ne!(IMMICH_MOUNT.folder, VERSO.folder);
        assert_ne!(IMMICH_MOUNT.bus_name(), VERSO.bus_name());
        assert_ne!(IMMICH_MOUNT.service(), VERSO.service());
        assert_ne!(IMMICH_MOUNT.program, VERSO.program);
        assert_ne!(IMMICH_MOUNT.default_for("mount.path"), VERSO.default_for("mount.path"));
        assert_eq!((VERSO.service(), VERSO.bus_name().as_str()), ("verso.service".to_owned(), "dev.hviid.Verso.Daemon"));
        assert_eq!(VERSO.default_for("mount.enabled"), None, "the table's are Verso's");
        assert_eq!(IMMICH_MOUNT.default_for("mount.enabled"), Some("true"));
        assert_eq!((VERSO_FLATPAK.folder, VERSO_FLATPAK.bus_name()), (VERSO.folder, VERSO.bus_name()));
        assert!(VERSO_FLATPAK.sandboxed && !VERSO_FLATPAK.shows("mount.enabled") && VERSO.shows("mount.enabled"));
        assert_eq!([VERSO_FLATPAK.drive, VERSO_APPIMAGE.drive, VERSO.drive, VERSO_PACKAGE.drive], [false, false, true, true]);
    }

    #[test]
    fn the_appimage_has_no_drive_and_no_sandbox() {
        assert_eq!((VERSO_APPIMAGE.folder, VERSO_APPIMAGE.bus_name()), (VERSO.folder, VERSO.bus_name()));
        assert_eq!((VERSO_APPIMAGE.appimage, VERSO_APPIMAGE.sandboxed, VERSO_APPIMAGE.drive), (true, false, false));
        assert_eq!(VERSO_APPIMAGE.hidden_settings, VERSO_FLATPAK.hidden_settings, "the Flatpak's feature set");
        assert!(!VERSO_APPIMAGE.shows("mount.enabled") && !VERSO_APPIMAGE.shows("updates.check"));
        assert!(VERSO.installed() && VERSO_PACKAGE.installed() && !VERSO_FLATPAK.installed() && !VERSO_APPIMAGE.installed());
    }

    #[test]
    fn the_build_number_stands_beside_the_version_where_there_is_one() {
        assert_eq!(with_build("1.3.1", Some("202612271530"), "{version} (build {build})"), "1.3.1 (build 202612271530)");
        assert_eq!(with_build("1.3.1", None, "{version} (build {build})"), "1.3.1");
        assert!(version_line().starts_with(VERSION));
        assert_eq!(version_line().len() > VERSION.len(), BUILD.is_some());
    }

    #[test]
    fn only_the_packages_look_for_a_newer_release() {
        assert_eq!((VERSO_PACKAGE.folder, VERSO_PACKAGE.bus_name(), VERSO_PACKAGE.sandboxed), (VERSO.folder, VERSO.bus_name(), false));
        assert!(VERSO_PACKAGE.shows("updates.check") && VERSO_PACKAGE.shows("updates.beta") && !VERSO_PACKAGE.shows("mount.at_login"));
        assert_eq!(VERSO_PACKAGE.default_for("updates.check"), Some("true"));
        for key in ["updates.check", "updates.beta"] {
            assert!(!VERSO.shows(key) && !VERSO_FLATPAK.shows(key) && !VERSO_APPIMAGE.shows(key), "{key}");
        }
    }
}
