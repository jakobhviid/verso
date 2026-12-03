//! A search as the Mac gallery makes one: words in one of four places (what photos show, file names, descriptions,
//! the text in photos), narrowed by filters (people, place, camera, dates, media type, not in an album, archived,
//! favorites, rating), in an order; the recent searches, kept as the core keeps them (`verso_core::recent_searches`);
//! and the smart albums, searches saved under a name, each a rule in the core's shape (`verso_core::smart_albums`).

use chrono::{DateTime, NaiveDate, TimeZone, Utc};
use immich_api::search::AssetQuery;
use immich_api::{AssetKind, SmartQuery, Visibility};

use verso_core::grid_options::MediaType;
use verso_core::recent_searches::{self, Search};
use verso_core::smart_albums::{self, Refused, SmartAlbum};
pub use verso_core::recent_searches::{Mode, Words};
use crate::library::Source;
use crate::settings::Settings;
use verso_linux::i18n::{to_translate, tr_n};
use verso_linux::to_translate_in;

/// The results' order: as found (smart search's best first, otherwise newest first), or by date.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum Order {
    #[default]
    Default,
    NewestFirst,
    OldestFirst,
}

/// What narrows a search; empty, nothing does.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct Filters {
    /// People, by id and name.
    pub people: Vec<(String, String)>,
    pub country: Option<String>,
    pub state: Option<String>,
    pub city: Option<String>,
    pub make: Option<String>,
    pub model: Option<String>,
    pub lens: Option<String>,
    pub taken_after: Option<NaiveDate>,
    pub taken_before: Option<NaiveDate>,
    pub media_type: MediaType,
    pub not_in_album: bool,
    /// Only archived photos.
    pub archived: bool,
    pub favorites: bool,
    pub rating: Option<u8>,
}

/// One filter that is set, to show as a chip and take away again.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Chip {
    Person(usize),
    Country,
    State,
    City,
    Make,
    Model,
    Lens,
    TakenAfter,
    TakenBefore,
    MediaType,
    NotInAlbum,
    Archived,
    Favorites,
    Rating,
}

impl Filters {
    pub fn is_empty(&self) -> bool {
        *self == Filters::default()
    }

    /// The filters set, each with what its chip says.
    pub fn chips(&self, text: impl Fn(&str) -> String) -> Vec<(Chip, String)> {
        let mut chips: Vec<(Chip, String)> = self.people.iter().enumerate().map(|(index, (_, name))| (Chip::Person(index), name.clone())).collect();
        let mut add = |chip: Chip, label: Option<String>| {
            if let Some(label) = label {
                chips.push((chip, label));
            }
        };
        add(Chip::Country, self.country.clone());
        add(Chip::State, self.state.clone());
        add(Chip::City, self.city.clone());
        add(Chip::Make, self.make.clone());
        add(Chip::Model, self.model.clone());
        add(Chip::Lens, self.lens.clone());
        add(Chip::TakenAfter, self.taken_after.map(|date| {
            // Translators: A filter's chip above Search's results, and part of a smart album's summary on its card:
            // only photos taken on or after a day. {date} is the day, as 2024-03-31.
            text(to_translate("From {date}")).replace("{date}", &date.format("%Y-%m-%d").to_string())
        }));
        add(Chip::TakenBefore, self.taken_before.map(|date| {
            // Translators: A filter's chip above Search's results, and part of a smart album's summary on its card:
            // only photos taken on or before a day. {date} is the day, as 2024-03-31.
            text(to_translate("Until {date}")).replace("{date}", &date.format("%Y-%m-%d").to_string())
        }));
        add(Chip::MediaType, match self.media_type {
            MediaType::All => None,
            // Translators: A filter's chip above Search's results, and part of a smart album's summary on its card:
            // only photos, no videos.
            MediaType::Photos => Some(text(to_translate_in!("filter", "Photos"))),
            MediaType::Videos => Some(text(to_translate("Videos"))),
        });
        add(Chip::NotInAlbum, self.not_in_album.then(|| text(to_translate("Not in an Album"))));
        add(Chip::Archived, self.archived.then(|| text(to_translate("Archived"))));
        // Translators: A filter's chip above Search's results, and part of a smart album's summary on its card: only
        // the photos marked as favorites.
        add(Chip::Favorites, self.favorites.then(|| text(to_translate_in!("filter", "Favorites"))));
        // A count takes its language's plural form, which `text` cannot give, so it is looked up here.
        add(Chip::Rating, self.rating.map(|stars| {
            // Translators: How many stars a photo is rated: a choice of the Rating row in Search's filters, and the
            // filter's chip above the results. {count} is from 1 to 5.
            tr_n("{count} Star", "{count} Stars", u64::from(stars)).replace("{count}", &stars.to_string())
        }));
        chips
    }

