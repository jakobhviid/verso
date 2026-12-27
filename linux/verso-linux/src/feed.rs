//! The look at Verso's page for a newer release (ARCHITECTURE.md, "Updates on Linux"), and which installs make it: the
//! rpm and the deb, which nothing else updates, built as `verso_core::product::VERSO_PACKAGE`, whose `updates.check`
//! is on until switched off. Every other product reads the setting as off; Homebrew updates its own, the Flatpak is
//! installed again for a newer one, and a development build has no release to compare (`crate::updates`). The service
//! looks while Verso Drive is on, the window while it is off.
//!
//! The same rpm and deb go to the beta channel and then, unchanged, to the stable one, so the channel is a setting,
//! Get Beta Versions (`updates.beta`), not the build's: decided by the first look, on where this build is newer than
//! the latest release, and kept from then on.

use std::path::Path;
use std::time::Duration;

use verso_core::settings::{self, Config};
use crate::paths::Paths;
use crate::updates::{Build, Check, Release};

/// Written by Verso's page for its latest release (site/build.py): the version, the build number and the page's address.
const LATEST: &str = "https://jakob.hviid.phd/verso/latest.json";
/// Written by the page for the beta channel, in the same shape: the newest beta where one is ahead of the latest
/// release, else the release, as the beta channel takes both. An install with Get Beta Versions on looks here.
const BETA: &str = "https://jakob.hviid.phd/verso/beta.json";

#[derive(serde::Deserialize)]
struct Latest {
    version: String,
    /// Missing from a page written before build numbers: then the versions alone compare.
    #[serde(default)]
    build: Option<String>,
    page: String,
}

/// Whether this install looks: with `updates.check` on, as only the rpm's and the deb's product reads it unless it was
/// switched off, and never under Homebrew or in a Flatpak, whatever the setting.
pub fn wanted(config: &Config) -> bool {
    if !config.update_check || std::env::var_os("FLATPAK_ID").is_some() {
        return false;
    }
    let program = std::env::current_exe().and_then(|program| program.canonicalize()).unwrap_or_default();
    !installed_by_homebrew(&program)
}

/// A program in Homebrew's cellar or a cask's folder, which `brew upgrade` keeps current.
fn installed_by_homebrew(program: &Path) -> bool {
    let text = program.to_string_lossy();
    ["/Caskroom/", "/Cellar/", "/.linuxbrew/"].iter().any(|part| text.contains(part))
}

/// One look, as the service or the window makes it once a day, at this install's channel (`updates.beta`, read at
/// each look): the beta channel where Get Beta Versions is on, else the latest release. Undecided, the latest release
/// is read first and decides it. Nothing is sent but the request and its User-Agent.
pub fn check() -> Check {
    Box::new(|| Box::pin(look(Paths::from_environment())))
}

async fn look(paths: Paths) -> Option<Release> {
    let client = reqwest::Client::builder()
        .user_agent(verso_core::product::user_agent())
        .timeout(Duration::from_secs(30))
        .build()
        .ok()?;
    let chosen = std::fs::read_to_string(paths.config_file()).ok().and_then(|text| Config::from_toml(&text).ok()).and_then(|config| config.update_beta);
    let beta = match chosen {
        Some(beta) => beta,
        None => {
            let stable = latest(&client, LATEST).await?;
            let Some(beta) = crate::updates::beta_by_default(Build::running(), Build::of(&stable)) else { return Some(stable) };
            log::info!("updates: Get Beta Versions {} by default, as {} runs and {} is the latest release",
                if beta { "on" } else { "off" }, verso_core::product::version_line(), Build::of(&stable).version);
            if let Err(error) = remember(&paths, beta) {
                log::warn!("updates: Get Beta Versions not kept: {error}");
            }
            if !beta {
                return Some(stable);
            }
            beta
        }
    };
    latest(&client, feed(beta)).await
}

/// The feed an install looks at, by Get Beta Versions.
fn feed(beta: bool) -> &'static str {
    if beta { BETA } else { LATEST }
}

