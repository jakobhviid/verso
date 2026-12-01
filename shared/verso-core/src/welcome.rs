//! The welcome, and the grid's two settings it shows first (ROADMAP.md, "The library as Photos or as Immich, and the
//! welcome"): where a timeline's newest photos are, and whether its months have headings. Two looks set them at once,
//! Apple Photos' and Immich's; each setting stays in View Options and changes alone. Linux's window, the Mac and the
//! iPhone (through `verso-bridge`) read the looks, the defaults and the welcome's pages here, each keeping the settings
//! in its own store under the same keys.

/// Where a timeline that opens at its newest photos has them (`grid.newestEnd`): at the bottom, as Photos' library, or
/// at the top, as Immich's.
pub const NEWEST_END_KEY: &str = "grid.newestEnd";
/// Whether each month starts a row of its own under its heading (`grid.monthHeadings`, `true` or `false`), or the
/// months run on in one grid.
pub const MONTH_HEADINGS_KEY: &str = "grid.monthHeadings";
/// The welcome's pages a device has seen, by their codes, comma-separated (`welcome.seen`).
pub const SEEN_KEY: &str = "welcome.seen";

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum NewestEnd {
    #[default]
    Bottom,
    Top,
}

impl NewestEnd {
    /// The code kept, the iPhone's.
    pub fn code(self) -> &'static str {
        match self {
            NewestEnd::Bottom => "bottom",
            NewestEnd::Top => "top",
        }
    }

    pub fn from_code(code: &str) -> Option<NewestEnd> {
        match code {
            "bottom" => Some(NewestEnd::Bottom),
            "top" => Some(NewestEnd::Top),
            _ => None,
        }
    }
}

/// The grid's settings a look sets. `squares` is Linux's alone, the one platform whose grid also lays its rows out
/// fitted to the photos; elsewhere it is none.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct GridLook {
    pub newest_end: NewestEnd,
    pub month_headings: bool,
    pub squares: Option<bool>,
}

impl GridLook {
    /// Every platform's defaults, Photos': newest at the bottom, no headings, and square tiles where a platform has
    /// both kinds.
    pub fn defaults(fitted_rows: bool) -> GridLook {
        Look::Photos.settings(fitted_rows)
    }

    /// What an install from before the welcome showed, kept as its settings before the defaults apply, so it shows the
    /// same until its welcome: months under headings, rows fitted to the photos on Linux, and the newest photos at the
    /// top, or at the bottom where its Library read oldest first from the top.
    pub fn kept_before(fitted_rows: bool, library_oldest_first: bool) -> GridLook {
        GridLook {
            newest_end: if library_oldest_first { NewestEnd::Bottom } else { NewestEnd::Top },
            month_headings: true,
            squares: fitted_rows.then_some(false),
        }
    }
}

/// The two looks the welcome offers.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Look {
    /// Newest at the bottom, one grid, square tiles.
    Photos,
    /// Newest at the top, by month, rows fitted to the photos.
    Immich,
}

impl Look {
    pub const ALL: [Look; 2] = [Look::Photos, Look::Immich];

    pub fn code(self) -> &'static str {
        match self {
            Look::Photos => "photos",
            Look::Immich => "immich",
        }
    }

    pub fn from_code(code: &str) -> Option<Look> {
        Look::ALL.into_iter().find(|look| look.code() == code)
    }

    /// The settings the look sets; `fitted_rows` where the platform has rows fitted to the photos beside squares.
    pub fn settings(self, fitted_rows: bool) -> GridLook {
        match self {
            Look::Photos => GridLook { newest_end: NewestEnd::Bottom, month_headings: false, squares: fitted_rows.then_some(true) },
            Look::Immich => GridLook { newest_end: NewestEnd::Top, month_headings: true, squares: fitted_rows.then_some(false) },
        }
    }

    /// The look the settings are, if they are one; a mix of the two is none.
    pub fn of(grid: GridLook) -> Option<Look> {
        Look::ALL.into_iter().find(|look| look.settings(grid.squares.is_some()) == grid)
    }
}

/// The welcome's pages, in their order.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Page {
    /// Like Apple Photos or like Immich.
    Look,
    /// Folders, Tags and Smart Albums.
    More,
    /// Verso Drive: not in the Flatpak, nor where the platform has none.
    Drive,
    /// Backing up: the iPhone and the iPad.
    Backup,
}

