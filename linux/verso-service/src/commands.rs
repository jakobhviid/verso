//! The commands that need no server: settings, health, unmounting, signing out. Each returns a typed report; `main`
//! renders it for people or as JSON.

use std::path::{Path, PathBuf};

use anyhow::{bail, Context, Result};
use verso_core::settings::{self, Config, SETTINGS};
use verso_linux::doctor::{self, DoctorReport};
use verso_linux::mounts;
use verso_linux::seeding;
use verso_linux::service;
use verso_linux::paths::Paths;
use serde::Serialize;

/// The config file's text, or empty when it does not exist yet.
pub fn config_text(paths: &Paths) -> Result<String> {
    match std::fs::read_to_string(paths.config_file()) {
        Ok(text) => Ok(text),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(String::new()),
        Err(error) => Err(error).with_context(|| format!("reading {}", paths.config_file().display())),
    }
}

pub fn load_config(paths: &Paths) -> Result<Config> {
    Ok(Config::from_toml(&config_text(paths)?)?)
}

fn write_config(paths: &Paths, text: &str) -> Result<()> {
    std::fs::create_dir_all(&paths.config_directory).with_context(|| format!("creating {}", paths.config_directory.display()))?;
    let temporary = paths.config_file().with_extension("toml.tmp");
    std::fs::write(&temporary, text).with_context(|| format!("writing {}", temporary.display()))?;
    std::fs::rename(&temporary, paths.config_file()).with_context(|| format!("replacing {}", paths.config_file().display()))
}

#[derive(Serialize)]
pub struct SettingRow {
    pub key: &'static str,
    pub value: String,
    pub default: &'static str,
    pub is_set: bool,
    pub description: &'static str,
}

/// Every setting with its effective value.
pub fn configure_list(paths: &Paths) -> Result<Vec<SettingRow>> {
    let stored_values = settings::stored_values(&config_text(paths)?)?;
    Ok(SETTINGS
        .iter()
        .map(|setting| {
            let stored = stored_values.get(setting.key).cloned();
            SettingRow {
                key: setting.key,
                is_set: stored.is_some(),
                value: stored.unwrap_or_else(|| settings::default_value(setting).to_string()),
                default: settings::default_value(setting),
                description: setting.description,
            }
        })
        .collect())
}

/// The value of one setting.
pub fn configure_get(paths: &Paths, key: &str) -> Result<SettingRow> {
    settings::setting(key)?;
    configure_list(paths)?.into_iter().find(|row| row.key == key).context("setting disappeared")
}

/// Set one setting, keeping the rest of the file as it was.
pub fn configure_set(paths: &Paths, key: &str, value: &str) -> Result<SettingRow> {
    // logout removes the credential file, so it must never name a folder.
    if key == "credential.file" && paths.expand(value).is_dir() {
        anyhow::bail!("credential.file must name a file, and {value} is a folder");
    }
    let updated = settings::set_value(&config_text(paths)?, key, value)?;
    save(paths, key, &updated)?;
    mount_at_login(paths, key, value);
    app_icon(paths, key);
    configure_get(paths, key)
}

/// Write the settings file's new `text` for a change of `key`. Verso Drive's switch turns as everywhere else
/// (`verso_linux::drive`): the service started or stopped with it, and refused while a file is still uploading.
fn save(paths: &Paths, key: &str, text: &str) -> Result<()> {
    if key != "mount.enabled" {
        return write_config(paths, text);
    }
    let on = Config::from_toml(text)?.mount_enabled;
    let runtime = tokio::runtime::Builder::new_current_thread().enable_all().build().context("starting the async runtime")?;
    runtime.block_on(verso_linux::drive::apply(paths, text, on)).map_err(anyhow::Error::msg)
}

/// The app icon's look for the desktop's style now is named in the launcher's entry at once, as Preferences names it.
fn app_icon(paths: &Paths, key: &str) {
    if key == "app.icon" || key == "app.icon_dark" {
        verso_linux::app_icon::apply(paths, verso_linux::app_icon::prefers_dark_now());
    }
}

/// Mounting at login is the user service being enabled, as the apps' switch does. systemctl's own messages are kept
/// off stdout, which `--json` reserves for one document.
fn mount_at_login(paths: &Paths, key: &str, value: &str) {
    if key == "mount.at_login" && verso_core::product::current().installed() {
        let (verb, unit) = match value {
            "false" => ("disable", service::user_service()),
            _ => ("enable", service::ensure_user_service(paths).unwrap_or_else(|_| service::user_service())),
        };
        let _ = std::process::Command::new("systemctl").args(["--user", verb, &unit]).output();
    }
}

