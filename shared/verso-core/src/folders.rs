//! The server's folders as the gallery shows them on every platform (ARCHITECTURE.md, "The server's folders"): the tree
//! made from Immich's list of the folders that hold photos, where the Folders page starts, and what each folder's card
//! shows: how many folders and items it holds, and which of its photos (or its subfolders') are its cover. Each platform
//! reads a folder's photos itself as a card that needs them comes into view, and keeps what `summary` makes of them for
//! the session. A folder's cover may be one of its photos the person chose (`summary`'s `cover`), which each platform
//! keeps itself, as smart albums are kept; and Search finds folders by their names (`FolderTree::matching`).

use std::cmp::Ordering;
use std::collections::HashMap;

use chrono::NaiveDateTime;
use immich_api::{AssetDetails, Visibility};

/// How many photos a folder's card shows: its cover, large, and two more beside it.
pub const CARD_PHOTOS: usize = 3;

/// A folder on the server, as its card and its page show it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Folder {
    /// Its path on the server (`/data/library/Trip`), which names it to Immich.
    pub path: String,
    /// The last part of its path.
    pub name: String,
    /// It holds photos itself, not only folders.
    pub has_photos: bool,
    /// The folders directly in it, by path, in the order of their names.
    pub subfolders: Vec<String>,
    /// The folders whose photos its card shows, by path, at most three: itself where it holds photos, then, for each of
    /// its first subfolders, the folder that subfolder's own cover comes from.
    pub cover_from: Vec<String>,
}

/// The server's folders, from Immich's list of the folders that hold photos (`GET /view/folder/unique-paths`), which
/// leaves out their parents: the tree has those too.
#[derive(Debug, Clone, Default)]
pub struct FolderTree {
    folders: HashMap<String, Folder>,
    /// The folders at the top, by path, in the order of their names.
    top: Vec<String>,
}

impl FolderTree {
    /// The tree of `paths`, each folder's subfolders in the order `order` gives their names (the person's language's,
    /// `names`). A trailing `/` makes no difference, as to Immich.
    pub fn new(paths: &[String], order: impl Fn(&str, &str) -> Ordering) -> FolderTree {
        let mut folders: HashMap<String, Folder> = HashMap::new();
        let mut top: Vec<String> = Vec::new();
        for path in paths {
            let mut parent: Option<String> = None;
            for ancestor in ancestry(path) {
                if !folders.contains_key(&ancestor) {
                    let name = ancestor.rsplit('/').next().unwrap_or(&ancestor).to_owned();
                    let folder = Folder { path: ancestor.clone(), name, has_photos: false, subfolders: Vec::new(), cover_from: Vec::new() };
                    folders.insert(ancestor.clone(), folder);
                    match &parent {
                        Some(parent) => folders.get_mut(parent).expect("a parent comes first").subfolders.push(ancestor.clone()),
                        None => top.push(ancestor.clone()),
                    }
                }
                parent = Some(ancestor);
            }
            if let Some(folder) = parent.and_then(|path| folders.get_mut(&path)) {
                folder.has_photos = true;
            }
        }
        let names: HashMap<String, String> = folders.values().map(|folder| (folder.path.clone(), folder.name.clone())).collect();
        let by_name = |first: &String, second: &String| order(&names[first], &names[second]).then_with(|| first.cmp(second));
        top.sort_by(by_name);
        for folder in folders.values_mut() {
            folder.subfolders.sort_by(by_name);
        }
        let mut tree = FolderTree { folders, top };
        let covers: Vec<(String, Vec<String>)> = tree.folders.keys().map(|path| (path.clone(), tree.covers_of(path))).collect();
        for (path, cover_from) in covers {
            if let Some(folder) = tree.folders.get_mut(&path) {
                folder.cover_from = cover_from;
            }
        }
        tree
    }

    /// The folder at `path`, if the server has one there.
    pub fn folder(&self, path: &str) -> Option<&Folder> {
        self.folders.get(trimmed(path))
    }

    /// The folders directly in `path`, in the order of their names; the top's for `""`.
    pub fn folders_in(&self, path: &str) -> Vec<&Folder> {
        let inside = match trimmed(path) {
            "" => &self.top,
            path => match self.folders.get(path) {
                Some(folder) => &folder.subfolders,
                None => return Vec::new(),
            },
        };
        inside.iter().filter_map(|path| self.folders.get(path)).collect()
    }

    /// Where the Folders page starts: past the folders at the top that hold nothing but one folder each (`/data`
    /// above `/data/library` and `/data/upload`), so its first cards are a choice; `""` where the top already is one.
    pub fn start(&self) -> &str {
        let mut start = "";
        loop {
            match self.folders_in(start).as_slice() {
                [only] if !only.has_photos => start = &only.path,
                _ => return start,
            }
        }
    }

