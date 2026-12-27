//! Telling of a newer release (ARCHITECTURE.md, "Updates on Linux"): for packages downloaded from the download page,
//! which no repository updates, the daemon looks once a day and says so once per version, in a notification and on
//! the tray's menu. The look itself is the caller's (`Check`), which has the HTTP client.

use std::future::Future;
use std::path::PathBuf;
use std::pin::Pin;
use std::time::Duration;

use crate::i18n::tr;

/// The newest release, as the download page names it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Release {
    pub version: String,
    /// Its build number (`202612271530`), which tells two builds of one version apart on the beta channel; `None` from
    /// a page that names none.
    pub build: Option<String>,
    /// The page that offers it.
    pub page: String,
}

impl Release {
    /// How it is told of, beside the version `running`: its version, and its build number too where the version
    /// alone is the one running (a newer beta of the same version), in the person's language.
    pub fn named(&self, running: &str) -> String {
        let build = self.build.as_deref().filter(|_| self.version == running);
        // Translators: A version, then the build's number, the time it was built: 1.3.1 (build 202612271530). In About,
        // and where the app tells of a newer build of the version that runs.
        verso_core::product::with_build(&self.version, build, tr("{version} (build {build})"))
    }

    /// What `update-told` keeps of it, so each build is told of once: its version and build number.
    fn told_as(&self) -> String {
        verso_core::product::with_build(&self.version, self.build.as_deref(), "{version} (build {build})")
    }
}

/// The version this program runs as About shows it, the build number beside it, in the person's language.
pub fn version_shown() -> String {
    verso_core::product::with_build(verso_core::product::VERSION, verso_core::product::BUILD, tr("{version} (build {build})"))
}

/// One look at the newest release; `None` when the page cannot be read.
pub type Check = Box<dyn Fn() -> Pin<Box<dyn Future<Output = Option<Release>> + Send>> + Send + Sync>;

const EVERY: Duration = Duration::from_secs(24 * 60 * 60);

/// A look asked for from the tray's Check for Updates, which wakes `follow` at once.
fn requested() -> &'static tokio::sync::Notify {
    static REQUESTED: std::sync::OnceLock<tokio::sync::Notify> = std::sync::OnceLock::new();
    REQUESTED.get_or_init(tokio::sync::Notify::new)
}

/// Look now, as the tray's Check for Updates asks: what is found is told as a daily look tells it, and when nothing
/// newer is out the person who asked is told so.
pub fn check_now() {
    requested().notify_one();
}
/// The first look waits until the session has settled, so it never slows the login.
const FIRST: Duration = Duration::from_secs(5 * 60);

/// A release's version, `major.minor.patch` and a beta's suffix (`0.78.0-beta.2`), ordered as semantic versioning
/// orders them: a beta before the release it leads to, and its parts by number where they are numbers.
#[derive(Debug, PartialEq, Eq)]
struct Version {
    release: (u64, u64, u64),
    beta: Option<Vec<String>>,
}

impl Version {
    fn parse(text: &str) -> Option<Version> {
        let text = text.trim().trim_start_matches('v');
        let (numbers, beta) = match text.split_once('-') {
            Some((numbers, beta)) => (numbers, Some(beta.split('.').map(str::to_owned).collect())),
            None => (text, None),
        };
        let mut parts = numbers.split('.').map(|part| part.parse::<u64>().ok());
        let release = (parts.next()??, parts.next()??, parts.next()??);
        parts.next().is_none().then_some(Version { release, beta })
    }
}

impl Ord for Version {
    fn cmp(&self, other: &Self) -> std::cmp::Ordering {
        use std::cmp::Ordering;
        self.release.cmp(&other.release).then_with(|| match (&self.beta, &other.beta) {
            (None, None) => Ordering::Equal,
            (None, Some(_)) => Ordering::Greater,
            (Some(_), None) => Ordering::Less,
            (Some(mine), Some(theirs)) => {
                for (one, two) in mine.iter().zip(theirs) {
                    let order = match (one.parse::<u64>(), two.parse::<u64>()) {
                        (Ok(one), Ok(two)) => one.cmp(&two),
                        (Ok(_), Err(_)) => Ordering::Less,
                        (Err(_), Ok(_)) => Ordering::Greater,
                        (Err(_), Err(_)) => one.cmp(two),
                    };
                    if order != Ordering::Equal {
                        return order;
                    }
                }
                mine.len().cmp(&theirs.len())
            }
        })
    }
}