/// Remove one setting, so its default applies again.
pub fn configure_unset(paths: &Paths, key: &str) -> Result<SettingRow> {
    let updated = settings::unset_value(&config_text(paths)?, key)?;
    save(paths, key, &updated)?;
    mount_at_login(paths, key, "true");
    app_icon(paths, key);
    configure_get(paths, key)
}

/// Where the mount goes, from the settings.
pub fn mount_point(paths: &Paths) -> Result<PathBuf> {
    Ok(paths.expand(&load_config(paths)?.mount_path))
}

pub fn doctor(paths: &Paths) -> Result<DoctorReport> {
    let mut checks = doctor::local_checks(paths, &mount_point(paths)?);
    checks.extend(online_checks(paths));
    Ok(doctor::report(checks))
}

/// The server and the credential, as `status` sees them: the checks that need the network. A locked or missing keyring
/// shows in the credential's check, since reading the credential is where it matters.
fn online_checks(paths: &Paths) -> Vec<doctor::Check> {
    use doctor::Status::{Ok as Fine, Problem, Skipped};
    let entry = |name, status, detail: String, fix: Option<&str>| doctor::Check { name, status, detail, fix: fix.map(str::to_owned) };
    let sign_in_again = format!("Sign in again with `{}`, or in the app", verso_core::product::command("login"));
    let sign_in_again = Some(sign_in_again.as_str());
    let report = match crate::online::status(paths) {
        Ok(report) => report,
        Err(error) => return vec![entry("server", Problem, format!("{error:#}"), None)],
    };
    let Some(server) = &report.server else {
        return vec![entry("server", Skipped, "no server is configured".to_owned(), Some(&format!("Sign in with `{}`, or in the app", verso_core::product::command("login"))))];
    };
    let detail = report.detail.clone().unwrap_or_default();
    let answered = match &server.version {
        Some(version) => entry("server", Fine, format!("{} answers (Immich {version})", server.url), None),
        None => entry("server", Skipped, format!("{} was not asked without a credential", server.url), None),
    };
    let unreachable = || entry("server", Problem, format!("{} did not answer: {detail}", server.url), Some("Check the address, the network, and that the server runs"));
    let unchecked = || entry("credential", Skipped, "not checked: the server did not answer".to_owned(), None);
    match (report.state, report.account.credential) {
        ("signed-out", None) => vec![answered, entry("credential", Problem, detail.clone(), sign_in_again)],
        ("signed-out", Some(_)) => vec![answered, entry("credential", Problem, "the server refused it".to_owned(), sign_in_again)],
        ("missing-permission", _) => vec![
            answered,
            entry("credential", Problem, detail.clone(), Some("Use an API key with the permissions in WORKFLOWS.md, section 2")),
        ],
        ("untrusted-certificate", _) => vec![
            entry("server", Problem, detail.clone(), Some(format!("Check its certificate in the app, or sign in again with `{}`, which asks about it", verso_core::product::command("login"))).as_deref()),
            unchecked(),
        ],
        ("offline", _) if server.version.is_none() => vec![unreachable(), unchecked()],
        ("offline", _) => vec![answered, unchecked()],
        (_, kind) => vec![answered, entry("credential", Fine, format!("accepted ({})", kind.unwrap_or("none")), None)],
    }
}

#[derive(Serialize)]
pub struct MountReport {
    pub mount_point: PathBuf,
    pub was_mounted: bool,
}

/// How long `mount` waits for the daemon to mount.
const MOUNT_WAIT: std::time::Duration = std::time::Duration::from_secs(15);
/// How long `mount` waits for a daemon still leaving after an unmount.
const STOP_WAIT: std::time::Duration = std::time::Duration::from_secs(10);