    /// The folders whose names hold every word of `words` (as typed, any case), each before the folders in it and in
    /// the order of their names, at most `limit`: Search's folders. None for nothing typed.
    pub fn matching(&self, words: &str, limit: usize) -> Vec<&Folder> {
        let words: Vec<String> = words.split_whitespace().map(str::to_lowercase).collect();
        if words.is_empty() {
            return Vec::new();
        }
        self.all()
            .into_iter()
            .filter(|folder| {
                let name = folder.name.to_lowercase();
                words.iter().all(|word| name.contains(word.as_str()))
            })
            .take(limit)
            .collect()
    }

    /// Every folder, each before the folders in it, in the order of their names.
    pub fn all(&self) -> Vec<&Folder> {
        let mut all = Vec::with_capacity(self.folders.len());
        let mut waiting: Vec<&String> = self.top.iter().rev().collect();
        while let Some(path) = waiting.pop() {
            let Some(folder) = self.folders.get(path) else { continue };
            all.push(folder);
            waiting.extend(folder.subfolders.iter().rev());
        }
        all
    }

    /// The folders a card takes its photos from: the folder itself where it holds photos, then its first subfolders'
    /// covers, three folders in all.
    fn covers_of(&self, path: &str) -> Vec<String> {
        let Some(folder) = self.folders.get(path) else { return Vec::new() };
        let own = folder.has_photos.then(|| folder.path.clone());
        let mut cover_from: Vec<String> = own.into_iter().collect();
        for subfolder in &folder.subfolders {
            if cover_from.len() == CARD_PHOTOS {
                break;
            }
            if let Some(cover) = self.cover_folder(subfolder) {
                cover_from.push(cover.to_owned());
            }
        }
        cover_from
    }

    /// The folder a folder's cover comes from: itself where it holds photos, else its first subfolder's, down to the
    /// first folder below it that holds any (every folder at the end of a branch does).
    fn cover_folder<'tree>(&'tree self, path: &'tree str) -> Option<&'tree str> {
        let folder = self.folders.get(path)?;
        if folder.has_photos {
            return Some(&folder.path);
        }
        self.cover_folder(folder.subfolders.first()?)
    }
}

/// A path without its trailing `/`.
fn trimmed(path: &str) -> &str {
    path.trim_end_matches('/')
}

/// The folders a path goes through, its own last: `/data`, `/data/library`, `/data/library/Trip`. None for the root.
fn ancestry(path: &str) -> Vec<String> {
    let path = trimmed(path);
    let mut ancestry: Vec<String> = path
        .match_indices('/')
        .map(|(index, _)| &path[..index])
        .filter(|ancestor| !ancestor.is_empty() && !ancestor.ends_with('/'))
        .map(str::to_owned)
        .collect();
    if !path.is_empty() {
        ancestry.push(path.to_owned());
    }
    ancestry
}

/// A photo or video directly in a folder, as its card weighs it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FolderPhoto {
    pub id: String,
    /// When it was taken: the wall clock where it was taken.
    pub taken: Option<NaiveDateTime>,
    /// In the trash or the Locked Folder, which a folder's page leaves out.
    pub hidden: bool,
}

impl From<&AssetDetails> for FolderPhoto {
    fn from(details: &AssetDetails) -> FolderPhoto {
        FolderPhoto {
            id: details.id.clone(),
            taken: Some(details.local_date_time.unwrap_or_else(|| details.file_created_at.naive_utc())),
            hidden: details.is_trashed || details.visibility == Visibility::Locked,
        }
    }
}

/// What a folder's card needs of the photos directly in it, which each platform keeps for the session.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct FolderSummary {
    /// How many photos and videos it holds, as its page shows them.
    pub count: usize,
    /// Its newest photos, newest first, at most three: the first is its cover, as its page shows it first.
    pub newest: Vec<String>,
}

/// A folder's photos, summed up for its card: the hidden left out, the newest first (those without a date last, the
/// server's order kept among photos alike), and `cover`, the photo the person chose for it, first of all while it is
/// one of them; a cover deleted, hidden or moved out of the folder gives way to the newest. Every card that takes its
/// photos from the folder shows the chosen one first, as the folder's own does.
pub fn summary(photos: impl IntoIterator<Item = FolderPhoto>, cover: Option<&str>) -> FolderSummary {
    let mut shown: Vec<FolderPhoto> = photos.into_iter().filter(|photo| !photo.hidden).collect();
    shown.sort_by(|first, second| match (first.taken, second.taken) {
        (Some(first), Some(second)) => second.cmp(&first),
        (Some(_), None) => Ordering::Less,
        (None, Some(_)) => Ordering::Greater,
        (None, None) => Ordering::Equal,
    });
    if let Some(chosen) = cover.and_then(|cover| shown.iter().position(|photo| photo.id == cover)) {
        let photo = shown.remove(chosen);
        shown.insert(0, photo);
    }
    FolderSummary { count: shown.len(), newest: shown.into_iter().take(CARD_PHOTOS).map(|photo| photo.id).collect() }
}