impl Page {
    pub const ALL: [Page; 4] = [Page::Look, Page::More, Page::Drive, Page::Backup];

    pub fn code(self) -> &'static str {
        match self {
            Page::Look => "look",
            Page::More => "more",
            Page::Drive => "drive",
            Page::Backup => "backup",
        }
    }

    pub fn from_code(code: &str) -> Option<Page> {
        Page::ALL.into_iter().find(|page| page.code() == code)
    }

    /// The pages a platform shows, in order.
    pub fn offered(drive: bool, backup: bool) -> Vec<Page> {
        Page::ALL.into_iter().filter(|page| match page {
            Page::Drive => drive,
            Page::Backup => backup,
            _ => true,
        }).collect()
    }
}

/// The pages a device has not seen of those its platform shows, from what it keeps (`welcome.seen`), in order: all of
/// them on a device that never saw the welcome, the ones a later version added on one that did, none once it has seen
/// them all.
pub fn unseen(seen: &str, offered: &[Page]) -> Vec<Page> {
    let seen: Vec<Page> = seen.split(',').filter_map(|code| Page::from_code(code.trim())).collect();
    offered.iter().copied().filter(|page| !seen.contains(page)).collect()
}

/// What a device keeps once it has seen these pages, besides those it had seen (unknown codes, a later version's, kept).
pub fn seen_with(seen: &str, pages: &[Page]) -> String {
    let mut codes: Vec<String> = seen.split(',').map(str::trim).filter(|code| !code.is_empty()).map(str::to_owned).collect();
    for page in pages {
        if !codes.iter().any(|code| code == page.code()) {
            codes.push(page.code().to_owned());
        }
    }
    codes.join(",")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_looks_set_the_settings_and_are_found_from_them() {
        for fitted_rows in [false, true] {
            for look in Look::ALL {
                assert_eq!(Look::of(look.settings(fitted_rows)), Some(look));
            }
        }
        // A mix of the two is neither.
        let mixed = GridLook { newest_end: NewestEnd::Top, month_headings: false, squares: None };
        assert_eq!(Look::of(mixed), None);
        let linux_mixed = GridLook { squares: Some(false), ..Look::Photos.settings(true) };
        assert_eq!(Look::of(linux_mixed), None);
        assert_eq!(GridLook::defaults(true), Look::Photos.settings(true));
        assert_eq!(GridLook::defaults(false).squares, None);
    }

    #[test]
    fn an_earlier_install_keeps_what_it_showed() {
        assert_eq!(Look::of(GridLook::kept_before(true, false)), Some(Look::Immich));
        assert_eq!(Look::of(GridLook::kept_before(false, false)), Some(Look::Immich));
        // Its Library read oldest first from the top: the newest at the bottom, under headings, which is neither look.
        let oldest_first = GridLook::kept_before(false, true);
        assert_eq!(oldest_first.newest_end, NewestEnd::Bottom);
        assert_eq!(Look::of(oldest_first), None);
    }

    #[test]
    fn codes_read_back() {
        for end in [NewestEnd::Bottom, NewestEnd::Top] {
            assert_eq!(NewestEnd::from_code(end.code()), Some(end));
        }
        for page in Page::ALL {
            assert_eq!(Page::from_code(page.code()), Some(page));
        }
        assert_eq!(NewestEnd::from_code("middle"), None);
    }

    #[test]
    fn a_device_sees_each_page_once() {
        let desktop = Page::offered(true, false);
        assert_eq!(desktop, vec![Page::Look, Page::More, Page::Drive]);
        assert_eq!(Page::offered(false, false), vec![Page::Look, Page::More]);
        assert_eq!(Page::offered(true, true), Page::ALL.to_vec());
        assert_eq!(unseen("", &desktop), desktop);
        let seen = seen_with("", &desktop);
        assert_eq!(seen, "look,more,drive");
        assert!(unseen(&seen, &desktop).is_empty());
        // A later version adds a page: that alone is shown.
        let phone = Page::offered(true, true);
        assert_eq!(unseen(&seen, &phone), vec![Page::Backup]);
        // Codes a later version wrote are kept, and nothing is written twice.
        assert_eq!(seen_with("look, later", &[Page::Look, Page::More]), "look,later,more");
    }
}
