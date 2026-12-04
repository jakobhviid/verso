//! Verso Drive's switch (`mount.enabled`), turned the same way wherever it is turned: Preferences, the welcome, the top
//! bar menu and `verso-service configure` (ARCHITECTURE.md, "The service runs while Verso Drive is on"). On, the
//! setting is written and the user service enabled and started, and it mounts. Off, nothing is switched off while a
//! file copied into Upload is still uploading, as stopping the service would cut the copy short; else the setting is
//! written and the service disabled and stopped, which unmounts and takes the drive's folder away before this returns.

use std::process::Command;

use verso_core::settings;

use crate::paths::Paths;

/// Why the switch did not turn. `Display` says it in English, for the command line; the window says it in the
/// person's language.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SwitchError {
    /// The drive is not part of this build (the Flatpak, the AppImage).
    NoDrive,
    /// A file copied into Upload is still uploading (its name): switching off would cut its copy short.
    Uploading(String),
    /// The settings could not be read or written.
    Setting(String),
    /// The user service could not be set up, started or stopped: the system's reason.
    Service(String),
}

impl std::fmt::Display for SwitchError {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            SwitchError::NoDrive => write!(formatter, "Verso Drive is not part of this version of {}", verso_core::product::current().name),
            SwitchError::Uploading(name) => write!(formatter, "{name} is still uploading; switch the drive off when it is done"),
            SwitchError::Setting(reason) => write!(formatter, "the setting was not saved: {reason}"),
            SwitchError::Service(reason) => write!(formatter, "the user service did not follow the switch: {reason}"),
        }
    }
}

impl std::error::Error for SwitchError {}

/// Turn the switch: `mount.enabled` written as `on`, then the service started or stopped.
pub async fn switch(paths: &Paths, on: bool) -> Result<(), SwitchError> {
    let updated = settings::set_value(&config_text(paths)?, "mount.enabled", if on { "true" } else { "false" })
        .map_err(|error| SwitchError::Setting(error.to_string()))?;
    apply(paths, &updated, on).await
}

/// Turn the switch to `on` with the settings file's new `text`, as `configure` has it (`set`, or `unset` back to the
/// default): refused while switching off would cut an upload short, then the text written and the service started or
/// stopped.
pub async fn apply(paths: &Paths, text: &str, on: bool) -> Result<(), SwitchError> {
    if !verso_core::product::current().drive {
        return Err(SwitchError::NoDrive);
    }
    if !on {
        refuse_while_uploading().await?;
    }
    write(paths, text)?;
    if on { start(paths) } else { stop() }
}

/// Refused while a file copied into Upload is still uploading, which the running daemon says (`Uploads`); none runs,
/// none uploads.
pub async fn refuse_while_uploading() -> Result<(), SwitchError> {
    match crate::dbus::uploads_in_flight().await.into_iter().next() {
        Some((name, _, _)) => Err(SwitchError::Uploading(name)),
        None => Ok(()),
    }
}

/// `mount.enabled` written as `on`, and nothing else done: for the daemon, which stops itself after it.
pub fn write_switch(paths: &Paths, on: bool) -> Result<(), SwitchError> {
    let updated = settings::set_value(&config_text(paths)?, "mount.enabled", if on { "true" } else { "false" })
        .map_err(|error| SwitchError::Setting(error.to_string()))?;
    write(paths, &updated)
}

fn config_text(paths: &Paths) -> Result<String, SwitchError> {
    match std::fs::read_to_string(paths.config_file()) {
        Ok(text) => Ok(text),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(String::new()),
        Err(error) => Err(SwitchError::Setting(format!("{}: {error}", paths.config_file().display()))),
    }
}

/// The settings file replaced whole, so a reader never sees half of it.
fn write(paths: &Paths, text: &str) -> Result<(), SwitchError> {
    let failed = |error: std::io::Error| SwitchError::Setting(format!("{}: {error}", paths.config_file().display()));
    std::fs::create_dir_all(&paths.config_directory).map_err(failed)?;
    let temporary = paths.config_file().with_extension("toml.tmp");
    std::fs::write(&temporary, text).map_err(failed)?;
    std::fs::rename(&temporary, paths.config_file()).map_err(failed)
}

/// The user service, written first where no install brought one, enabled and started again, which mounts.
fn start(paths: &Paths) -> Result<(), SwitchError> {
    let unit = crate::service::ensure_user_service(paths).map_err(|error| SwitchError::Service(error.to_string()))?;
    for verb in ["enable", "restart"] {
        systemctl(&[verb, &unit])?;
    }
    Ok(())
}

/// The user service disabled and stopped: `systemctl` waits for the daemon to unmount and leave. One that was never
/// installed has nothing to stop.
fn stop() -> Result<(), SwitchError> {
    match crate::service::installed_user_service() {
        Some(unit) => systemctl(&["disable", "--now", &unit]),
        None => Ok(()),
    }
}

/// `systemctl --user`, its own messages kept off stdout, which `--json` reserves for one document.
fn systemctl(arguments: &[&str]) -> Result<(), SwitchError> {
    let outcome = Command::new("systemctl").arg("--user").args(arguments).output().map_err(|error| SwitchError::Service(format!("systemctl: {error}")))?;
    if outcome.status.success() {
        Ok(())
    } else {
        Err(SwitchError::Service(String::from_utf8_lossy(&outcome.stderr).trim().to_owned()))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_switch_is_written_whole_and_keeps_the_rest() {
        let folder = tempfile::tempdir().unwrap();
        let mut paths = Paths::from_environment();
        paths.config_directory = folder.path().join("verso");
        std::fs::create_dir_all(&paths.config_directory).unwrap();
        std::fs::write(paths.config_file(), "[server]\nurl = \"https://photos.example.org\"\n").unwrap();
        write_switch(&paths, true).unwrap();
        let text = std::fs::read_to_string(paths.config_file()).unwrap();
        let config = verso_core::settings::Config::from_toml(&text).unwrap();
        assert!(config.mount_enabled);
        assert_eq!(config.server_url.as_deref(), Some("https://photos.example.org"), "the rest stays: {text}");
        assert!(!paths.config_file().with_extension("toml.tmp").exists());
    }

    #[test]
    fn the_command_line_says_why_in_english() {
        assert_eq!(SwitchError::Uploading("IMG_0001.jpg".to_owned()).to_string(), "IMG_0001.jpg is still uploading; switch the drive off when it is done");
    }
}
