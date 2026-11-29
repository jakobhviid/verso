//! Smart albums: a search saved under a name, shown among the albums and run again each time one opens
//! (ARCHITECTURE.md, "Smart albums"). Immich has no place for such a rule, so each platform keeps them for each account
//! on its own side: Linux in the window's `gallery.json`, the Mac, the iPhone and the iPad in iCloud's key-value store
//! with a copy in the app's defaults.
//!
//! A rule is the search the Mac and the iPhone already keep among their recent searches (`recent_searches::Search`, the
//! JSON their `SearchQuery` encodes), on every platform: the words and where they are looked for, every filter and the
//! order. Linux's window turns its own search into that shape and back. The albums are one JSON array, in name order.

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::recent_searches::Search;

/// A smart album: its id (a UUID, as Foundation writes one), its name and its rule.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SmartAlbum {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub search: Search,
}

/// Why a smart album was not saved.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Refused {
    /// Its name is empty, or nothing but spaces.
    NoName,
    /// Its rule has neither words nor a filter: it would be the whole library.
    NothingToLookFor,
    /// No smart album has the id given (another device deleted it meanwhile).
    Unknown,
}

/// The smart albums kept; none from what is not a JSON array of them, and an entry without an id or a name left out.
pub fn read(stored: &str) -> Vec<SmartAlbum> {
    let albums: Vec<SmartAlbum> = serde_json::from_str(stored).unwrap_or_default();
    ordered(albums.into_iter().filter(|album| !album.id.is_empty() && !album.name.trim().is_empty()).collect())
}

/// The smart albums as they are kept.
pub fn json(albums: &[SmartAlbum]) -> String {
    serde_json::to_string(albums).unwrap_or_else(|_| "[]".to_owned())
}

/// By name, as the albums page lists them, whatever the case; two of the same name by id.
fn ordered(mut albums: Vec<SmartAlbum>) -> Vec<SmartAlbum> {
    albums.sort_by(|first, second| first.name.to_lowercase().cmp(&second.name.to_lowercase()).then_with(|| first.id.cmp(&second.id)));
    albums
}

/// The smart albums once one is saved: a new one with an id of its own (`id` none), or the one of `id` with its name
/// and rule replaced; with the id saved. Its name is trimmed. Two may have the same name, as two albums may.
pub fn save(albums: Vec<SmartAlbum>, id: Option<&str>, name: &str, search: Search) -> Result<(Vec<SmartAlbum>, String), Refused> {
    let name = name.trim();
    if name.is_empty() {
        return Err(Refused::NoName);
    }
    if search.text.trim().is_empty() && !search.filters() {
        return Err(Refused::NothingToLookFor);
    }
    let mut albums = albums;
    let id = match id {
        Some(id) => {
            let album = albums.iter_mut().find(|album| album.id == id).ok_or(Refused::Unknown)?;
            album.name = name.to_owned();
            album.search = search;
            id.to_owned()
        }
        None => {
            let id = crate::sidebar::new_uuid().ok_or(Refused::Unknown)?;
            albums.push(SmartAlbum { id: id.clone(), name: name.to_owned(), search });
            id
        }
    };
    Ok((ordered(albums), id))
}

/// The smart albums once the one of `id` is deleted; the same if there is none.
pub fn delete(mut albums: Vec<SmartAlbum>, id: &str) -> Vec<SmartAlbum> {
    albums.retain(|album| album.id != id);
    albums
}

/// Where Linux keeps an account's smart albums, in `gallery.json`: by the account's key (`Connection::account_key`),
/// as its recent searches.
pub fn linux_key(account: &str) -> String {
    format!("smartAlbums.{account}")
}