impl PartialOrd for Version {
    fn partial_cmp(&self, other: &Self) -> Option<std::cmp::Ordering> {
        Some(self.cmp(other))
    }
}

/// A build: its version and, where known, its build number (`202612271530`). Every build of a version has the version
/// alone and a number of its own, so of one version the higher number is the newer; where either has none (a page or
/// an install from before build numbers), the versions alone compare.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Build<'a> {
    pub version: &'a str,
    pub build: Option<&'a str>,
}

impl<'a> Build<'a> {
    /// This program's build.
    pub fn running() -> Build<'static> {
        Build { version: verso_core::product::VERSION, build: verso_core::product::BUILD }
    }

    /// A release's build.
    pub fn of(release: &'a Release) -> Build<'a> {
        Build { version: &release.version, build: release.build.as_deref() }
    }

    /// How it compares with `other`; `None` where either version is not a release's or a pre-release's.
    fn order(self, other: Build) -> Option<std::cmp::Ordering> {
        let (mine, theirs) = (Version::parse(self.version)?, Version::parse(other.version)?);
        let numbers = self.build.and_then(|build| build.parse::<u64>().ok()).zip(other.build.and_then(|build| build.parse::<u64>().ok()));
        Some(mine.cmp(&theirs).then_with(|| numbers.map_or(std::cmp::Ordering::Equal, |(mine, theirs)| mine.cmp(&theirs))))
    }

    /// A development build's (`0.0.0`), which is not a release's.
    fn of_development(self) -> bool {
        Version::parse(self.version).is_none_or(|version| version.release == (0, 0, 0))
    }
}

/// Whether `latest` is newer than `running`. A development build (`0.0.0`) never is behind: its version is not a
/// release's.
pub fn is_newer(latest: Build, running: Build) -> bool {
    !running.of_development() && latest.order(running) == Some(std::cmp::Ordering::Greater)
}

/// Get Beta Versions' default (`updates.beta`), decided the first time the feed is read: on where `running` is newer
/// than the latest release, `stable` (a beta, whose owner chose betas), off otherwise. `None` for a development build,
/// which has no channel to decide.
pub fn beta_by_default(running: Build, stable: Build) -> Option<bool> {
    (!running.of_development()).then(|| running.order(stable) == Some(std::cmp::Ordering::Greater))
}