    /// Take one filter away; a place or camera takes those below it too, as they were chosen within it.
    pub fn remove(&mut self, chip: Chip) {
        match chip {
            Chip::Person(index) => {
                if index < self.people.len() {
                    self.people.remove(index);
                }
            }
            Chip::Country => {
                self.country = None;
                self.state = None;
                self.city = None;
            }
            Chip::State => {
                self.state = None;
                self.city = None;
            }
            Chip::City => self.city = None,
            Chip::Make => {
                self.make = None;
                self.model = None;
                self.lens = None;
            }
            Chip::Model => self.model = None,
            Chip::Lens => self.lens = None,
            Chip::TakenAfter => self.taken_after = None,
            Chip::TakenBefore => self.taken_before = None,
            Chip::MediaType => self.media_type = MediaType::All,
            Chip::NotInAlbum => self.not_in_album = false,
            Chip::Archived => self.archived = false,
            Chip::Favorites => self.favorites = false,
            Chip::Rating => self.rating = None,
        }
    }

    /// The filters as a search query.
    pub fn query(&self) -> AssetQuery {
        let start = |date: NaiveDate| Utc.from_utc_datetime(&date.and_hms_opt(0, 0, 0).unwrap_or_default());
        let taken = match (self.taken_after, self.taken_before) {
            (None, None) => None,
            (after, before) => {
                let from = after.map_or_else(|| Utc.timestamp_opt(0, 0).single().unwrap_or_default(), start);
                // "Before" includes that day: up to the start of the next.
                let to = before.and_then(|date| date.succ_opt()).map_or_else(|| Utc.with_ymd_and_hms(9999, 1, 1, 0, 0, 0).single().unwrap_or_default(), start);
                Some(from..to)
            }
        };
        AssetQuery {
            person_ids: (!self.people.is_empty()).then(|| self.people.iter().map(|(id, _)| id.clone()).collect()),
            country: self.country.clone(),
            state: self.state.clone(),
            city: self.city.clone(),
            camera_make: self.make.clone(),
            camera_model: self.model.clone(),
            lens_model: self.lens.clone(),
            taken,
            kind: match self.media_type {
                MediaType::All => None,
                MediaType::Photos => Some(AssetKind::Image),
                MediaType::Videos => Some(AssetKind::Video),
            },
            not_in_album: self.not_in_album,
            visibility: self.archived.then_some(Visibility::Archive),
            favorites_only: self.favorites,
            rating: self.rating,
            ..AssetQuery::default()
        }
    }
}

/// What the page reads for words, filters and an order; `None` for neither words nor filters (the landing page).
pub fn source(mode: Mode, text: &str, filters: &Filters, order: Order) -> Option<Source> {
    let text = text.trim();
    if text.is_empty() && filters.is_empty() {
        return None;
    }
    let mut query = filters.query();
    query.oldest_first = order == Order::OldestFirst;
    if text.is_empty() {
        return Some(Source::Search(Box::new(query)));
    }
    Some(match mode {
        Mode::Context => Source::Smart(Box::new(SmartQuery { text: Some(text.to_owned()), filter: query, ..SmartQuery::default() }), order),
        Mode::FileName => Source::Search(Box::new(AssetQuery { file_name: Some(text.to_owned()), ..query })),
        Mode::Description => Source::Search(Box::new(AssetQuery { description: Some(text.to_owned()), ..query })),
        Mode::Text => Source::Search(Box::new(AssetQuery { ocr: Some(text.to_owned()), ..query })),
    })
}

