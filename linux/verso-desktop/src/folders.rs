//! The Folders pages' choices as Linux remembers them, in `gallery.json`: the cards' order (`folders.order`), and the
//! photo chosen as a folder's cover, for each account (`folderCovers.<account>`: the folder's path on the server to the
//! photo's id). The tree and what a card shows are the core's (`verso_core::folders`), as on the Mac and the iPhone.

use std::cmp::Ordering;
use std::collections::BTreeMap;

use verso_core::names::caseless;

use crate::settings::Settings;

const ORDER: &str = "folders.order";

/// The order of the folders' cards, at every level: by name, A to Z or Z to A.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum Order {
    #[default]
    Name,
    NameReversed,
}

impl Order {
    pub const ALL: [Order; 2] = [Order::Name, Order::NameReversed];

    pub fn code(self) -> &'static str {
        match self {
            Order::Name => "name",
            Order::NameReversed => "name-reversed",
        }
    }

    pub fn from_code(code: &str) -> Option<Order> {
        Order::ALL.into_iter().find(|order| order.code() == code)
    }

    /// Two folders' names in this order, any case.
    pub fn compare(self, first: &str, second: &str) -> Ordering {
        match self {
            Order::Name => caseless(first, second),
            Order::NameReversed => caseless(second, first),
        }
    }
}

/// The order chosen, A to Z when none was.
pub fn load_order(settings: &Settings) -> Order {
    settings.get(ORDER).and_then(|code| Order::from_code(&code)).unwrap_or_default()
}

pub fn save_order(order: Order, settings: &Settings) {
    settings.set(ORDER, Some(order.code()));
}

/// Where an account's chosen covers are kept: by the account's key (`Connection::account_key`), as its smart albums.
pub fn covers_key(account: &str) -> String {
    format!("folderCovers.{account}")
}

/// An account's chosen covers: each folder's path to its photo's id.
pub fn covers(settings: &Settings, account: &str) -> BTreeMap<String, String> {
    settings.get(&covers_key(account)).and_then(|text| serde_json::from_str(&text).ok()).unwrap_or_default()
}

/// The photo chosen as the cover of the folder at `path`, if one is.
pub fn cover(settings: &Settings, account: &str, path: &str) -> Option<String> {
    covers(settings, account).remove(trimmed(path))
}

/// Choose the photo of `id` as the cover of the folder at `path`, or, for none, go back to the automatic cover.
pub fn set_cover(settings: &Settings, account: &str, path: &str, id: Option<&str>) {
    let mut covers = covers(settings, account);
    match id {
        Some(id) => covers.insert(trimmed(path).to_owned(), id.to_owned()),
        None => covers.remove(trimmed(path)),
    };
    let text = (!covers.is_empty()).then(|| serde_json::to_string(&covers).unwrap_or_default());
    settings.set(&covers_key(account), text.as_deref());
}

/// A path without its trailing `/`, as the core's tree names folders.
fn trimmed(path: &str) -> &str {
    path.trim_end_matches('/')
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_order_is_remembered_and_reverses_the_names() {
        let folder = tempfile::tempdir().unwrap();
        let settings = Settings::open(&folder.path().join("gallery.json"));
        assert_eq!(load_order(&settings), Order::Name);
        save_order(Order::NameReversed, &settings);
        assert_eq!(settings.get(ORDER).as_deref(), Some("name-reversed"));
        assert_eq!(load_order(&Settings::open(&folder.path().join("gallery.json"))), Order::NameReversed);
        settings.set(ORDER, Some("sideways"));
        assert_eq!(load_order(&settings), Order::Name, "an unknown order is the default");
        let mut names = vec!["beta", "Alpha", "gamma"];
        names.sort_by(|first, second| Order::Name.compare(first, second));
        assert_eq!(names, ["Alpha", "beta", "gamma"]);
        names.sort_by(|first, second| Order::NameReversed.compare(first, second));
        assert_eq!(names, ["gamma", "beta", "Alpha"]);
    }

    #[test]
    fn covers_are_kept_for_each_account_and_folder() {
        let folder = tempfile::tempdir().unwrap();
        let path = folder.path().join("gallery.json");
        let settings = Settings::open(&path);
        assert_eq!(cover(&settings, "me", "/photos/Trip"), None);
        set_cover(&settings, "me", "/photos/Trip", Some("a1"));
        set_cover(&settings, "me", "/photos/Home/", Some("b2"));
        set_cover(&settings, "someone else", "/photos/Trip", Some("c3"));
        let reread = Settings::open(&path);
        assert_eq!(cover(&reread, "me", "/photos/Trip").as_deref(), Some("a1"));
        assert_eq!(cover(&reread, "me", "/photos/Home").as_deref(), Some("b2"), "a trailing slash is the same folder");
        assert_eq!(cover(&reread, "someone else", "/photos/Trip").as_deref(), Some("c3"));
        assert_eq!(reread.get("folderCovers.me").as_deref(), Some(r#"{"/photos/Home":"b2","/photos/Trip":"a1"}"#));
        set_cover(&settings, "me", "/photos/Trip", Some("a2"));
        assert_eq!(cover(&settings, "me", "/photos/Trip").as_deref(), Some("a2"), "a new choice replaces the old");
        set_cover(&settings, "me", "/photos/Trip", None);
        set_cover(&settings, "me", "/photos/Home", None);
        assert_eq!(cover(&settings, "me", "/photos/Trip"), None);
        assert_eq!(settings.get("folderCovers.me"), None, "no covers, no key");
        assert_eq!(cover(&settings, "someone else", "/photos/Trip").as_deref(), Some("c3"));
    }
}