/// Where the Mac, the iPhone and the iPad keep an account's smart albums, in iCloud's key-value store and the app's
/// defaults: by the account's user id, which is the server's own UUID for it, and the same whatever address a device
/// reaches the server by. iCloud takes keys of at most 64 bytes: a longer id goes by its SHA-256, in part.
pub fn apple_key(user_id: &str) -> String {
    let key = format!("smartAlbums.{user_id}");
    if key.len() <= 64 {
        return key;
    }
    let digest = Sha256::digest(user_id.as_bytes());
    format!("smartAlbums.{}", digest.iter().take(16).map(|byte| format!("{byte:02x}")).collect::<String>())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeSet;

    fn favorites() -> Search {
        Search { favorites: true, sort: "newest".to_owned(), ..Search::default() }
    }

    #[test]
    fn a_smart_album_is_saved_with_an_id_of_its_own_and_kept_in_name_order() {
        let (albums, beach) = save(Vec::new(), None, "  Beach ", Search { text: "beach".to_owned(), ..Search::default() }).unwrap();
        let (albums, loved) = save(albums, None, "all I love", favorites()).unwrap();
        assert_eq!(beach.len(), 36);
        assert_ne!(beach, loved);
        assert_eq!(albums.iter().map(|album| album.name.as_str()).collect::<Vec<_>>(), ["all I love", "Beach"]);
        // Edited: its name and its rule, in its place in the order.
        let denmark = Search { country: "Denmark".to_owned(), person_ids: BTreeSet::from(["p".to_owned()]), ..Search::default() };
        let (albums, same) = save(albums, Some(&beach), "Zealand", denmark.clone()).unwrap();
        assert_eq!(same, beach);
        assert_eq!(albums.iter().map(|album| (album.name.as_str(), album.search.clone())).collect::<Vec<_>>(), [("all I love", favorites()), ("Zealand", denmark)]);
        assert_eq!(delete(albums.clone(), &loved).len(), 1);
        assert_eq!(delete(albums.clone(), "gone"), albums);
    }

    #[test]
    fn a_smart_album_needs_a_name_and_something_to_look_for() {
        assert_eq!(save(Vec::new(), None, " ", favorites()), Err(Refused::NoName));
        let nothing = Search { text: "  ".to_owned(), sort: "oldest".to_owned(), media_type: "OTHER".to_owned(), ..Search::default() };
        assert_eq!(save(Vec::new(), None, "Everything", nothing), Err(Refused::NothingToLookFor));
        assert_eq!(save(Vec::new(), Some("gone"), "Loved", favorites()), Err(Refused::Unknown));
    }

    #[test]
    fn the_kept_albums_read_back_and_what_is_no_album_is_left_out() {
        let (albums, _) = save(Vec::new(), None, "Loved", favorites()).unwrap();
        let stored = json(&albums);
        assert!(stored.contains(r#""name":"Loved""#) && stored.contains(r#""favorites":true"#), "{stored}");
        assert_eq!(read(&stored), albums);
        // A rule as an older app wrote it, its newer keys missing, reads with their defaults.
        let older = r#"[{"id":"A","name":"Dogs","search":{"text":"dog"}},{"id":"","name":"No id"},{"id":"B","name":" "},{"id":"C","name":"Bare"}]"#;
        let read_back = read(older);
        assert_eq!(read_back.iter().map(|album| album.id.as_str()).collect::<Vec<_>>(), ["C", "A"]);
        assert_eq!(read_back[1].search, Search { text: "dog".to_owned(), ..Search::default() });
        assert!(read("").is_empty() && read("{}").is_empty() && read("garbage").is_empty());
        assert_eq!(json(&[]), "[]");
    }

    #[test]
    fn each_account_keeps_its_own_under_a_key_icloud_takes() {
        assert_eq!(linux_key("4f2a"), "smartAlbums.4f2a");
        assert_eq!(apple_key("6bbe2767-7851-461a-aa2d-afbd3460aa85"), "smartAlbums.6bbe2767-7851-461a-aa2d-afbd3460aa85");
        let long = apple_key(&"x".repeat(60));
        assert_eq!(long.len(), 44);
        assert_ne!(long, apple_key(&"y".repeat(60)));
    }
}