/// The recent searches of an account (one per server and user), newest first.
pub fn recent(settings: &Settings, account: &str) -> Vec<Words> {
    settings.get(&recent_searches::linux_key(account)).map(|text| recent_searches::read_words(&text)).unwrap_or_default()
}

/// Remember a search first; the same words in the same place move up rather than repeat (`verso_core::recent_searches`).
pub fn remember(settings: &Settings, account: &str, search: Words) {
    let kept = recent(settings, account);
    let remembered = recent_searches::remember_words(kept.clone(), search);
    if remembered != kept {
        settings.set(&recent_searches::linux_key(account), Some(&recent_searches::words_lines(&remembered)));
    }
}

pub fn clear_recent(settings: &Settings, account: &str) {
    settings.set(&recent_searches::linux_key(account), None);
}

/// Foundation's reference date, 2001-01-01 at midnight UTC, in seconds since 1970: a rule's dates count from it.
const REFERENCE_DATE: i64 = 978_307_200;

/// A search as a smart album's rule, in the shape the Mac and the iPhone keep one. A date is its day at midnight UTC.
pub fn rule(mode: Mode, text: &str, filters: &Filters, order: Order) -> Search {
    let day = |date: NaiveDate| date.and_hms_opt(0, 0, 0).map(|midnight| (midnight.and_utc().timestamp() - REFERENCE_DATE) as f64);
    Search {
        text: text.trim().to_owned(),
        mode: mode.apple_name().to_owned(),
        sort: match order {
            Order::Default => "automatic",
            Order::NewestFirst => "newest",
            Order::OldestFirst => "oldest",
        }
        .to_owned(),
        person_ids: filters.people.iter().map(|(id, _)| id.clone()).collect(),
        person_names: filters.people.iter().cloned().collect(),
        country: filters.country.clone().unwrap_or_default(),
        state: filters.state.clone().unwrap_or_default(),
        city: filters.city.clone().unwrap_or_default(),
        make: filters.make.clone().unwrap_or_default(),
        model: filters.model.clone().unwrap_or_default(),
        lens_model: filters.lens.clone().unwrap_or_default(),
        taken_after: filters.taken_after.and_then(day),
        taken_before: filters.taken_before.and_then(day),
        media_type: match filters.media_type {
            MediaType::All => "",
            MediaType::Photos => "IMAGE",
            MediaType::Videos => "VIDEO",
        }
        .to_owned(),
        archived: filters.archived,
        favorites: filters.favorites,
        not_in_album: filters.not_in_album,
        rating: filters.rating.map(i64::from),
    }
}

/// A smart album's rule as the window's search: where its words are looked for, the words, the filters and the order.
pub fn from_rule(rule: &Search) -> (Mode, String, Filters, Order) {
    let text = |value: &str| Some(value.to_owned()).filter(|value| !value.is_empty());
    let day = |seconds: f64| DateTime::from_timestamp(seconds.floor() as i64 + REFERENCE_DATE, 0).map(|instant| instant.date_naive());
    let filters = Filters {
        people: rule.person_ids.iter().map(|id| (id.clone(), rule.person_names.get(id).cloned().unwrap_or_default())).collect(),
        country: text(&rule.country),
        state: text(&rule.state),
        city: text(&rule.city),
        make: text(&rule.make),
        model: text(&rule.model),
        lens: text(&rule.lens_model),
        taken_after: rule.taken_after.and_then(day),
        taken_before: rule.taken_before.and_then(day),
        media_type: match rule.media_type.as_str() {
            "IMAGE" => MediaType::Photos,
            "VIDEO" => MediaType::Videos,
            _ => MediaType::All,
        },
        not_in_album: rule.not_in_album,
        archived: rule.archived,
        favorites: rule.favorites,
        rating: rule.rating.and_then(|stars| u8::try_from(stars).ok()).filter(|stars| (1..=5).contains(stars)),
    };
    let order = match rule.sort.as_str() {
        "newest" => Order::NewestFirst,
        "oldest" => Order::OldestFirst,
        _ => Order::Default,
    };
    (Mode::from_apple_name(&rule.mode).unwrap_or_default(), rule.text.clone(), filters, order)
}