/// Look now and then once a day, for as long as the daemon runs. `told` keeps the last build told of, so each is told
/// once, across restarts.
pub async fn follow(check: Check, running: Build<'static>, connection: Option<zbus::Connection>, told: PathBuf) {
    let mut asked = tokio::select! {
        _ = tokio::time::sleep(FIRST) => false,
        _ = requested().notified() => true,
    };
    loop {
        let newer = check().await.filter(|release| is_newer(Build::of(release), running));
        if newer.is_none() && asked {
            crate::notify::notify_in_background(
                // Translators: The heading of a desktop notification after Check for Updates in the top bar icon's
                // menu found nothing newer. {app} is the app's name, Verso.
                tr("{app} is up to date").replace("{app}", verso_core::product::current().name),
                // Translators: The body under "{app} is up to date". {version} is the version running, as 0.78.0.
                tr("{version} is the newest version.").replace("{version}", &version_shown()),
            );
        }
        if let Some(release) = newer {
            log::info!("{} {} is out ({} runs here)", verso_core::product::current().name, release.told_as(), verso_core::product::version_line());
            if let Some(connection) = &connection {
                crate::tray::offer_update(connection, &release).await;
            }
            let already = std::fs::read_to_string(&told).ok().is_some_and(|version| version.trim() == release.told_as());
            if !already {
                crate::notify::notify_in_background(
                    // Translators: The heading of a desktop notification when a newer version of the app is out.
                    // {app} is the app's name, Verso; {version} the new version, as 0.78.0.
                    tr("{app} {version} is available")
                        .replace("{app}", verso_core::product::current().name)
                        .replace("{version}", &release.named(running.version)),
                    // Translators: The body under "{app} {version} is available": where to download it. The web
                    // address stays as it is.
                    tr("Get it from jakob.hviid.phd/verso.").to_owned(),
                );
                if let Some(folder) = told.parent() {
                    let _ = std::fs::create_dir_all(folder);
                }
                let _ = std::fs::write(&told, release.told_as());
            }
        }
        asked = tokio::select! {
            _ = tokio::time::sleep(EVERY) => false,
            _ = requested().notified() => true,
        };
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A build of `version` without a build number, as the pages and installs from before build numbers name it.
    fn plain(version: &str) -> Build<'_> {
        Build { version, build: None }
    }

    fn numbered<'a>(version: &'a str, build: &'a str) -> Build<'a> {
        Build { version, build: Some(build) }
    }

    #[test]
    fn versions_compare_by_their_numbers() {
        assert!(is_newer(plain("2.20.0"), plain("2.19.1")));
        assert!(is_newer(plain("2.10.0"), plain("2.9.9")), "numbers, not text");
        assert!(is_newer(plain("v3.0.0"), plain("2.99.0")));
        assert!(!is_newer(plain("2.19.1"), plain("2.19.1")));
        assert!(!is_newer(plain("2.19.0"), plain("2.19.1")));
        assert!(!is_newer(plain("2.20.0"), plain("0.0.0")), "a development build is never behind");
        assert!(!is_newer(numbered("2.20.0", "202612271530"), plain("0.0.0")));
        assert!(!is_newer(plain("not a version"), plain("2.19.1")));
    }

    #[test]
    fn of_one_version_the_higher_build_is_newer() {
        assert!(is_newer(numbered("1.3.1", "202612281000"), numbered("1.3.1", "202612271530")), "a second beta of 1.3.1");
        assert!(!is_newer(numbered("1.3.1", "202612271530"), numbered("1.3.1", "202612271530")));
        assert!(!is_newer(numbered("1.3.1", "202612271530"), numbered("1.3.1", "202612281000")));
        assert!(is_newer(numbered("1.3.2", "202612271530"), numbered("1.3.1", "202612281000")), "the version first");
        assert!(!is_newer(numbered("1.3.0", "202612291200"), numbered("1.3.1", "202612271530")), "the version first");
    }

    #[test]
    fn a_page_without_build_numbers_compares_the_versions_alone() {
        assert!(is_newer(plain("1.3.2"), numbered("1.3.1", "202612271530")));
        assert!(!is_newer(plain("1.3.1"), numbered("1.3.1", "202612271530")));
        assert!(!is_newer(numbered("1.3.1", "202612281000"), plain("1.3.1")), "nothing says which build runs");
    }

    #[test]
    fn a_release_is_newer_than_the_pre_releases_installs_carry_from_before() {
        assert!(is_newer(numbered("1.3.1", "202612271530"), plain("1.3.1-beta.1")), "the release a beta led to");
        assert!(is_newer(plain("0.78.0"), plain("0.78.0-beta.2")));
        assert!(is_newer(plain("0.78.0-beta.2"), plain("0.78.0-beta.1")));
        assert!(is_newer(plain("0.78.0-beta.10"), plain("0.78.0-beta.9")), "numbers, not text");
        assert!(is_newer(plain("0.78.0-beta.1"), plain("0.77.0")));
        assert!(!is_newer(plain("0.77.0"), plain("0.78.0-beta.1")));
        assert!(!is_newer(numbered("1.3.0", "202612271530"), plain("1.3.1-beta.1")));
    }

    #[test]
    fn betas_are_on_by_default_only_for_a_build_ahead_of_the_release() {
        let stable = numbered("1.3.0", "202612201200");
        assert_eq!(beta_by_default(numbered("1.3.1", "202612271530"), stable), Some(true), "a beta's install");
        assert_eq!(beta_by_default(numbered("1.3.0", "202612201200"), stable), Some(false), "the release's");
        assert_eq!(beta_by_default(numbered("1.2.9", "202612011200"), stable), Some(false), "an older release's");
        assert_eq!(beta_by_default(numbered("1.3.0", "202612221200"), stable), Some(true), "a later build of the release's version");
        assert_eq!(beta_by_default(plain("1.3.1-beta.1"), plain("1.3.0")), Some(true), "a beta from before build numbers");
        assert_eq!(beta_by_default(plain("1.3.1-beta.1"), plain("1.3.1")), Some(false));
        assert_eq!(beta_by_default(plain("0.0.0"), stable), None, "a development build has no channel");
    }

    #[test]
    fn a_newer_build_of_the_version_that_runs_is_named_with_its_number() {
        let release = Release { version: "1.3.1".to_owned(), build: Some("202612281000".to_owned()), page: String::new() };
        assert_eq!(release.named("1.3.1"), "1.3.1 (build 202612281000)");
        assert_eq!(release.named("1.3.0"), "1.3.1");
        assert_eq!(release.told_as(), "1.3.1 (build 202612281000)");
        let from_before = Release { build: None, ..release };
        assert_eq!((from_before.named("1.3.1"), from_before.told_as()), ("1.3.1".to_owned(), "1.3.1".to_owned()));
    }
}