/// Get Beta Versions' default kept in the settings, as the person would set it, the rest of the file as it was.
fn remember(paths: &Paths, beta: bool) -> Result<(), String> {
    let text = match std::fs::read_to_string(paths.config_file()) {
        Ok(text) => text,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => String::new(),
        Err(error) => return Err(error.to_string()),
    };
    let updated = settings::set_value(&text, "updates.beta", if beta { "true" } else { "false" }).map_err(|error| error.to_string())?;
    std::fs::create_dir_all(&paths.config_directory).map_err(|error| error.to_string())?;
    let temporary = paths.config_file().with_extension("toml.tmp");
    std::fs::write(&temporary, updated).map_err(|error| error.to_string())?;
    std::fs::rename(&temporary, paths.config_file()).map_err(|error| error.to_string())
}

async fn latest(client: &reqwest::Client, feed: &str) -> Option<Release> {
    let response = client.get(feed).send().await.ok()?.error_for_status().ok()?;
    read(&response.text().await.ok()?)
}

fn read(text: &str) -> Option<Release> {
    let latest: Latest = serde_json::from_str(text).ok()?;
    Some(Release { version: latest.version, build: latest.build.filter(|build| !build.is_empty()), page: latest.page })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn homebrew_installs_are_left_to_homebrew() {
        assert!(installed_by_homebrew(Path::new("/home/linuxbrew/.linuxbrew/Caskroom/verso/2.19.1/verso/verso-service")));
        assert!(installed_by_homebrew(Path::new("/home/linuxbrew/.linuxbrew/Cellar/verso/2.19.1/bin/verso-service")));
        assert!(!installed_by_homebrew(Path::new("/usr/bin/verso-service")));
        assert!(!installed_by_homebrew(Path::new("/home/me/.local/bin/verso-service")));
    }

    #[test]
    fn get_beta_versions_chooses_the_feed() {
        assert_eq!(feed(true), BETA);
        assert_eq!(feed(false), LATEST);
    }

    #[test]
    fn the_page_is_read_with_its_build_number_or_without() {
        let numbered = read(r#"{"version": "1.3.1", "build": "202612271530", "page": "https://jakob.hviid.phd/verso/"}"#).expect("it reads");
        assert_eq!((numbered.version.as_str(), numbered.build.as_deref()), ("1.3.1", Some("202612271530")));
        let from_before = read(r#"{"version": "1.3.0", "page": "https://jakob.hviid.phd/verso/"}"#).expect("it reads");
        assert_eq!((from_before.version.as_str(), from_before.build), ("1.3.0", None));
        assert!(read(r#"{"page": "https://jakob.hviid.phd/verso/"}"#).is_none());
    }

    #[test]
    fn the_default_is_kept_with_the_rest_of_the_settings() {
        let folder = tempfile::tempdir().unwrap();
        let mut paths = Paths::from_environment();
        paths.config_directory = folder.path().join("verso");
        remember(&paths, true).unwrap();
        assert_eq!(Config::from_toml_for(&std::fs::read_to_string(paths.config_file()).unwrap(), &verso_core::product::VERSO_PACKAGE).unwrap().update_beta, Some(true));
        std::fs::write(paths.config_file(), "[server]\nurl = \"https://photos.example.org\"\n").unwrap();
        remember(&paths, false).unwrap();
        let text = std::fs::read_to_string(paths.config_file()).unwrap();
        let config = Config::from_toml_for(&text, &verso_core::product::VERSO_PACKAGE).unwrap();
        assert_eq!(config.update_beta, Some(false));
        assert_eq!(config.server_url.as_deref(), Some("https://photos.example.org"), "the rest stays: {text}");
        assert!(!paths.config_file().with_extension("toml.tmp").exists());
    }

    #[test]
    fn the_setting_turns_it_off() {
        let off = Config::from_toml("[updates]\ncheck = false\n").expect("the settings parse");
        assert!(!wanted(&off));
    }

    #[test]
    fn the_packages_look_and_the_tarball_does_not() {
        use verso_core::product::{VERSO, VERSO_PACKAGE};
        assert!(wanted(&Config::from_toml_for("", &VERSO_PACKAGE).expect("the settings parse")));
        assert!(!wanted(&Config::from_toml_for("[updates]\ncheck = true\n", &VERSO).expect("the settings parse")));
    }
}