/// The photos a folder's card shows, its cover first, from the summaries of its `cover_from` folders in that order:
/// the newest of each folder, then each one's next, three in all. A folder not read yet (`None`) holds back those
/// after it, so a photo once shown keeps its place as the rest come in.
pub fn card_photos(summaries: &[Option<&FolderSummary>]) -> Vec<String> {
    let read: Vec<&FolderSummary> = summaries.iter().map_while(|summary| *summary).collect();
    let mut shown: Vec<String> = Vec::new();
    for round in 0..CARD_PHOTOS {
        for summary in &read {
            if shown.len() == CARD_PHOTOS {
                return shown;
            }
            if let Some(id) = summary.newest.get(round).filter(|id| !shown.contains(id)) {
                shown.push(id.clone());
            }
        }
    }
    shown
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::names::caseless;

    fn tree(paths: &[&str]) -> FolderTree {
        FolderTree::new(&paths.iter().map(|path| path.to_string()).collect::<Vec<_>>(), caseless)
    }

    fn names(folders: &[&Folder]) -> Vec<String> {
        folders.iter().map(|folder| folder.name.clone()).collect()
    }

    fn photo(id: &str, taken: Option<&str>, hidden: bool) -> FolderPhoto {
        FolderPhoto { id: id.to_owned(), taken: taken.map(|taken| NaiveDateTime::parse_from_str(taken, "%Y-%m-%d %H:%M").unwrap()), hidden }
    }

    #[test]
    fn the_tree_has_the_parents_the_server_leaves_out() {
        let folders = tree(&["/data/upload/u1/00/01", "/data/upload/u1/00/02", "/data/upload/u1/01/aa", "/data/library/Trip", "/data/library/Trip/Day 2", "/photos"]);
        assert_eq!(names(&folders.folders_in("")), ["data", "photos"]);
        let data = folders.folder("/data").unwrap();
        assert!(!data.has_photos);
        assert_eq!(data.subfolders, ["/data/library", "/data/upload"]);
        assert!(folders.folder("/photos").unwrap().has_photos);
        let trip = folders.folder("/data/library/Trip").unwrap();
        assert!(trip.has_photos);
        assert_eq!(trip.subfolders, ["/data/library/Trip/Day 2"]);
        assert_eq!(names(&folders.folders_in("/data/upload/u1/00/")), ["01", "02"], "a trailing slash is the same folder");
        assert!(folders.folders_in("/nowhere").is_empty());
    }

    #[test]
    fn subfolders_go_in_the_order_of_their_names() {
        let folders = tree(&["/p/beta", "/p/Alpha", "/p/gamma", "/p/alpha"]);
        assert_eq!(names(&folders.folders_in("/p")), ["Alpha", "alpha", "beta", "gamma"], "names alike go by path");
        let reversed = FolderTree::new(&["/p/a".to_owned(), "/p/b".to_owned()], |first, second| second.cmp(first));
        assert_eq!(names(&reversed.folders_in("/p")), ["b", "a"], "the platform's order is followed");
    }

    #[test]
    fn the_page_starts_past_folders_that_hold_one_folder_alone() {
        assert_eq!(tree(&["/mnt/photos/2024", "/mnt/photos/2025"]).start(), "/mnt/photos");
        assert_eq!(tree(&["/data/upload/u1", "/data/library/x"]).start(), "/data");
        assert_eq!(tree(&["/mnt/photos", "/mnt/photos/2024"]).start(), "/mnt", "a folder with photos of its own is a card");
        assert_eq!(tree(&["/a/x", "/b/y"]).start(), "");
        assert_eq!(tree(&[]).start(), "");
        assert_eq!(tree(&["relative/path"]).start(), "relative");
    }

    #[test]
    fn every_folder_comes_before_those_in_it() {
        let folders = tree(&["/b/two", "/a", "/b/one/deep"]);
        let paths: Vec<&str> = folders.all().iter().map(|folder| folder.path.as_str()).collect();
        assert_eq!(paths, ["/a", "/b", "/b/one", "/b/one/deep", "/b/two"]);
    }

    #[test]
    fn a_card_takes_its_photos_from_itself_then_its_first_subfolders() {
        let folders = tree(&["/trips/2023/Rome", "/trips/2023/Oslo", "/trips/2024/Bergen/Day 1", "/trips/2025", "/trips/2026", "/trips/own", "/trips"]);
        // Itself first where it holds photos, then each first subfolder's cover, three in all.
        assert_eq!(folders.folder("/trips").unwrap().cover_from, ["/trips", "/trips/2023/Oslo", "/trips/2024/Bergen/Day 1"]);
        // A folder without photos of its own takes its first subfolders' covers, down to the first that holds any.
        assert_eq!(folders.folder("/trips/2024").unwrap().cover_from, ["/trips/2024/Bergen/Day 1"]);
        assert_eq!(folders.folder("/trips/2023").unwrap().cover_from, ["/trips/2023/Oslo", "/trips/2023/Rome"]);
        assert_eq!(folders.folder("/trips/2025").unwrap().cover_from, ["/trips/2025"]);
    }

    #[test]
    fn a_folder_is_summed_up_newest_first_without_the_hidden() {
        let summed = summary(vec![
            photo("old", Some("2020-01-01 10:00"), false),
            photo("undated", None, false),
            photo("new", Some("2024-06-01 10:00"), false),
            photo("trashed", Some("2025-01-01 10:00"), true),
            photo("middle", Some("2022-03-01 10:00"), false),
        ], None);
        assert_eq!(summed, FolderSummary { count: 4, newest: vec!["new".into(), "middle".into(), "old".into()] });
        assert_eq!(summary(vec![photo("a", None, false), photo("b", None, false)], None).newest, ["a", "b"], "the server's order among photos alike");
        assert_eq!(summary(Vec::new(), None), FolderSummary::default());
    }

    #[test]
    fn a_chosen_cover_comes_first_while_it_is_one_of_the_folders_photos() {
        let photos = || vec![
            photo("new", Some("2024-06-01 10:00"), false),
            photo("middle", Some("2022-03-01 10:00"), false),
            photo("old", Some("2020-01-01 10:00"), false),
            photo("oldest", Some("2019-01-01 10:00"), false),
            photo("trashed", Some("2025-01-01 10:00"), true),
        ];
        assert_eq!(summary(photos(), Some("oldest")).newest, ["oldest", "new", "middle"], "chosen first, then the newest");
        assert_eq!(summary(photos(), Some("middle")).newest, ["middle", "new", "old"]);
        assert_eq!(summary(photos(), Some("oldest")).count, 4, "the count is the page's");
        assert_eq!(summary(photos(), Some("gone")).newest, ["new", "middle", "old"], "a cover no longer here gives way");
        assert_eq!(summary(photos(), Some("trashed")).newest, ["new", "middle", "old"], "a hidden cover gives way");
    }

    #[test]
    fn search_finds_folders_whose_names_hold_every_word() {
        let folders = tree(&["/trips/2023 Rome", "/trips/Rome by night", "/trips/Oslo", "/work/rome-office", "/Romania"]);
        let found = |words: &str| folders.matching(words, 10).iter().map(|folder| folder.path.clone()).collect::<Vec<_>>();
        assert_eq!(found("rome"), ["/trips/2023 Rome", "/trips/Rome by night", "/work/rome-office"], "any case, in the tree's order");
        assert_eq!(found("ROM"), ["/Romania", "/trips/2023 Rome", "/trips/Rome by night", "/work/rome-office"]);
        assert_eq!(found("night rome"), ["/trips/Rome by night"], "every word, in any order");
        assert_eq!(found("  "), Vec::<String>::new(), "nothing typed finds nothing");
        assert_eq!(folders.matching("rom", 2).len(), 2, "at most the limit");
        assert_eq!(found("trips"), ["/trips"], "the name alone, not the path");
    }

    #[test]
    fn a_card_shows_the_newest_of_each_folder_in_turn() {
        let own = FolderSummary { count: 5, newest: vec!["o1".into(), "o2".into(), "o3".into()] };
        let first = FolderSummary { count: 1, newest: vec!["f1".into()] };
        let second = FolderSummary { count: 2, newest: vec!["s1".into(), "s2".into()] };
        let empty = FolderSummary::default();
        assert_eq!(card_photos(&[Some(&own)]), ["o1", "o2", "o3"]);
        assert_eq!(card_photos(&[Some(&own), Some(&first), Some(&second)]), ["o1", "f1", "s1"]);
        assert_eq!(card_photos(&[Some(&first), Some(&second)]), ["f1", "s1", "s2"]);
        assert_eq!(card_photos(&[Some(&empty), Some(&first)]), ["f1"], "a folder of hidden photos gives none");
        assert_eq!(card_photos(&[Some(&own), None, Some(&second)]), ["o1", "o2", "o3"], "one not read holds back those after it");
        assert_eq!(card_photos(&[None, Some(&own)]), Vec::<String>::new());
        assert_eq!(card_photos(&[Some(&first), Some(&first)]), ["f1"], "a photo shows once");
    }
}
