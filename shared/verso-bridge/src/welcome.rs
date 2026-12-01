//! The welcome and the grid's two settings it shows first, worked out in the core for the Mac and the iPhone as for
//! Linux's window (`verso_core::welcome`). The Swift side keeps the settings in its own defaults under the core's keys,
//! and names looks and pages by their codes.

use verso_core::welcome::{self, GridLook, Look, NewestEnd, Page};

/// The grid's settings a look sets, or a device has (`verso_core::welcome::GridLook`): the newest end's code (`bottom`,
/// `top`), the headings, and square tiles where the platform also lays rows out fitted to the photos (Linux alone).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct WelcomeGrid {
    pub newest_end: String,
    pub month_headings: bool,
    pub squares: Option<bool>,
}

impl From<GridLook> for WelcomeGrid {
    fn from(look: GridLook) -> WelcomeGrid {
        WelcomeGrid { newest_end: look.newest_end.code().to_owned(), month_headings: look.month_headings, squares: look.squares }
    }
}

/// The settings' keys: the newest end, the headings, and the pages seen.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct WelcomeKeys {
    pub newest_end: String,
    pub month_headings: String,
    pub seen: String,
}

#[uniffi::export]
pub fn welcome_keys() -> WelcomeKeys {
    WelcomeKeys {
        newest_end: welcome::NEWEST_END_KEY.to_owned(),
        month_headings: welcome::MONTH_HEADINGS_KEY.to_owned(),
        seen: welcome::SEEN_KEY.to_owned(),
    }
}

/// Every platform's defaults, Photos'.
#[uniffi::export]
pub fn welcome_defaults() -> WelcomeGrid {
    GridLook::defaults(false).into()
}

/// What an install from before the welcome showed, to keep as its settings before the defaults apply.
#[uniffi::export]
pub fn welcome_kept_before(library_oldest_first: bool) -> WelcomeGrid {
    GridLook::kept_before(false, library_oldest_first).into()
}

/// The settings a look sets (`photos`, `immich`); none for a look the core does not know.
#[uniffi::export]
pub fn welcome_look_settings(look: String) -> Option<WelcomeGrid> {
    Look::from_code(&look).map(|look| look.settings(false).into())
}

/// The look a device's settings are (`photos`, `immich`), or none for a mix of the two.
#[uniffi::export]
pub fn welcome_look_of(grid: WelcomeGrid) -> Option<String> {
    let newest_end = NewestEnd::from_code(&grid.newest_end).unwrap_or_default();
    Look::of(GridLook { newest_end, month_headings: grid.month_headings, squares: grid.squares }).map(|look| look.code().to_owned())
}

/// The pages a device has still to see, by their codes (`look`, `more`, `drive`, `backup`), from what it keeps: the
/// platform shows Verso Drive's (`drive`) and backing up's (`backup`) where it has them.
#[uniffi::export]
pub fn welcome_unseen(seen: String, drive: bool, backup: bool) -> Vec<String> {
    welcome::unseen(&seen, &Page::offered(drive, backup)).into_iter().map(|page| page.code().to_owned()).collect()
}

/// What a device keeps once it has seen these pages (by their codes), besides those it had seen.
#[uniffi::export]
pub fn welcome_seen_with(seen: String, pages: Vec<String>) -> String {
    let pages: Vec<Page> = pages.iter().filter_map(|code| Page::from_code(code)).collect();
    welcome::seen_with(&seen, &pages)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn swift_reads_the_looks_and_pages_by_their_codes() {
        let photos = welcome_look_settings("photos".to_owned()).unwrap();
        assert_eq!(photos, WelcomeGrid { newest_end: "bottom".to_owned(), month_headings: false, squares: None });
        assert_eq!(welcome_defaults(), photos);
        assert_eq!(welcome_look_of(photos).as_deref(), Some("photos"));
        assert_eq!(welcome_look_of(welcome_kept_before(false)).as_deref(), Some("immich"));
        assert_eq!(welcome_look_settings("flickr".to_owned()), None);
        assert_eq!(welcome_unseen(String::new(), true, true), ["look", "more", "drive", "backup"]);
        let seen = welcome_seen_with(String::new(), vec!["look".to_owned(), "more".to_owned()]);
        assert_eq!(welcome_unseen(seen, false, false), Vec::<String>::new());
    }
}