/// Start the user service (the daemon), writing it first if no install brought one, enable it when `mount.at_login`
/// says so, and wait until the mount is up. Until the daemon has its D-Bus control, the service is how the mount is
/// started (ARCHITECTURE.md, "The daemon's lifecycle").
pub fn mount(paths: &Paths) -> Result<MountReport> {
    let config = load_config(paths)?;
    let mount_point = paths.expand(&config.mount_path);
    if mounts::mount_state(&mount_point) == mounts::MountState::Mounted {
        return Ok(MountReport { mount_point, was_mounted: true });
    }
    // The daemon would start, and never mount (Verso's drive, off until switched on).
    if !config.mount_enabled {
        bail!("the drive is off; switch it on with `configure set mount.enabled true` or in the app's preferences");
    }
    let unit = service::ensure_user_service(paths).context("setting up the user service")?;
    // The service stays after an unmount, without the drive (`online::daemon`): starting it again mounts.
    if service_is_active(&unit) {
        let restarted = std::process::Command::new("systemctl").args(["--user", "restart", &unit]).output().context("running systemctl --user")?;
        if !restarted.status.success() {
            anyhow::bail!("could not restart the user service {unit}: {}", String::from_utf8_lossy(&restarted.stderr).trim());
        }
        return wait_for_mount(mount_point, &unit);
    }
    // Right after an unmount, the daemon notices the eject and leaves by itself, but its service is still active for a
    // moment, and `start` does nothing to an active service: the daemon then left, and the mount never came back. Wait
    // for it to leave; a daemon that is merely slow to mount comes up meanwhile.
    let stop_deadline = std::time::Instant::now() + STOP_WAIT;
    while service_is_active(&unit) && std::time::Instant::now() < stop_deadline {
        if mounts::mount_state(&mount_point) == mounts::MountState::Mounted {
            return Ok(MountReport { mount_point, was_mounted: false });
        }
        std::thread::sleep(std::time::Duration::from_millis(200));
    }
    if config.mount_at_login {
        let _ = std::process::Command::new("systemctl").args(["--user", "enable", &unit]).output();
    }
    let started = std::process::Command::new("systemctl")
        .args(["--user", "start", &unit])
        .output()
        .context("running systemctl --user")?;
    if !started.status.success() {
        anyhow::bail!(
            "could not start the user service {unit}: {}",
            String::from_utf8_lossy(&started.stderr).trim()
        );
    }
    wait_for_mount(mount_point, &unit)
}

/// Wait for the service `unit`, just started, to mount at `mount_point`.
fn wait_for_mount(mount_point: std::path::PathBuf, unit: &str) -> Result<MountReport> {
    let deadline = std::time::Instant::now() + MOUNT_WAIT;
    while std::time::Instant::now() < deadline {
        if mounts::mount_state(&mount_point) == mounts::MountState::Mounted {
            return Ok(MountReport { mount_point, was_mounted: false });
        }
        std::thread::sleep(std::time::Duration::from_millis(250));
    }
    anyhow::bail!("the service started but did not mount within 15 seconds; see `journalctl --user -u {unit}`")
}

/// Whether the user service `unit` is active (not starting, stopping or stopped).
fn service_is_active(unit: &str) -> bool {
    std::process::Command::new("systemctl").args(["--user", "is-active", "--quiet", unit]).status().is_ok_and(|status| status.success())
}

#[derive(Serialize)]
pub struct UnmountReport {
    pub mount_point: PathBuf,
    pub was: mounts::MountState,
}

/// Unmount the mount, lazily if it is a dead one.
pub fn unmount(paths: &Paths) -> Result<UnmountReport> {
    let mount_point = mount_point(paths)?;
    let was = mounts::mount_state(&mount_point);
    if was != mounts::MountState::NotMounted {
        match mounts::unmount(&mount_point, was == mounts::MountState::Stale) {
            // A file manager showing the mount keeps it busy. Detach it as an eject does, so the windows leave it,
            // unless a copy into Upload would be cut short.
            Err(message) if mounts::is_busy(&message) => {
                let uploads = tokio::runtime::Builder::new_current_thread()
                    .enable_all()
                    .build()
                    .map(|runtime| runtime.block_on(verso_linux::dbus::uploads_in_flight()))
                    .unwrap_or_default();
                if let Some((name, _, _)) = uploads.first() {
                    // Short: the apps show it in a toast.
                    anyhow::bail!("{name} is still uploading; try again when it is done");
                }
                mounts::unmount(&mount_point, true).map_err(anyhow::Error::msg)?;
            }
            outcome => outcome.map_err(anyhow::Error::msg)?,
        }
    }
    Ok(UnmountReport { mount_point, was })
}