/// What a smart album shows: its rule's search, read each time it opens.
pub fn smart_album_source(album: &SmartAlbum) -> Option<Source> {
    let (mode, text, filters, order) = from_rule(&album.search);
    source(mode, &text, &filters, order)
}

/// The smart albums of an account, by name.
pub fn smart_albums(settings: &Settings, account: &str) -> Vec<SmartAlbum> {
    settings.get(&smart_albums::linux_key(account)).map(|text| smart_albums::read(&text)).unwrap_or_default()
}

/// Save a smart album: a new one (`id` none), or the one of `id` with its name and rule replaced. Its id, or why not.
pub fn save_smart_album(settings: &Settings, account: &str, id: Option<&str>, name: &str, rule: Search) -> Result<String, Refused> {
    let (albums, id) = smart_albums::save(smart_albums(settings, account), id, name, rule)?;
    settings.set(&smart_albums::linux_key(account), Some(&smart_albums::json(&albums)));
    Ok(id)
}

pub fn delete_smart_album(settings: &Settings, account: &str, id: &str) {
    let albums = smart_albums::delete(smart_albums(settings, account), id);
    settings.set(&smart_albums::linux_key(account), (!albums.is_empty()).then(|| smart_albums::json(&albums)).as_deref());
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn no_words_and_no_filters_is_the_landing_page_and_filters_alone_search() {
        assert!(source(Mode::Context, "  ", &Filters::default(), Order::Default).is_none());
        let favorites = Filters { favorites: true, ..Filters::default() };
        match source(Mode::Context, "", &favorites, Order::OldestFirst) {
            Some(Source::Search(query)) => assert!(query.favorites_only && query.oldest_first),
            other => panic!("{other:?}"),
        }
    }

    #[test]
    fn words_go_where_the_mode_says_with_the_filters() {
        let filters = Filters { city: Some("Aarhus".into()), not_in_album: true, ..Filters::default() };
        match source(Mode::FileName, "IMG", &filters, Order::Default) {
            Some(Source::Search(query)) => {
                assert_eq!(query.file_name.as_deref(), Some("IMG"));
                assert_eq!(query.city.as_deref(), Some("Aarhus"));
                assert!(query.not_in_album);
            }
            other => panic!("{other:?}"),
        }
        match source(Mode::Context, "a dog", &filters, Order::NewestFirst) {
            Some(Source::Smart(query, order)) => {
                assert_eq!(query.text.as_deref(), Some("a dog"));
                assert_eq!(query.filter.city.as_deref(), Some("Aarhus"));
                assert_eq!(order, Order::NewestFirst);
            }
            other => panic!("{other:?}"),
        }
    }

    #[test]
    fn chips_name_each_filter_and_taking_a_place_takes_those_within_it() {
        let mut filters = Filters { country: Some("Denmark".into()), city: Some("Aarhus".into()), rating: Some(4), favorites: true, ..Filters::default() };
        let labels: Vec<String> = filters.chips(|text| verso_linux::i18n::tr(text).to_owned()).into_iter().map(|(_, label)| label).collect();
        assert_eq!(labels, ["Denmark", "Aarhus", "Favorites", "4 Stars"]);
        filters.remove(Chip::Country);
        assert_eq!((filters.country.clone(), filters.city.clone()), (None, None));
    }

    #[test]
    fn dates_include_the_last_day_and_archived_means_only_archived() {
        let filters = Filters { taken_before: NaiveDate::from_ymd_opt(2024, 3, 31), archived: true, ..Filters::default() };
        let query = filters.query();
        assert_eq!(query.taken.unwrap().end, Utc.with_ymd_and_hms(2024, 4, 1, 0, 0, 0).unwrap());
        assert_eq!(query.visibility, Some(Visibility::Archive));
    }

    #[test]
    fn recent_searches_put_the_newest_first_without_repeating() {
        let folder = tempfile::tempdir().unwrap();
        let settings = Settings::open(&folder.path().join("settings.json"));
        remember(&settings, "me", Words { mode: Mode::Context, text: "dog".into() });
        remember(&settings, "me", Words { mode: Mode::FileName, text: "IMG".into() });
        remember(&settings, "me", Words { mode: Mode::Context, text: "dog".into() });
        let texts: Vec<String> = recent(&settings, "me").into_iter().map(|search| search.text).collect();
        assert_eq!(texts, ["dog", "IMG"]);
        assert!(recent(&settings, "someone else").is_empty());
        clear_recent(&settings, "me");
        assert!(recent(&settings, "me").is_empty());
    }

    #[test]
    fn a_search_saved_as_a_smart_album_reads_back_as_the_same_search() {
        let filters = Filters {
            people: vec![("p1".into(), "Ada".into()), ("p2".into(), "Bo".into())],
            country: Some("Denmark".into()),
            city: Some("Aarhus".into()),
            lens: Some("50mm".into()),
            taken_after: NaiveDate::from_ymd_opt(1999, 12, 31),
            taken_before: NaiveDate::from_ymd_opt(2024, 2, 29),
            media_type: MediaType::Videos,
            not_in_album: true,
            favorites: true,
            rating: Some(4),
            ..Filters::default()
        };
        let saved = rule(Mode::Description, " birthday ", &filters, Order::OldestFirst);
        assert_eq!((saved.text.as_str(), saved.mode.as_str(), saved.sort.as_str(), saved.media_type.as_str()), ("birthday", "Description", "oldest", "VIDEO"));
        // The Mac's dates: seconds since 2001, here the day's midnight in UTC.
        assert_eq!(saved.taken_before, Some(730_857_600.0));
        assert_eq!(from_rule(&saved), (Mode::Description, "birthday".to_owned(), filters, Order::OldestFirst));
        let words = rule(Mode::Context, "a dog", &Filters::default(), Order::Default);
        assert_eq!(from_rule(&words), (Mode::Context, "a dog".to_owned(), Filters::default(), Order::Default));
    }

    #[test]
    fn smart_albums_are_kept_for_each_account_and_open_as_their_search() {
        let folder = tempfile::tempdir().unwrap();
        let settings = Settings::open(&folder.path().join("settings.json"));
        let loved = rule(Mode::Context, "", &Filters { favorites: true, ..Filters::default() }, Order::NewestFirst);
        let id = save_smart_album(&settings, "me", None, "Loved", loved.clone()).unwrap();
        let everything = rule(Mode::Context, "", &Filters::default(), Order::NewestFirst);
        assert_eq!(save_smart_album(&settings, "me", None, "Everything", everything), Err(Refused::NothingToLookFor));
        assert!(smart_albums(&settings, "someone else").is_empty());
        save_smart_album(&settings, "me", Some(&id), "Hearts", loved).unwrap();
        let kept = smart_albums(&Settings::open(&folder.path().join("settings.json")), "me");
        assert_eq!(kept.iter().map(|album| album.name.as_str()).collect::<Vec<_>>(), ["Hearts"]);
        match smart_album_source(&kept[0]) {
            Some(Source::Search(query)) => assert!(query.favorites_only && !query.oldest_first),
            other => panic!("{other:?}"),
        }
        delete_smart_album(&settings, "me", &id);
        assert!(smart_albums(&settings, "me").is_empty());
        assert_eq!(settings.get(&smart_albums::linux_key("me")), None);
    }
}