/// Take away what the mount left in the desktop's shared places: its bookmark in Files' sidebar, its folder while empty,
/// the GVfs drop-in, and every thumbnail under it, our seeds and anything a thumbnailer made or recorded as failed
/// there, since their URIs carry album and person names. At logout, and by the daemon once its program is uninstalled. Returns how many
/// thumbnails went.
pub fn remove_desktop_traces(paths: &Paths, mount_point: &std::path::Path) -> Result<usize> {
    // Verso's participants in Immich Crosslink go with it: signed out or uninstalled, it shows nothing.
    verso_linux::participants::remove_all(paths);
    if let Err(error) = verso_linux::gnome::remove_bookmark(paths, mount_point) {
        eprintln!("warning: could not remove the mount's bookmark from Files' sidebar: {error}");
    }
    verso_linux::gnome::forget_sidebar_entry(paths);
    // The folder the drive was mounted on, while empty: the unmount came first.
    mounts::remove_mount_point(mount_point);
    if let Err(error) = verso_linux::gnome::remove_sidebar_drop_in(paths) {
        eprintln!("warning: could not remove the GVfs drop-in: {error}");
    }
    // Under the resolved path, and the configured one where home is reached through a symlink (both are seeded).
    let mut mount_prefixes = vec![verso_linux::thumbnails::file_uri(&mounts::canonical_mount_point(mount_point))];
    let configured_prefix = verso_linux::thumbnails::file_uri(mount_point);
    if !mount_prefixes.contains(&configured_prefix) {
        mount_prefixes.push(configured_prefix);
    }
    let mut removed = 0;
    for prefix in &mount_prefixes {
        removed += verso_linux::thumbnails::remove_thumbnails_under(&paths.thumbnail_directory, &format!("{}/", prefix.trim_end_matches('/')));
    }
    if let Ok(accounts) = std::fs::read_dir(&paths.cache_directory) {
        for account in accounts.flatten() {
            // The sweep above found them already, unless the mount point moved since; the ledger catches those.
            removed += seeding::remove_seeds(&account.path(), &paths.thumbnail_directory)
                .with_context(|| format!("removing the thumbnails seeded for {}", account.path().display()))?;
        }
    }
    Ok(removed)
}

#[derive(Serialize)]
pub struct LogoutReport {
    /// Whether the session was ended on the server (sessions only; an API key stays valid until deleted in Immich).
    pub session_ended: bool,
    /// Whether the mount had to be unmounted first.
    pub unmounted: bool,
    /// How many seeded thumbnails were removed from the shared thumbnail cache.
    pub seeded_thumbnails_removed: usize,
    /// Whether the keyring items were removed (or there were none to remove).
    pub keyring_item_removed: bool,
    pub removed: Vec<PathBuf>,
    /// The cache directory, where it could not be removed whole: something kept writing into it (a window still open
    /// on the account). Signing out goes on without it; the window removes it again as it signs out.
    pub cache_left: Option<String>,
}


/// Remove `directory` whole, trying again up to `attempts` times, `pause` apart, while something still writes into it
/// (a removal that meets a file written meanwhile fails with the folder not empty). Whether it was there.
fn remove_directory(directory: &Path, attempts: u32, pause: std::time::Duration) -> std::io::Result<bool> {
    let mut tried = 0;
    loop {
        match std::fs::remove_dir_all(directory) {
            Ok(()) => return Ok(true),
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(false),
            Err(error) => {
                tried += 1;
                if tried >= attempts {
                    return Err(error);
                }
                std::thread::sleep(pause);
            }
        }
    }
}

/// Unmount, remove every seeded thumbnail, then the credential and every cache. Settings are kept. The caller ends
/// the session on the server first, while the credential still exists.
///
/// Unmounting first ends a running daemon (it treats it as an eject), the user service is stopped and waited for, and a
/// service no systemd unit runs (the AppImage's, the Flatpak's) is asked to stop over D-Bus, so its background seeding
/// has ended before the caches and thumbnails are removed. A window still open on the account may write into the cache
/// meanwhile: its removal is tried again for a while, and where it still fails, signing out finishes all the same and
/// says what was left.
pub fn logout(paths: &Paths, session_ended: bool) -> Result<LogoutReport> {
    let config = load_config(paths)?;
    let mount_point = paths.expand(&config.mount_path);
    let state = mounts::mount_state(&mount_point);
    if state != mounts::MountState::NotMounted {
        mounts::unmount(&mount_point, state == mounts::MountState::Stale).map_err(anyhow::Error::msg)?;
    }
    for unit in service::user_services() {
        let _ = std::process::Command::new("systemctl").args(["--user", "stop", &unit]).output();
    }
    if let Ok(runtime) = tokio::runtime::Builder::new_current_thread().enable_all().build() {
        runtime.block_on(verso_linux::dbus::stop_daemon(std::time::Duration::from_secs(5)));
    }

    let seeded_thumbnails_removed = remove_desktop_traces(paths, &mount_point)?;

    let keyring_item_removed = remove_from_keyring();

    // Both places a credential file can be: the configured one, and the default one (the fallback without a keyring).
    let mut credentials = vec![paths.default_credential_file()];
    if let Some(configured) = config.credential_file.map(|file| paths.expand(&file)).filter(|file| *file != credentials[0]) {
        credentials.insert(0, configured);
    }
    let mut removed = Vec::new();
    for credential in credentials {
        // A credential is one file, never a folder, whatever the setting says: a mistaken `credential.file = ~` must
        // not take the home folder with it. Only the cache directory, which is ours alone, is removed whole.
        if credential.is_dir() {
            eprintln!("warning: credential.file names a folder ({}); it is left alone", credential.display());
            continue;
        }
        match std::fs::remove_file(&credential) {
            Ok(()) => removed.push(credential),
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => {}
            Err(error) => return Err(error).with_context(|| format!("removing {}", credential.display())),
        }
    }
    let cache_left = match remove_directory(&paths.cache_directory, 20, std::time::Duration::from_millis(150)) {
        Ok(true) => {
            removed.push(paths.cache_directory.clone());
            None
        }
        Ok(false) => None,
        Err(error) => Some(format!("{}: {error}", paths.cache_directory.display())),
    };
    // Signed out, the daemon can only fail at every start, and its unit restarts on failure, so the unit goes off too.
    // The next `verso-service login` says how to turn it on again; the window does it as it signs in.
    for unit in service::user_services() {
        let _ = std::process::Command::new("systemctl").args(["--user", "disable", &unit]).output();
    }
    // An AppImage's service starts at login through an autostart entry, which goes the same way.
    verso_linux::autostart::remove(paths);
    Ok(LogoutReport { session_ended, unmounted: state != mounts::MountState::NotMounted, seeded_thumbnails_removed, keyring_item_removed, removed, cache_left })
}

/// Remove every keyring item Verso made, for any server, if a keyring is reachable. A missing keyring is not
/// an error here.
fn remove_from_keyring() -> bool {
    let Ok(runtime) = tokio::runtime::Builder::new_current_thread().enable_all().build() else {
        return false;
    };
    match runtime.block_on(verso_linux::keyring::remove_all()) {
        Ok(()) => true,
        Err(verso_linux::keyring::KeyringError::Unavailable(_)) => false,
        Err(error) => {
            crate::ui::warn(&format!("could not remove the keyring item: {error}"));
            false
        }
    }
}

#[derive(Serialize)]
pub struct WebReport {
    pub path: PathBuf,
    pub url: String,
}

/// The web address in Immich of the item at `path`, which the running daemon finds (ROADMAP.md, "Open in Immich").
pub fn web(paths: &Paths, path: &std::path::Path) -> Result<WebReport> {
    let path = absolute(path)?;
    let mount_point = mounts::canonical_mount_point(&mount_point(paths)?);
    if mounts::names_below(&path, &mount_point).is_none() {
        anyhow::bail!("{} is not inside the mount at {}", path.display(), mount_point.display());
    }
    if !load_config(paths)?.web_links {
        anyhow::bail!("web links are switched off (web.links): Open in Immich and Copy Immich Link are not offered");
    }
    let path_text = path.to_str().context("the path is not UTF-8")?;
    let runtime = tokio::runtime::Builder::new_current_thread().enable_all().build()?;
    let url = runtime
        .block_on(async { tokio::time::timeout(std::time::Duration::from_secs(15), verso_linux::dbus::web_link(path_text)).await.ok().flatten() })
        .with_context(|| format!("the mount is not running, or did not answer; start it with `{}`", verso_core::product::command("mount")))?;
    if url.is_empty() {
        anyhow::bail!("Immich has no page for {} (only photos, albums, people, places and the sections have one)", path.display());
    }
    Ok(WebReport { path, url })
}

/// `path` from the current folder, with `.` and `..` taken away by name. The current folder is resolved already, and
/// the mount holds no links, so this names the same file as the path does.
fn absolute(path: &std::path::Path) -> Result<PathBuf> {
    use std::path::Component;
    let joined = std::env::current_dir().context("reading the current folder")?.join(path);
    let mut cleaned = PathBuf::new();
    for component in joined.components() {
        match component {
            Component::CurDir => {}
            Component::ParentDir => {
                cleaned.pop();
            }
            other => cleaned.push(other),
        }
    }
    Ok(cleaned)
}

/// Open an address in the default browser.
pub fn open_in_browser(url: &str) -> Result<()> {
    let status = std::process::Command::new("xdg-open").arg(url).status().context("running xdg-open")?;
    anyhow::ensure!(status.success(), "xdg-open could not open {url}");
    Ok(())
}

#[derive(Serialize)]
pub struct ShowReport {
    pub link: String,
    /// `show`, or why not: `invalid`, `cannot-show`, `other-server`, `other-user`, `not-found`, `off`, `unreachable`.
    pub result: String,
    /// Where the item is in the mount, when it is shown.
    pub path: Option<String>,
    /// Why nothing is shown, in a sentence.
    pub message: Option<String>,
}

/// What the running daemon makes of a received link; with `select`, the file manager shows it, and with `notify` a
/// notification says why not.
pub fn show(link: &str, select: bool, notify: bool) -> Result<ShowReport> {
    let runtime = tokio::runtime::Builder::new_current_thread().enable_all().build()?;
    // The daemon gives up on a link after 20 s, and on the file manager after 10 more.
    let (result, detail) = runtime
        .block_on(async {
            tokio::time::timeout(std::time::Duration::from_secs(40), verso_linux::dbus::show_link(link, select, notify)).await.ok().flatten()
        })
        .with_context(|| format!("the mount is not running, or did not answer; start it with `{}`", verso_core::product::command("mount")))?;
    let message = (result != "show").then(|| {
        let (summary, body) = verso_linux::daemon::refusal_message(&result, &detail);
        format!("{summary}: {body}")
    });
    let path = (result == "show").then_some(detail);
    Ok(ShowReport { link: link.to_owned(), result, path, message })
}

/// Whether the app was handed a crosslink: one argument with the immich-crosslink scheme.
pub fn is_crosslink(arguments: &[String]) -> bool {
    matches!(arguments, [link] if link.split_once(':').is_some_and(|(scheme, _)| scheme.eq_ignore_ascii_case(verso_core::links::CROSSLINK_SCHEME)))
}

/// A crosslink from the launcher: the daemon shows it, or notifies why not; with no daemon, a notification says so.
pub fn receive_link(link: &str) -> Result<()> {
    if show(link, true, true).is_err() {
        let runtime = tokio::runtime::Builder::new_current_thread().enable_all().build()?;
        let (summary, body) = (verso_linux::i18n::tr("Verso Drive is not mounted"), verso_linux::i18n::tr("Switch it on in Verso's Preferences, then open the link again."));
        runtime.block_on(verso_linux::notify::notify(summary, body));
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Arc;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::time::Duration;

    fn scratch(name: &str) -> PathBuf {
        let directory = std::env::temp_dir().join(format!("verso-remove-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&directory);
        std::fs::create_dir_all(directory.join("thumbnails/ab")).unwrap();
        std::fs::write(directory.join("thumbnails/ab/one.jpg"), b"picture").unwrap();
        directory
    }

    #[test]
    fn a_directory_goes_whole_and_one_not_there_is_no_error() {
        let directory = scratch("whole");
        assert!(remove_directory(&directory, 3, Duration::from_millis(10)).unwrap());
        assert!(!directory.exists());
        assert!(!remove_directory(&directory, 3, Duration::from_millis(10)).unwrap(), "a cache already gone");
    }

    #[test]
    fn a_directory_still_written_into_goes_once_the_writing_stops() {
        let directory = scratch("written");
        let writing = Arc::new(AtomicBool::new(true));
        let writer = {
            let (directory, writing) = (directory.clone(), writing.clone());
            std::thread::spawn(move || {
                let mut written = 0;
                while writing.load(Ordering::Relaxed) {
                    let folder = directory.join("thumbnails/cd");
                    let _ = std::fs::create_dir_all(&folder);
                    let _ = std::fs::write(folder.join(format!("{written}.jpg")), b"picture");
                    written += 1;
                }
            })
        };
        let stopper = {
            let writing = writing.clone();
            std::thread::spawn(move || {
                std::thread::sleep(Duration::from_millis(200));
                writing.store(false, Ordering::Relaxed);
            })
        };
        let outcome = remove_directory(&directory, 40, Duration::from_millis(25));
        stopper.join().unwrap();
        writer.join().unwrap();
        let outcome = match outcome {
            // The writer may have made the folder again after the last removal: once it stopped, one more goes.
            Ok(_) => remove_directory(&directory, 3, Duration::from_millis(10)),
            error => error,
        };
        assert!(outcome.is_ok(), "{outcome:?}");
        assert!(!directory.exists());
    }
}
