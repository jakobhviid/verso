//! How the gallery arranges what it shows, worked out in the core for the Mac and the iPhone as for Linux's window
//! (ARCHITECTURE.md, "Verso on the Mac"): the Library's Years and Months (`verso_core::overview`), the map's clusters
//! (`verso_core::map`), the Duplicates page's order (`verso_core::duplicates`), which shared links show
//! (`verso_core::shared_links`), how far an album or a link reaches (`verso_core::sharing`), People's filter
//! (`verso_core::people`), Places' groups and order (`verso_core::places`), the albums' view settings
//! (`verso_core::albums`) and the server's folders with their cards' photos (`verso_core::folders`). The Swift side names a timeline's months by their bucket (`2025-03-01`), as its grid does,
//! and gets them back the same way; a choice kept in its settings goes by its code, the same on Linux, and a list it
//! sorts or filters comes back as the places of its items.

use std::cmp::Ordering;
use std::collections::HashMap;
use std::time::SystemTime;

use chrono::{DateTime, Utc};
use immich_api::map::MapMarker;
use immich_api::timeline::YearMonth;
use immich_api::{AssetQuery, ServerVersion, SharedLink, SharedLinkKind, TimelineScope};
use verso_core::duplicates::{self, Measure, SortBy};
use verso_core::shared_links::{self, Arrangement, Filter};
use verso_core::sharing::Audience;
use verso_core::names::caseless;
use verso_core::grid_options::Query;
use verso_core::{albums, folders, grid_options, map, overview, people, places};

use crate::gallery::{GalleryVersion, TimelineSettings, TimelineSource};

/// A month of the timeline, as the grid has it: its bucket and how many photos it holds.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct OverviewMonth {
    pub bucket: String,
    pub count: u32,
}

/// A year of the Library's Years.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct OverviewYear {
    /// The year, `2025`.
    pub id: String,
    /// Its months' buckets, in the grid's order.
    pub months: Vec<String>,
    /// The bucket of the month its card shows a photo from: its fullest (the first of them on a tie).
    pub key_month: String,
}

/// A photo of a month, as the mosaic picks from it.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct OverviewPhoto {
    pub id: String,
    /// When it was taken: the wall clock where it was taken, written as UTC, as the timeline's dates are.
    pub taken: Option<SystemTime>,
    pub is_video: bool,
}

/// A photo picked for a month's mosaic, and the day of the month it shows (none for a photo without a date).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct OverviewPick {
    pub id: String,
    pub day: Option<u32>,
}

/// The Library's years, from the timeline's months in the grid's order, each year where it first comes. Sections that
/// are not a month (a search's) are left out.
#[uniffi::export]
pub fn overview_years(months: Vec<OverviewMonth>) -> Vec<OverviewYear> {
    let mut buckets: HashMap<YearMonth, String> = HashMap::new();
    let mut counted: Vec<(YearMonth, u32)> = Vec::new();
    for month in months {
        let Some(parsed) = YearMonth::parse(&month.bucket) else { continue };
        buckets.entry(parsed).or_insert(month.bucket);
        counted.push((parsed, month.count));
    }
    let bucket = |month: &YearMonth| buckets.get(month).cloned().unwrap_or_else(|| month.bucket_key());
    overview::years(&counted)
        .into_iter()
        .map(|year| OverviewYear {
            id: format!("{:04}", year.year),
            months: year.months.iter().map(bucket).collect(),
            key_month: bucket(&year.key_month),
        })
        .collect()
}

/// A month's mosaic: one photo from each of up to `limit` days, spread over the month, in the grid's order; within a
/// day the photo in the middle, and a still before a video (`verso_core::overview::picks`).
#[uniffi::export]
pub fn overview_picks(photos: Vec<OverviewPhoto>, limit: u32) -> Vec<OverviewPick> {
    let photos: Vec<overview::Photo> = photos
        .into_iter()
        .map(|photo| overview::Photo {
            id: photo.id,
            taken: photo.taken.map(|taken| DateTime::<Utc>::from(taken).naive_utc()),
            is_video: photo.is_video,
        })
        .collect();
    overview::picks(&photos, limit as usize).into_iter().map(|pick| OverviewPick { id: pick.id, day: pick.day }).collect()
}

/// A photo on the map, as the clusters gather it.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct MapPhoto {
    pub id: String,
    pub latitude: f64,
    pub longitude: f64,
}

/// Photos close together on the map, shown as one pin.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct MapCluster {
    /// The first photo's id, by id order: it names the cluster and gives its picture.
    pub id: String,
    pub latitude: f64,
    pub longitude: f64,
    /// Every photo in it, by id.
    pub assets: Vec<String>,
    /// The box that holds its photos, a hair wider, as Immich's timeline takes it (`bbox`: west, south, east, north).
    pub bbox: String,
}

/// The clusters of the photos in a view centred on (`latitude`, `longitude`) and `latitude_span` by `longitude_span`
/// degrees, in cells whose edges stay put as the view moves, by id (`verso_core::map::clusters`). Photos whose place
/// is not on the map are left out, and a view that is not a number has none.
#[uniffi::export]
pub fn map_clusters(photos: Vec<MapPhoto>, latitude: f64, longitude: f64, latitude_span: f64, longitude_span: f64) -> Vec<MapCluster> {
    let markers: Vec<MapMarker> =
        photos.into_iter().map(|photo| MapMarker { id: photo.id, lat: photo.latitude, lon: photo.longitude, ..MapMarker::default() }).collect();
    map::clusters(&markers, latitude, longitude, latitude_span, longitude_span)
        .into_iter()
        .map(|cluster| {
            let bbox = cluster.bounds.bbox();
            MapCluster { id: cluster.id, latitude: cluster.latitude, longitude: cluster.longitude, assets: cluster.assets, bbox }
        })
        .collect()
}

/// A photo of a group of duplicates, as the page's order and its first choice read it.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct DuplicatesPhoto {
    pub id: String,
    /// The bytes of its original; none when Immich told none.
    pub size: Option<u64>,
}

/// A group of duplicates: its photos, in Immich's order, and those Immich suggests keeping.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct DuplicatesGroup {
    pub photos: Vec<DuplicatesPhoto>,
    pub suggested_keep: Vec<String>,
}

/// The places of the groups (given in the server's order) in the order chosen, by its code: `Default`, the server's;
/// `ItemCount`, most photos first; `TotalSize`, largest first. Ties keep the server's order, and a code it does not
/// know is the server's order (`verso_core::duplicates`).
#[uniffi::export]
pub fn duplicates_order(groups: Vec<DuplicatesGroup>, sort_by: String) -> Vec<u32> {
    let measured: Vec<Measure> = groups.iter().map(|group| Measure::of_sizes(group.photos.iter().map(|photo| photo.size))).collect();
    SortBy::from_code(&sort_by).unwrap_or_default().order(&measured).into_iter().map(|place| place as u32).collect()
}

/// The photos a group keeps at first: those Immich suggests that are in it, or else its first.
#[uniffi::export]
pub fn duplicates_kept_at_first(group: DuplicatesGroup) -> Vec<String> {
    let photos: Vec<&str> = group.photos.iter().map(|photo| photo.id.as_str()).collect();
    duplicates::kept_at_first(&photos, &group.suggested_keep)
}

/// A shared link, as the Shared Links page's filter reads it.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct SharedLinkFacts {
    /// Immich's type for it: `ALBUM` or `INDIVIDUAL`.
    pub kind: String,
    /// When it stops working; none when it never does.
    pub expires_at: Option<SystemTime>,
}

/// The places of the links shown (given in the server's order) with a filter, by its code, Immich's tab names: `all`,
/// `album` or `individual` (a code it does not know shows all); without the expired ones when `hide_expired`
/// (`verso_core::shared_links`).
#[uniffi::export]
pub fn shared_links_shown(links: Vec<SharedLinkFacts>, filter: String, hide_expired: bool) -> Vec<u32> {
    let arrangement = Arrangement { filter: Filter::from_code(&filter).unwrap_or_default(), hide_expired };
    let now = Utc::now();
    links
        .into_iter()
        .enumerate()
        .filter(|(_, link)| arrangement.shows(&shared_link(link.kind.clone(), link.expires_at), now))
        .map(|(place, _)| place as u32)
        .collect()
}

/// Whether a link that works until `expires_at` is past it, so it no longer opens.
#[uniffi::export]
pub fn shared_link_expired(expires_at: Option<SystemTime>) -> bool {
    shared_links::is_expired(&shared_link(String::new(), expires_at), Utc::now())
}

/// A link with what the filter reads of it.
fn shared_link(kind: String, expires_at: Option<SystemTime>) -> SharedLink {
    SharedLink { kind: SharedLinkKind::from(kind), expires_at: expires_at.map(DateTime::<Utc>::from), ..SharedLink::default() }
}
/// How far an album or a link reaches (`verso_core::sharing`'s `Audience`), narrowest first, by the names the Mac
/// and the iPhone give it; each shows it in its own icon and words.
/// iPhone give it; each shows it in its own icon and words.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum SharingAudience {
    /// Only its owner.
    Personal,
    /// People on the server it is shared with besides its owner.
    People,
    /// Anyone with a link and its password.
    PasswordLink,
    /// Anyone with a link.
    PublicLink,
}

impl From<Audience> for SharingAudience {
    fn from(audience: Audience) -> SharingAudience {
        match audience {
            Audience::Private => SharingAudience::Personal,
            Audience::People => SharingAudience::People,
            Audience::Password => SharingAudience::PasswordLink,
            Audience::Public => SharingAudience::PublicLink,
        }
    }
}

/// A link, as its reach reads it: whether it has a password, and when it stops working (none when it never does).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct SharingLink {
    pub has_password: bool,
    pub expires_at: Option<SystemTime>,
}

impl From<&SharingLink> for SharedLink {
    fn from(link: &SharingLink) -> SharedLink {
        SharedLink {
            password: link.has_password.then(|| immich_api::Secret::new("")),
            expires_at: link.expires_at.map(DateTime::<Utc>::from),
            ..SharedLink::default()
        }
    }
}

/// An album's reach: shared with `others` people besides its owner, and its `links`, of which those still working
/// count.
#[uniffi::export]
pub fn sharing_album_audience(others: u32, links: Vec<SharingLink>) -> SharingAudience {
    let links: Vec<SharedLink> = links.iter().map(SharedLink::from).collect();
    Audience::of_album(others as usize, &links, Utc::now()).into()
}

/// Whom a link lets in, whether or not it still works: anyone with it, and its password where it has one.
#[uniffi::export]
pub fn sharing_link_audience(link: SharingLink) -> SharingAudience {
    Audience::of_link(&SharedLink::from(&link)).into()
}

/// The People page's view options: whom it shows, by the code the settings keep it by (`All`, `Favorites` or
/// `Hidden`, the same on Linux; a code it does not know shows all), and whether hidden people show beside the others.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct PeopleOptions {
    pub show: String,
    pub include_hidden: bool,
}

/// What the People page's options mean, for asking Immich and for the page.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct PeopleFilter {
    /// Whether the options leave some people out.
    pub is_filtered: bool,
    /// Whether hidden people are asked for: when they show beside the others, or alone.
    pub with_hidden: bool,
    /// Whether the server is asked for favorites alone, which Immich v3.3 and later understand.
    pub favorites_only: bool,
    /// Whether the server is asked for hidden people alone, which Immich v3.3 and later understand.
    pub hidden_only: bool,
}

/// A person, as the People page's filter reads them.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct PeoplePerson {
    /// None from a server that does not tell.
    pub is_favorite: Option<bool>,
    pub is_hidden: bool,
}

fn people_arrangement(options: &PeopleOptions) -> people::Arrangement {
    people::Arrangement { show: people::Show::from_code(&options.show).unwrap_or_default(), include_hidden: options.include_hidden }
}

/// What the People page's options mean with a server of this version, none when it is not known
/// (`verso_core::people`).
#[uniffi::export]
pub fn people_filter(options: PeopleOptions, server: Option<GalleryVersion>) -> PeopleFilter {
    let arrangement = people_arrangement(&options);
    let server = server.map(|version| ServerVersion { major: version.major, minor: version.minor, patch: version.patch });
    let asked = arrangement.server_filter(server.as_ref());
    PeopleFilter {
        is_filtered: arrangement.is_filtered(),
        with_hidden: arrangement.with_hidden(),
        favorites_only: asked.favorites_only,
        hidden_only: asked.hidden_only,
    }
}

/// The places of the people the options show, of a page given in the server's order.
#[uniffi::export]
pub fn people_shown(options: PeopleOptions, people: Vec<PeoplePerson>) -> Vec<u32> {
    let arrangement = people_arrangement(&options);
    people
        .iter()
        .enumerate()
        .filter(|(_, person)| arrangement.includes(person.is_favorite == Some(true), person.is_hidden))
        .map(|(place, _)| place as u32)
        .collect()
}

/// A city of Places, as their groups and order read it.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct PlacesCity {
    pub name: String,
    /// Its country; none, or blank, where Immich knows none.
    pub country: Option<String>,
    /// When it was last visited, the date of its newest photo (the wall clock where it was taken, written as UTC, as
    /// the timeline's dates are); none when not known.
    pub visit: Option<SystemTime>,
}

/// Places' view options, by the codes the settings keep them by: cities alone (`None`) or grouped by `Country`, and
/// sorted by `RecentVisit`, `OldestVisit` or `Name`. A code the core does not know is the first of each.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct PlacesOptions {
    pub group_by: String,
    pub sort_by: String,
}

/// A group's heading: a country, or the places without one.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum PlacesHeader {
    Country { name: String },
    UnknownCountry,
}

/// A group of Places' cities.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct PlacesSection {
    /// Stable across reads: `places`, `country-<name>` or `country-unknown`.
    pub id: String,
    /// None for the cities ungrouped.
    pub header: Option<PlacesHeader>,
    /// Its cities, by their places in the list given, in the order chosen.
    pub cities: Vec<u32>,
}

fn places_of(cities: Vec<PlacesCity>) -> Vec<places::Place> {
    cities
        .into_iter()
        .map(|city| places::Place { city: city.name, country: city.country, visit: city.visit.map(|visit| DateTime::<Utc>::from(visit).naive_utc()) })
        .collect()
}

/// Names in the order `names` gives them: each name by its place in the person's language's order, names alike there
/// sharing one. A name it does not hold goes after those it does, by its lower-case letters.
fn named(names: &HashMap<String, u32>) -> impl Fn(&str, &str) -> Ordering + '_ {
    move |first, second| match (names.get(first), names.get(second)) {
        (Some(first), Some(second)) => first.cmp(second),
        (Some(_), None) => Ordering::Less,
        (None, Some(_)) => Ordering::Greater,
        (None, None) => caseless(first, second),
    }
}

/// Places' cities (given in the server's order) grouped and sorted with the options (`verso_core::places`): all of
/// them in one group without a header, or a group for each country, ordered by its visit or by name, the cities
/// without a country last. `names` holds each city's and country's name by its place in the order of the person's
/// language, names alike there sharing one, an order only the platform knows.
#[uniffi::export]
pub fn places_sections(cities: Vec<PlacesCity>, options: PlacesOptions, names: HashMap<String, u32>) -> Vec<PlacesSection> {
    let arrangement = places::Arrangement {
        group_by: places::GroupBy::from_code(&options.group_by).unwrap_or_default(),
        sort_by: places::SortBy::from_code(&options.sort_by).unwrap_or_default(),
    };
    arrangement
        .groups(&places_of(cities), named(&names))
        .into_iter()
        .map(|group| PlacesSection {
            id: group.id,
            header: group.header.map(|header| match header {
                places::Header::Country(name) => PlacesHeader::Country { name },
                places::Header::UnknownCountry => PlacesHeader::UnknownCountry,
            }),
            cities: group.places.into_iter().map(|place| place as u32).collect(),
        })
        .collect()
}

/// The places of the cities (given in the server's order) sorted by the code given (`RecentVisit`, also for a code it
/// does not know, `OldestVisit` or `Name`): a city whose visit is not known goes last, and cities alike keep the
/// server's order. `names` is as for `places_sections`.
#[uniffi::export]
pub fn places_sorted(cities: Vec<PlacesCity>, sort_by: String, names: HashMap<String, u32>) -> Vec<u32> {
    let arrangement = places::Arrangement { sort_by: places::SortBy::from_code(&sort_by).unwrap_or_default(), ..places::Arrangement::default() };
    arrangement.sorted(&places_of(cities), named(&names)).into_iter().map(|place| place as u32).collect()
}

/// An album, as the Albums page's arrangement reads it.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct AlbumFacts {
    pub title: String,
    /// Its owner's id; none where the server named no owner.
    pub owner_id: Option<String>,
    /// Its owner's name, empty where the server named no owner.
    pub owner_name: String,
    /// Shared with other people, in either direction.
    pub shared: bool,
    pub asset_count: u64,
    pub created_at: Option<SystemTime>,
    pub updated_at: Option<SystemTime>,
    /// When its oldest and its newest photo were taken (the wall clock where each was, written as UTC, as Immich sends
    /// it); none for an album without photos.
    pub start_date: Option<SystemTime>,
    pub end_date: Option<SystemTime>,
    /// Pinned by its owner (Immich v4): first in its group.
    pub pinned: bool,
}

/// The Albums page's view options, by the codes the settings keep them by, the same on Linux: which albums (`All`,
/// `Owned`, `Shared`), grouped by `None`, `Year` or `Owner` in a group order (`asc` or `desc`), sorted by `Title`,
/// `ItemCount`, `DateModified`, `DateCreated`, `MostRecentPhoto` or `OldestPhoto` in an album order. A code the core
/// does not know is Immich's default (`All`, `Year`, `MostRecentPhoto`), an order not `asc` descending.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct AlbumsOptions {
    pub filter: String,
    pub group_by: String,
    pub group_order: String,
    pub sort_by: String,
    pub sort_order: String,
}

/// A group's heading: a year of the albums' photos, or none for the albums without photos; the account's own albums,
/// or another owner's.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum AlbumsHeader {
    Year { year: i32 },
    UnknownYear,
    Mine,
    Owner { name: String },
}

/// A group of the Albums page.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct AlbumsSection {
    /// Stable across reads, for remembering which groups are collapsed: `albums`, `year-<year>`, `year-unknown`,
    /// `owner-mine` or `owner-<id>`.
    pub id: String,
    /// None for the albums ungrouped.
    pub header: Option<AlbumsHeader>,
    /// Its albums, by their places in the list given, in the order chosen.
    pub albums: Vec<u32>,
}

fn albums_arrangement(options: &AlbumsOptions) -> albums::Arrangement {
    albums::Arrangement {
        filter: albums::Filter::from_code(&options.filter).unwrap_or_default(),
        view: albums::View::default(),
        group_by: albums::GroupBy::from_code(&options.group_by).unwrap_or_default(),
        groups_ascending: albums::is_ascending(&options.group_order),
        sort_by: albums::SortBy::from_code(&options.sort_by).unwrap_or_default(),
        ascending: albums::is_ascending(&options.sort_order),
    }
}

fn album_facts(albums: Vec<AlbumFacts>) -> Vec<albums::AlbumFacts> {
    let date = |time: Option<SystemTime>| time.map(DateTime::<Utc>::from);
    albums
        .into_iter()
        .map(|album| albums::AlbumFacts {
            title: album.title,
            owner_id: album.owner_id,
            owner_name: album.owner_name,
            shared: album.shared,
            asset_count: album.asset_count,
            created_at: date(album.created_at),
            updated_at: date(album.updated_at),
            start_date: date(album.start_date),
            end_date: date(album.end_date),
            pinned: album.pinned,
        })
        .collect()
}

/// Indices, as the places of the items Swift gave.
fn positions(indices: Vec<usize>) -> Vec<u32> {
    indices.into_iter().map(|index| index as u32).collect()
}

/// The albums (given in the server's order) the options show for the account `user_id`, filtered, grouped and sorted
/// within each group (`verso_core::albums`): all of them in one group without a header; a group for each year of their
/// photos, the albums without photos last; or a group for each owner, by name, the account's own first in ascending
/// order and last in descending. Year groups are none while sorting by the albums' own dates. `names` holds each
/// title and owner's name by its place in the order of the person's language, names alike there sharing one.
#[uniffi::export]
pub fn albums_sections(albums: Vec<AlbumFacts>, options: AlbumsOptions, user_id: Option<String>, names: HashMap<String, u32>) -> Vec<AlbumsSection> {
    albums_arrangement(&options)
        .groups(&album_facts(albums), user_id.as_deref(), named(&names))
        .into_iter()
        .map(|group| AlbumsSection {
            id: group.id,
            header: group.header.map(|header| match header {
                albums::Header::Year(year) => AlbumsHeader::Year { year },
                albums::Header::UnknownYear => AlbumsHeader::UnknownYear,
                albums::Header::Mine => AlbumsHeader::Mine,
                albums::Header::Owner(name) => AlbumsHeader::Owner { name },
            }),
            albums: positions(group.albums),
        })
        .collect()
}

/// The places of the albums (given in the server's order) sorted by the options' key and album order, whatever their
/// filter and grouping: an album without the date sorted by goes last in either order, and albums alike keep the
/// server's order. `names` is as for `albums_sections`.
#[uniffi::export]
pub fn albums_sorted(albums: Vec<AlbumFacts>, options: AlbumsOptions, names: HashMap<String, u32>) -> Vec<u32> {
    positions(albums_arrangement(&options).sorted(&album_facts(albums), named(&names)))
}

/// The places of a sidebar section's albums: the first `limit` of them (all without one), sorted by the key given, by
/// its code, in its own order, titles A to Z and the rest newest or largest first. `names` is as for
/// `albums_sections`.
#[uniffi::export]
pub fn albums_sidebar(albums: Vec<AlbumFacts>, sort_by: String, limit: Option<u32>, names: HashMap<String, u32>) -> Vec<u32> {
    let sort_by = albums::SortBy::from_code(&sort_by).unwrap_or_default();
    positions(albums::sidebar(&album_facts(albums), sort_by, limit.map(|limit| limit as usize), named(&names)))
}

/// The grouping the options show, by its code: the one chosen, or `None` where sorting by the albums' own dates turns
/// year groups off.
#[uniffi::export]
pub fn albums_grouping(options: AlbumsOptions) -> String {
    albums_arrangement(&options).effective_group_by().code().to_owned()
}

/// Whether the options' sort key allows a grouping, by its code: year groups need the photos' dates, so sorting by the
/// albums' own turns them off, as Immich does.
#[uniffi::export]
pub fn albums_allows_grouping(options: AlbumsOptions, group_by: String) -> bool {
    albums::GroupBy::from_code(&group_by).is_none_or(|group_by| albums_arrangement(&options).allows(group_by))
}

/// The group order a grouping takes when chosen, by its code: `desc` for years, the newest first, `asc` for owners and
/// for none.
#[uniffi::export]
pub fn albums_group_order_by_default(group_by: String) -> String {
    albums::order_code(albums::GroupBy::from_code(&group_by).unwrap_or_default().default_ascending()).to_owned()
}

/// The album order a sort key takes when chosen, by its code: `asc` for titles, `desc` for counts and dates, the
/// largest and newest first.
#[uniffi::export]
pub fn albums_sort_order_by_default(sort_by: String) -> String {
    albums::order_code(albums::SortBy::from_code(&sort_by).unwrap_or_default().default_ascending()).to_owned()
}

/// The groups collapsed in a grouping, by its code, from what the settings keep for every grouping
/// (`{"Year":["year-2024"]}`, as Immich's web app keeps them); none for `None`, or from what is not that.
#[uniffi::export]
pub fn albums_collapsed(stored: String, group_by: String) -> Vec<String> {
    match albums::GroupBy::from_code(&group_by) {
        Some(group_by) => albums::Collapsed::from_json(&stored).ids(group_by).to_vec(),
        None => Vec::new(),
    }
}

/// What the settings keep once a group of a grouping is collapsed, or expanded where it was collapsed. Without a
/// grouping (`None`, or a code the core does not know) nothing changes.
#[uniffi::export]
pub fn albums_collapse_toggled(stored: String, group_id: String, group_by: String) -> String {
    let mut collapsed = albums::Collapsed::from_json(&stored);
    if let Some(group_by) = albums::GroupBy::from_code(&group_by) {
        collapsed.toggle(&group_id, group_by);
    }
    collapsed.json()
}

/// What the settings keep once a grouping's collapsed groups are these, all at once: none to expand them all.
#[uniffi::export]
pub fn albums_collapsed_set(stored: String, group_ids: Vec<String>, group_by: String) -> String {
    let mut collapsed = albums::Collapsed::from_json(&stored);
    if let Some(group_by) = albums::GroupBy::from_code(&group_by) {
        collapsed.set(group_ids, group_by);
    }
    collapsed.json()
}

/// A photo page's view options, by the codes the settings keep them by: show `all` or `favorites`, media type `all`,
/// `photos` or `videos`, sort by `taken` or `added`, order `desc` or `asc`, location `all` or `missing`, owner `anyone`
/// or `mine`. Linux's codes, the ones written; the spelling the Mac and the iPhone kept before (`Favorites`, `IMAGE`,
/// `createdAt`, `Missing`, `Mine`) is read too, and a code no platform writes is the option's default.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct GridOptions {
    pub show: String,
    pub media_type: String,
    pub sort_by: String,
    pub order: String,
    pub location: String,
    pub owner: String,
}

/// Which of the view options a page offers, and where Assign Location's filter starts.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct GridOffers {
    pub favorites: bool,
    pub media_type: bool,
    pub location: bool,
    pub sort_by: bool,
    pub order: bool,
    pub owner: bool,
    /// The location filter's code at first: `missing` on Assign Location, `all` elsewhere.
    pub default_location: String,
}

/// What a page's view options mean for its grid and for what Immich is asked.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct GridFacts {
    /// Something is left out: the View Options button shows it.
    pub is_filtered: bool,
    /// Assign Location: the grid leaves out the photos with a place itself, as the timeline cannot.
    pub hides_located: bool,
    pub favorites_only: bool,
    /// Immich's asset type the search API is asked for (`IMAGE` or `VIDEO`); none for both.
    pub asset_type: Option<String>,
    /// Photos or videos alone on a timeline page, read through the search API.
    pub searches_timeline: bool,
    /// By date added, which the timeline alone can, so not while searching.
    pub sorts_by_date_added: bool,
    /// The account's own photos alone: the timeline without partners'.
    pub own_photos_only: bool,
    pub oldest_first: bool,
}

fn grid_arrangement(options: &GridOptions) -> grid_options::Arrangement {
    grid_options::Arrangement {
        show: grid_options::Show::from_code(&options.show).unwrap_or_default(),
        media_type: grid_options::MediaType::from_code(&options.media_type).unwrap_or_default(),
        sort_by: grid_options::SortBy::from_code(&options.sort_by).unwrap_or_default(),
        order: grid_options::Order::from_code(&options.order).unwrap_or_default(),
        location: grid_options::Location::from_code(&options.location).unwrap_or_default(),
        owner: grid_options::Owner::from_code(&options.owner).unwrap_or_default(),
    }
}

/// A page's options as kept (`kept`, each by its name: `show`, `mediaType`, `sortBy`, `order`, `location`, `owner`),
/// read in either spelling and limited to those the page offers (by its name in the settings' keys: `library`,
/// `favorites`, `archive`, `partner`, `person`, `tag`, `locked`, `videos`, `largeFiles`, `geolocation`), each by the
/// code written. An option a page does not offer, or kept by a code no platform writes, is the page's default; a page
/// the core does not know offers none.
#[uniffi::export]
pub fn grid_options(page: String, kept: HashMap<String, String>) -> GridOptions {
    let arrangement = match grid_options::GridPage::from_name(&page) {
        Some(page) => grid_options::Arrangement::read(page, |option| kept.get(option).cloned()),
        None => grid_options::Arrangement::default(),
    };
    GridOptions {
        show: arrangement.show.code().to_owned(),
        media_type: arrangement.media_type.code().to_owned(),
        sort_by: arrangement.sort_by.code().to_owned(),
        order: arrangement.order.code().to_owned(),
        location: arrangement.location.code().to_owned(),
        owner: arrangement.owner.code().to_owned(),
    }
}

/// The code written for an option's value kept by a code in either spelling (`show`'s `Favorites` is `favorites`); none
/// for an option or a code the core does not know.
#[uniffi::export]
pub fn grid_option_code(option: String, code: String) -> Option<String> {
    let written = match option.as_str() {
        "show" => grid_options::Show::from_code(&code).map(grid_options::Show::code),
        "mediaType" => grid_options::MediaType::from_code(&code).map(grid_options::MediaType::code),
        "sortBy" => grid_options::SortBy::from_code(&code).map(grid_options::SortBy::code),
        "order" => grid_options::Order::from_code(&code).map(grid_options::Order::code),
        "location" => grid_options::Location::from_code(&code).map(grid_options::Location::code),
        "owner" => grid_options::Owner::from_code(&code).map(grid_options::Owner::code),
        _ => None,
    };
    written.map(str::to_owned)
}

/// Which options a page offers, by its name; a page the core does not know offers none.
#[uniffi::export]
pub fn grid_offers(page: String) -> GridOffers {
    match grid_options::GridPage::from_name(&page) {
        Some(page) => GridOffers {
            favorites: page.offers_favorites(),
            media_type: page.offers_media_type(),
            location: page.offers_location(),
            sort_by: page.offers_sort_by(),
            order: page.offers_order(),
            owner: page.offers_owner(),
            default_location: page.default_location().code().to_owned(),
        },
        None => GridOffers {
            favorites: false,
            media_type: false,
            location: false,
            sort_by: false,
            order: false,
            owner: false,
            default_location: grid_options::Location::All.code().to_owned(),
        },
    }
}

/// What view options mean (`verso_core::grid_options`).
#[uniffi::export]
pub fn grid_facts(options: GridOptions) -> GridFacts {
    let arrangement = grid_arrangement(&options);
    GridFacts {
        is_filtered: arrangement.is_filtered(),
        hides_located: arrangement.hides_located(),
        favorites_only: arrangement.favorites_only(),
        asset_type: arrangement.media_type.kind().map(|kind| kind.as_str().to_owned()),
        searches_timeline: arrangement.searches_timeline(),
        sorts_by_date_added: arrangement.sorts_by_date_added(),
        own_photos_only: arrangement.own_photos_only(),
        oldest_first: arrangement.oldest_first(),
    }
}

/// The month a photo falls in with these options, as a bucket's first seven characters (`2026-11`): by date added the
/// month `created_at` falls in, in UTC, none without it; otherwise the month on the photo's own clock, from
/// `local_date_time` (the wall clock where it was taken, written as UTC, as Immich sends it).
#[uniffi::export]
pub fn grid_month(options: GridOptions, local_date_time: String, created_at: Option<SystemTime>) -> Option<String> {
    grid_arrangement(&options).month(&local_date_time, created_at.map(DateTime::<Utc>::from))
}

/// What a timeline page reads (`verso_core::grid_options`' `Query`): its timeline, narrowed and ordered, through the
/// typed timeline calls, or photos or videos alone through the search API.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum GridQuery {
    Timeline { source: TimelineSource, settings: TimelineSettings },
    Search { search: GridSearch },
}

/// Photos or videos alone on a timeline page, as Immich's metadata search asks for them, newest or oldest first by date
/// taken.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct GridSearch {
    /// Immich's asset type: `IMAGE` or `VIDEO`.
    pub kind: String,
    /// `timeline`, `archive` or `locked`; none for every visibility.
    pub visibility: Option<String>,
    pub favorites_only: bool,
    pub person_id: Option<String>,
    pub tag_id: Option<String>,
    pub album_id: Option<String>,
    pub oldest_first: bool,
}

impl From<AssetQuery> for GridSearch {
    fn from(query: AssetQuery) -> GridSearch {
        let first = |ids: Option<Vec<String>>| ids.and_then(|ids| ids.into_iter().next());
        GridSearch {
            kind: query.kind.map(|kind| kind.as_str().to_owned()).unwrap_or_default(),
            visibility: query.visibility.map(|visibility| visibility.as_str().to_owned()),
            favorites_only: query.favorites_only,
            person_id: first(query.person_ids),
            tag_id: first(query.tag_ids),
            album_id: first(query.album_ids),
            oldest_first: query.oldest_first,
        }
    }
}

/// The query a timeline page reads: `source` with the `settings` the page reads it with without view options (every
/// timeline stacked on the Mac and the iPhone, an album in its order, the coordinates for Assign Location), narrowed and
/// ordered by its view `options` where it has them; by date added as every server Verso signs in to has it.
#[uniffi::export]
pub fn grid_query(source: TimelineSource, settings: TimelineSettings, options: Option<GridOptions>) -> GridQuery {
    let Some(options) = options else { return GridQuery::Timeline { source, settings } };
    match grid_arrangement(&options).query(&TimelineScope::from(source), settings.into(), true) {
        Query::Timeline(scope, timeline) => {
            GridQuery::Timeline { source: TimelineSource::from(scope), settings: TimelineSettings::with(timeline, settings.coordinates) }
        }
        Query::Search(query) => GridQuery::Search { search: GridSearch::from(*query) },
    }
}

/// A server folder, as the Folders pages show it (`verso_core::folders`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct GalleryFolder {
    /// Its path on the server, which names it to Immich.
    pub path: String,
    pub name: String,
    /// It holds photos itself, not only folders.
    pub has_photos: bool,
    /// The folders directly in it, by path, in the order of their names.
    pub subfolders: Vec<String>,
    /// The folders whose photos its card shows, by path, in that order.
    pub cover_from: Vec<String>,
}

/// The server's folders, each before the folders in it, and where the Folders page starts.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct GalleryFolders {
    /// The folder the Folders page starts in, `""` for the top.
    pub start: String,
    /// The folders the Folders page shows first, by path: those in `start`.
    pub first: Vec<String>,
    pub folders: Vec<GalleryFolder>,
}

/// The tree of the folders that hold photos, as the server lists them, with the parents it leaves out
/// (`verso_core::folders`). `names` holds each folder's name by its place in the order of the person's language, names
/// alike there sharing one.
#[uniffi::export]
pub fn gallery_folders(paths: Vec<String>, names: HashMap<String, u32>) -> GalleryFolders {
    let tree = folders::FolderTree::new(&paths, named(&names));
    let listed = tree
        .all()
        .into_iter()
        .map(|folder| GalleryFolder {
            path: folder.path.clone(),
            name: folder.name.clone(),
            has_photos: folder.has_photos,
            subfolders: folder.subfolders.clone(),
            cover_from: folder.cover_from.clone(),
        })
        .collect();
    let first = tree.folders_in(tree.start()).into_iter().map(|folder| folder.path.clone()).collect();
    GalleryFolders { start: tree.start().to_owned(), first, folders: listed }
}

/// The folders whose names hold every word of `words`, by path, in the tree's order, at most `limit`: Search's folders
/// (`verso_core::folders::FolderTree::matching`). `paths` and `names` as `gallery_folders` takes them.
#[uniffi::export]
pub fn gallery_folders_matching(paths: Vec<String>, names: HashMap<String, u32>, words: String, limit: u32) -> Vec<String> {
    let tree = folders::FolderTree::new(&paths, named(&names));
    tree.matching(&words, limit as usize).into_iter().map(|folder| folder.path.clone()).collect()
}

/// A photo directly in a folder, as its card weighs it.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct GalleryFolderPhoto {
    pub id: String,
    /// When it was taken: the wall clock where it was taken, written as UTC, as the timeline's dates are.
    pub taken: Option<SystemTime>,
    /// In the trash or the Locked Folder, which a folder's page leaves out.
    pub hidden: bool,
}

/// What a folder's card needs of the photos directly in it: how many its page shows, and its newest three, its cover
/// first.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct GalleryFolderContents {
    pub count: u64,
    pub newest: Vec<String>,
}

impl From<&GalleryFolderContents> for folders::FolderSummary {
    fn from(contents: &GalleryFolderContents) -> folders::FolderSummary {
        folders::FolderSummary { count: contents.count as usize, newest: contents.newest.clone() }
    }
}

/// A folder's photos, summed up for its card, `cover` first while it is one of them: the photo the person chose for the
/// folder (`verso_core::folders::summary`).
#[uniffi::export]
pub fn gallery_folder_contents(photos: Vec<GalleryFolderPhoto>, cover: Option<String>) -> GalleryFolderContents {
    let summary = folders::summary(
        photos.into_iter().map(|photo| folders::FolderPhoto {
            id: photo.id,
            taken: photo.taken.map(|taken| DateTime::<Utc>::from(taken).naive_utc()),
            hidden: photo.hidden,
        }),
        cover.as_deref(),
    );
    GalleryFolderContents { count: summary.count as u64, newest: summary.newest }
}

/// The photos a folder's card shows, its cover first, from what its `cover_from` folders hold, in that order; none for
/// a folder not read yet (`verso_core::folders::card_photos`).
#[uniffi::export]
pub fn gallery_folder_card_photos(contents: Vec<Option<GalleryFolderContents>>) -> Vec<String> {
    let summaries: Vec<Option<folders::FolderSummary>> = contents.iter().map(|read| read.as_ref().map(folders::FolderSummary::from)).collect();
    folders::card_photos(&summaries.iter().map(Option::as_ref).collect::<Vec<_>>())
}

#[cfg(test)]
mod tests {
    use std::time::Duration;

    use super::*;
    use crate::gallery::timeline_parameters;

    fn month(bucket: &str, count: u32) -> OverviewMonth {
        OverviewMonth { bucket: bucket.to_owned(), count }
    }

    /// The day and hour of March 2024, as the timeline writes them: the wall clock as UTC.
    fn march(day: u64, hour: u64) -> Option<SystemTime> {
        let first = 1_709_251_200; // 2024-03-01T00:00:00Z
        Some(SystemTime::UNIX_EPOCH + Duration::from_secs(first + (day - 1) * 86_400 + hour * 3_600))
    }

    fn photo(id: &str, taken: Option<SystemTime>, is_video: bool) -> OverviewPhoto {
        OverviewPhoto { id: id.to_owned(), taken, is_video }
    }

    fn pick(id: &str, day: Option<u32>) -> OverviewPick {
        OverviewPick { id: id.to_owned(), day }
    }

    #[test]
    fn years_name_their_months_by_the_buckets_given_and_leave_other_sections_out() {
        let years = overview_years(vec![
            month("2024-03-01", 5),
            month("2024-01-01T00:00:00.000Z", 9),
            month("2023-12-01", 2),
            month("2023-11-01", 2),
            month("results", 3),
        ]);
        assert_eq!(years.iter().map(|year| year.id.as_str()).collect::<Vec<_>>(), ["2024", "2023"]);
        assert_eq!(years[0].months, ["2024-03-01", "2024-01-01T00:00:00.000Z"]);
        assert_eq!(years[0].key_month, "2024-01-01T00:00:00.000Z");
        assert_eq!(years[1].key_month, "2023-12-01", "on a tie, the first");
        assert!(overview_years(Vec::new()).is_empty());
    }

    #[test]
    fn picks_read_the_day_of_the_wall_clock_written_as_utc() {
        let photos = vec![
            photo("a", march(20, 20), false),
            photo("b", march(20, 10), false),
            photo("c", march(20, 8), false),
            photo("v", march(9, 12), true),
            photo("d", march(9, 12), false),
            photo("w", march(3, 12), true),
        ];
        assert_eq!(overview_picks(photos, 4), [pick("b", Some(20)), pick("d", Some(9)), pick("w", Some(3))]);
        let late = vec![photo("night", march(31, 23), false)];
        assert_eq!(overview_picks(late, 4), [pick("night", Some(31))], "never the next day in another time zone");
    }

    #[test]
    fn more_days_than_tiles_spread_over_the_month_and_the_undated_still_show() {
        let many: Vec<OverviewPhoto> = (1..=10).rev().map(|day| photo(&format!("p{day}"), march(day, 12), false)).collect();
        let days = |limit: u32| overview_picks(many.clone(), limit).into_iter().map(|pick| pick.day).collect::<Vec<_>>();
        assert_eq!(days(4), [Some(10), Some(7), Some(4), Some(1)]);
        assert_eq!(days(1), [Some(10)]);
        assert!(days(0).is_empty());
        assert!(overview_picks(Vec::new(), 4).is_empty());
        assert_eq!(overview_picks(vec![photo("x", None, false)], 4), [pick("x", None)]);
    }

    fn place(id: &str, latitude: f64, longitude: f64) -> MapPhoto {
        MapPhoto { id: id.to_owned(), latitude, longitude }
    }

    #[test]
    fn the_maps_clusters_carry_their_photos_and_the_box_to_ask_immich_for() {
        let photos = vec![place("b", 45.01, 9.01), place("a", 45.02, 9.02), place("c", 46.0, 10.0), place("nowhere", f64::NAN, 0.0)];
        let clusters = map_clusters(photos.clone(), 45.0, 9.0, 10.0, 10.0);
        let pair = clusters.iter().find(|cluster| cluster.id == "a").unwrap();
        assert_eq!(pair.assets, ["a", "b"]);
        assert!((pair.latitude - 45.015).abs() < 1e-9 && (pair.longitude - 9.015).abs() < 1e-9);
        let bbox: Vec<f64> = pair.bbox.split(',').map(|number| number.parse().unwrap()).collect();
        assert!(bbox[0] < 9.01 && bbox[1] < 45.01 && bbox[2] > 9.02 && bbox[3] > 45.02, "{}", pair.bbox);
        assert!(bbox[2] - bbox[0] < 0.0101, "a hair wider, no more: {}", pair.bbox);
        assert_eq!(clusters.iter().map(|cluster| cluster.assets.len()).sum::<usize>(), 3);
        let mut reversed = photos;
        reversed.reverse();
        assert_eq!(map_clusters(reversed, 45.0, 9.0, 10.0, 10.0), clusters, "the server's order changes nothing");
        assert!(map_clusters(vec![place("a", 45.0, 9.0)], f64::NAN, 9.0, 10.0, 10.0).is_empty());
    }

    fn duplicates(id: &str, sizes: &[Option<u64>]) -> DuplicatesGroup {
        let photos = sizes.iter().enumerate().map(|(index, size)| DuplicatesPhoto { id: format!("{id}{index}"), size: *size }).collect();
        DuplicatesGroup { photos, suggested_keep: Vec::new() }
    }

    #[test]
    fn duplicates_come_back_in_the_order_chosen_by_its_code() {
        let groups = vec![
            duplicates("a", &[Some(10), Some(10)]),
            duplicates("b", &[Some(5), Some(5), Some(5)]),
            duplicates("c", &[Some(900), Some(100)]),
            duplicates("d", &[Some(1), Some(1), None]),
        ];
        let order = |code: &str| duplicates_order(groups.clone(), code.to_owned());
        assert_eq!(order("Default"), [0, 1, 2, 3]);
        assert_eq!(order("ItemCount"), [1, 3, 0, 2], "ties keep the server's order");
        assert_eq!(order("TotalSize"), [2, 0, 1, 3]);
        assert_eq!(order("Largest"), [0, 1, 2, 3], "a code it does not know is the server's order");
        assert!(duplicates_order(Vec::new(), "TotalSize".to_owned()).is_empty());
    }

    #[test]
    fn a_group_keeps_immichs_suggestion_of_its_photos_or_its_first() {
        let mut group = duplicates("a", &[Some(1), Some(2), Some(3)]);
        assert_eq!(duplicates_kept_at_first(group.clone()), ["a0"]);
        group.suggested_keep = vec!["a2".to_owned(), "gone".to_owned()];
        assert_eq!(duplicates_kept_at_first(group.clone()), ["a2"]);
        group.suggested_keep = vec!["gone".to_owned()];
        assert_eq!(duplicates_kept_at_first(group), ["a0"]);
        assert!(duplicates_kept_at_first(DuplicatesGroup { photos: Vec::new(), suggested_keep: vec!["gone".to_owned()] }).is_empty());
    }

    #[test]
    fn shared_links_show_by_immichs_tabs_and_without_the_expired() {
        let past = Some(SystemTime::UNIX_EPOCH + Duration::from_secs(1_767_225_600)); // 2026-01-01
        let future = Some(SystemTime::now() + Duration::from_secs(365 * 86_400));
        let link = |kind: &str, expires_at: Option<SystemTime>| SharedLinkFacts { kind: kind.to_owned(), expires_at };
        let links = vec![link("ALBUM", None), link("INDIVIDUAL", past), link("ALBUM", future)];
        let shown = |filter: &str, hide_expired: bool| shared_links_shown(links.clone(), filter.to_owned(), hide_expired);
        assert_eq!(shown("all", false), [0, 1, 2]);
        assert_eq!(shown("album", false), [0, 2]);
        assert_eq!(shown("individual", false), [1]);
        assert_eq!(shown("all", true), [0, 2]);
        assert!(shown("individual", true).is_empty());
        assert_eq!(shown("everything", false), [0, 1, 2], "a code it does not know shows all");
        assert!(shared_link_expired(past) && !shared_link_expired(future) && !shared_link_expired(None));
    }

    #[test]
    fn an_album_reaches_as_far_as_its_widest_way_still_working_and_a_link_anyone_with_it() {
        let past = Some(SystemTime::UNIX_EPOCH + Duration::from_secs(1_767_225_600)); // 2026-01-01
        let future = Some(SystemTime::now() + Duration::from_secs(86_400));
        let link = |has_password: bool, expires_at: Option<SystemTime>| SharingLink { has_password, expires_at };
        assert_eq!(sharing_album_audience(0, vec![]), SharingAudience::Personal, "nobody and no link is private");
        assert_eq!(sharing_album_audience(2, vec![]), SharingAudience::People, "people without a link");
        assert_eq!(sharing_album_audience(2, vec![link(true, None)]), SharingAudience::PasswordLink, "a password link reaches further than people");
        assert_eq!(sharing_album_audience(0, vec![link(true, None), link(false, future)]), SharingAudience::PublicLink, "one working public link makes it public");
        assert_eq!(sharing_album_audience(1, vec![link(false, past)]), SharingAudience::People, "an expired link reaches nobody");
        assert_eq!(sharing_album_audience(0, vec![link(false, past)]), SharingAudience::Personal, "only expired links is private");
        assert_eq!((sharing_link_audience(link(true, None)), sharing_link_audience(link(false, None))), (SharingAudience::PasswordLink, SharingAudience::PublicLink));
        assert_eq!(sharing_link_audience(link(false, past)), SharingAudience::PublicLink, "a link's own reach, expired or not");
    }

    fn options(show: &str, include_hidden: bool) -> PeopleOptions {
        PeopleOptions { show: show.to_owned(), include_hidden }
    }

    #[test]
    fn people_show_by_their_options_and_a_favorite_untold_is_not_one() {
        let person = |is_favorite: Option<bool>, is_hidden: bool| PeoplePerson { is_favorite, is_hidden };
        let people = vec![person(Some(true), false), person(None, false), person(Some(false), true), person(Some(true), true)];
        let shown = |show: &str, include_hidden: bool| people_shown(options(show, include_hidden), people.clone());
        assert_eq!(shown("All", false), [0, 1]);
        assert_eq!(shown("All", true), [0, 1, 2, 3]);
        assert_eq!(shown("Favorites", false), [0]);
        assert_eq!(shown("Favorites", true), [0, 3]);
        assert_eq!(shown("Hidden", false), [2, 3]);
        assert_eq!(shown("Everyone", false), [0, 1], "a code it does not know shows all");
    }

    #[test]
    fn people_ask_the_server_to_filter_only_where_immich_understands_it() {
        let version = |major: u32, minor: u32| Some(GalleryVersion { major, minor, patch: 0 });
        let filter = |show: &str, server: Option<GalleryVersion>| people_filter(options(show, false), server);
        assert_eq!(filter("All", version(3, 3)), PeopleFilter { is_filtered: false, with_hidden: false, favorites_only: false, hidden_only: false });
        assert_eq!(filter("Favorites", version(3, 3)), PeopleFilter { is_filtered: true, with_hidden: false, favorites_only: true, hidden_only: false });
        assert_eq!(filter("Hidden", version(4, 0)), PeopleFilter { is_filtered: true, with_hidden: true, favorites_only: false, hidden_only: true });
        assert_eq!(filter("Favorites", version(3, 2)), PeopleFilter { is_filtered: true, with_hidden: false, favorites_only: false, hidden_only: false });
        assert!(!filter("Hidden", None).hidden_only);
        assert!(people_filter(options("All", true), None).with_hidden);
    }

    /// Places' cities as the server sends them, by name, with the days after a first each was last visited.
    fn cities() -> Vec<PlacesCity> {
        let first = 1_700_000_000; // 2023-11-14T22:13:20Z
        let city = |name: &str, country: Option<&str>, days: Option<u64>| PlacesCity {
            name: name.to_owned(),
            country: country.map(str::to_owned),
            visit: days.map(|days| SystemTime::UNIX_EPOCH + Duration::from_secs(first + days * 86_400)),
        };
        vec![
            city("Aarhus", Some("Denmark"), Some(1)),
            city("Atlantis", None, None),
            city("Bologna", Some("Italy"), Some(9)),
            city("Copenhagen", Some("Denmark"), Some(5)),
            city("Ys", Some(""), Some(3)),
            city("Århus", Some("australia"), Some(7)),
        ]
    }

    /// The names' order as a language gives it, names alike sharing a place.
    fn ranked(names: &[&[&str]]) -> HashMap<String, u32> {
        names.iter().enumerate().flat_map(|(place, alike)| alike.iter().map(move |name| ((*name).to_owned(), place as u32))).collect()
    }

    fn places_options(group_by: &str, sort_by: &str) -> PlacesOptions {
        PlacesOptions { group_by: group_by.to_owned(), sort_by: sort_by.to_owned() }
    }

    #[test]
    fn places_group_by_country_and_follow_their_most_recent_city() {
        let names = ranked(&[&["Aarhus"], &["Atlantis"], &["australia"], &["Bologna"], &["Copenhagen"], &["Denmark"], &["Italy"], &["Ys"], &["Århus"]]);
        let sections = |group_by: &str, sort_by: &str| places_sections(cities(), places_options(group_by, sort_by), names.clone());
        let country = |name: &str| Some(PlacesHeader::Country { name: name.to_owned() });
        let recent = sections("Country", "RecentVisit");
        let headers: Vec<_> = recent.iter().map(|section| section.header.clone()).collect();
        assert_eq!(headers, [country("Italy"), country("australia"), country("Denmark"), Some(PlacesHeader::UnknownCountry)]);
        assert_eq!(recent[2].cities, [3, 0]);
        assert_eq!(recent[3].cities, [4, 1], "an empty country is none, and a visit not known goes last");
        let ids: Vec<String> = sections("Country", "Name").into_iter().map(|section| section.id).collect();
        assert_eq!(ids, ["country-australia", "country-Denmark", "country-Italy", "country-unknown"]);
        let all = sections("None", "RecentVisit");
        assert_eq!(all, [PlacesSection { id: "places".to_owned(), header: None, cities: vec![2, 5, 3, 4, 0, 1] }]);
        assert_eq!(sections("Continent", "Distance"), all, "codes it does not know are the first of each");
        assert!(places_sections(Vec::new(), places_options("Country", "Name"), names.clone()).is_empty());
    }

    #[test]
    fn places_sort_by_visit_or_by_name_in_the_order_the_language_gives() {
        let danish = ranked(&[&["Aarhus"], &["Atlantis"], &["Bologna"], &["Copenhagen"], &["Ys"], &["Århus"]]);
        let english = ranked(&[&["Aarhus"], &["Århus"], &["Atlantis"], &["Bologna"], &["Copenhagen"], &["Ys"]]);
        assert_eq!(places_sorted(cities(), "OldestVisit".to_owned(), danish.clone()), [0, 4, 3, 5, 2, 1]);
        assert_eq!(places_sorted(cities(), "Name".to_owned(), danish.clone()), [0, 1, 2, 3, 4, 5], "Å after Z in Danish");
        assert_eq!(places_sorted(cities(), "Name".to_owned(), english), [0, 5, 1, 2, 3, 4], "Å beside A in English");
        let mut reversed = cities();
        reversed.reverse();
        assert_eq!(places_sorted(reversed, "Name".to_owned(), danish), [5, 4, 3, 2, 1, 0]);
        let twins = vec![cities()[0].clone(), PlacesCity { name: "AARHUS".to_owned(), ..cities()[0].clone() }];
        assert_eq!(places_sorted(twins.clone(), "Name".to_owned(), ranked(&[&["Aarhus", "AARHUS"]])), [0, 1], "names alike keep the server's order");
        assert_eq!(places_sorted(twins, "Name".to_owned(), HashMap::new()), [0, 1], "names it is not given go by their lower-case letters");
    }

    /// A day of a year, at UTC midnight, as Immich sends an album's dates.
    fn on(year: i32, month: u32, day: u32) -> Option<SystemTime> {
        use chrono::TimeZone;
        Some(Utc.with_ymd_and_hms(year, month, day, 0, 0, 0).unwrap().into())
    }

    /// The Mac's check's albums, as the server sends them: a, b and c with photos, d without; b shared by me with Zoe,
    /// c shared by Zoe with me, d by Adam.
    fn album_list() -> Vec<AlbumFacts> {
        let album = |title: &str, owner: &str, shared: bool, count: u64, dates: [Option<SystemTime>; 4]| AlbumFacts {
            title: title.to_owned(),
            owner_id: Some(owner.to_lowercase()),
            owner_name: owner.to_owned(),
            shared,
            asset_count: count,
            created_at: dates[0],
            updated_at: dates[1],
            start_date: dates[2],
            end_date: dates[3],
            pinned: false,
        };
        vec![
            album("beach", "Me", false, 5, [on(2020, 1, 1), on(2026, 1, 3), on(2023, 6, 1), on(2025, 1, 1)]),
            album("Alps", "Me", true, 9, [on(2021, 1, 1), on(2026, 1, 1), on(2024, 12, 1), on(2024, 12, 31)]),
            album("Cats", "Zoe", true, 2, [on(2022, 1, 1), on(2026, 1, 2), on(2022, 3, 1), on(2025, 7, 1)]),
            album("Empty", "Adam", true, 0, [on(2023, 1, 1), on(2026, 1, 4), None, None]),
        ]
    }

    /// The titles' and owners' order as Finder gives it in English.
    fn album_names() -> HashMap<String, u32> {
        ranked(&[&["Adam"], &["Alps"], &["beach"], &["Cats"], &["Empty"], &["Me"], &["Zoe"]])
    }

    fn albums_options(filter: &str, group_by: &str, group_order: &str, sort_by: &str, sort_order: &str) -> AlbumsOptions {
        AlbumsOptions { filter: filter.to_owned(), group_by: group_by.to_owned(), group_order: group_order.to_owned(), sort_by: sort_by.to_owned(), sort_order: sort_order.to_owned() }
    }

    #[test]
    fn albums_group_by_year_or_owner_and_come_back_as_their_places() {
        let sections = |options: AlbumsOptions| albums_sections(album_list(), options, Some("me".to_owned()), album_names());
        let years = sections(albums_options("All", "Year", "desc", "MostRecentPhoto", "desc"));
        let headers: Vec<_> = years.iter().map(|section| section.header.clone()).collect();
        assert_eq!(headers, [Some(AlbumsHeader::Year { year: 2025 }), Some(AlbumsHeader::Year { year: 2024 }), Some(AlbumsHeader::UnknownYear)]);
        assert_eq!(years.iter().map(|section| section.albums.clone()).collect::<Vec<_>>(), [vec![2, 0], vec![1], vec![3]]);
        let owners = sections(albums_options("All", "Owner", "asc", "Title", "asc"));
        let headers: Vec<_> = owners.iter().map(|section| section.header.clone()).collect();
        let owner = |name: &str| Some(AlbumsHeader::Owner { name: name.to_owned() });
        assert_eq!(headers, [Some(AlbumsHeader::Mine), owner("Adam"), owner("Zoe")]);
        assert_eq!(owners[0], AlbumsSection { id: "owner-mine".to_owned(), header: Some(AlbumsHeader::Mine), albums: vec![1, 0] });
        let shared = sections(albums_options("Shared", "None", "desc", "Title", "asc"));
        assert_eq!(shared, [AlbumsSection { id: "albums".to_owned(), header: None, albums: vec![1, 2, 3] }]);
        assert_eq!(sections(albums_options("Mine", "Decade", "up", "Colour", "down")), years, "codes it does not know are Immich's defaults");
        assert!(albums_sections(Vec::new(), albums_options("All", "Year", "desc", "Title", "asc"), None, album_names()).is_empty());
    }

    #[test]
    fn albums_sort_by_a_key_and_a_sidebar_section_takes_its_first_in_the_keys_own_order() {
        let sorted = |sort_by: &str, sort_order: &str| albums_sorted(album_list(), albums_options("All", "None", "asc", sort_by, sort_order), album_names());
        assert_eq!(sorted("Title", "asc"), [1, 0, 2, 3]);
        assert_eq!(sorted("ItemCount", "desc"), [1, 0, 2, 3]);
        assert_eq!(sorted("DateCreated", "desc"), [3, 2, 1, 0]);
        assert_eq!(sorted("OldestPhoto", "asc"), [2, 0, 1, 3], "an album without photos last in either order");
        assert_eq!(sorted("OldestPhoto", "desc"), [1, 0, 2, 3]);
        let sidebar = |sort_by: &str, limit: Option<u32>| albums_sidebar(album_list(), sort_by.to_owned(), limit, album_names());
        assert_eq!(sidebar("DateModified", Some(2)), [3, 0]);
        assert_eq!(sidebar("MostRecentPhoto", Some(3)), [2, 0, 1]);
        assert_eq!(sidebar("Title", None), [1, 0, 2, 3]);
        assert_eq!(sidebar("Title", Some(10)).len(), 4);
        let danish = ranked(&[&["Alps"], &["beach"], &["Zoe"], &["Ålborg"]]);
        let english = ranked(&[&["Ålborg"], &["Alps"], &["beach"], &["Zoe"]]);
        let titled = |titles: &[&str], names: HashMap<String, u32>| {
            let albums = titles.iter().map(|title| AlbumFacts { title: (*title).to_owned(), ..album_list()[0].clone() }).collect();
            albums_sidebar(albums, "Title".to_owned(), None, names)
        };
        assert_eq!(titled(&["Ålborg", "Zoe", "Alps"], danish), [2, 1, 0], "Å after Z in Danish");
        assert_eq!(titled(&["Ålborg", "Zoe", "Alps"], english), [0, 2, 1], "Å beside A in English");
    }

    #[test]
    fn albums_turn_year_groups_off_by_the_albums_own_dates_and_each_choice_takes_its_order() {
        let options = |sort_by: &str| albums_options("All", "Year", "desc", sort_by, "desc");
        for sort_by in ["DateCreated", "DateModified"] {
            assert_eq!(albums_grouping(options(sort_by)), "None");
            assert!(!albums_allows_grouping(options(sort_by), "Year".to_owned()));
            assert!(albums_allows_grouping(options(sort_by), "Owner".to_owned()) && albums_allows_grouping(options(sort_by), "None".to_owned()));
            let sections = albums_sections(album_list(), options(sort_by), Some("me".to_owned()), album_names());
            assert_eq!(sections.iter().map(|section| section.header.clone()).collect::<Vec<_>>(), [None]);
        }
        assert_eq!(albums_grouping(options("OldestPhoto")), "Year");
        assert_eq!(albums_grouping(albums_options("All", "Owner", "asc", "DateCreated", "desc")), "Owner");
        assert_eq!(albums_group_order_by_default("Year".to_owned()), "desc");
        assert_eq!(albums_group_order_by_default("Owner".to_owned()), "asc");
        assert_eq!(albums_sort_order_by_default("Title".to_owned()), "asc");
        for sort_by in ["ItemCount", "DateModified", "DateCreated", "MostRecentPhoto", "OldestPhoto"] {
            assert_eq!(albums_sort_order_by_default(sort_by.to_owned()), "desc");
        }
    }

    #[test]
    fn albums_keep_their_collapsed_groups_for_each_grouping_as_immich_does() {
        let stored = albums_collapse_toggled(String::new(), "year-2024".to_owned(), "Year".to_owned());
        let stored = albums_collapse_toggled(stored, "owner-zoe".to_owned(), "Owner".to_owned());
        assert_eq!(stored, r#"{"Owner":["owner-zoe"],"Year":["year-2024"]}"#);
        assert_eq!(albums_collapsed(stored.clone(), "Year".to_owned()), ["year-2024"]);
        assert!(albums_collapsed(stored.clone(), "None".to_owned()).is_empty());
        assert_eq!(albums_collapse_toggled(stored.clone(), "albums".to_owned(), "None".to_owned()), stored, "without a grouping nothing changes");
        let stored = albums_collapse_toggled(stored, "year-2024".to_owned(), "Year".to_owned());
        assert_eq!(albums_collapsed_set(stored, Vec::new(), "Owner".to_owned()), "{}");
        let all = albums_collapsed_set("{}".to_owned(), vec!["year-2025".to_owned(), "year-unknown".to_owned()], "Year".to_owned());
        assert_eq!(albums_collapsed(all, "Year".to_owned()), ["year-2025", "year-unknown"]);
        assert!(albums_collapsed("not json".to_owned(), "Year".to_owned()).is_empty());
    }

    fn kept(options: &[(&str, &str)]) -> HashMap<String, String> {
        options.iter().map(|(option, code)| ((*option).to_owned(), (*code).to_owned())).collect()
    }

    fn grid(show: &str, media_type: &str, sort_by: &str, order: &str, location: &str, owner: &str) -> GridOptions {
        GridOptions {
            show: show.to_owned(),
            media_type: media_type.to_owned(),
            sort_by: sort_by.to_owned(),
            order: order.to_owned(),
            location: location.to_owned(),
            owner: owner.to_owned(),
        }
    }

    #[test]
    fn a_pages_options_kept_in_the_macs_spelling_come_back_in_linuxs_limited_to_what_it_offers() {
        let options = |page: &str, kept_options: &[(&str, &str)]| grid_options(page.to_owned(), kept(kept_options));
        let defaults = grid("all", "all", "taken", "desc", "all", "anyone");
        assert_eq!(options("library", &[]), defaults);
        let mac = [("show", "Favorites"), ("sortBy", "createdAt"), ("order", "asc")];
        assert_eq!(options("library", &mac), grid("favorites", "all", "added", "asc", "all", "anyone"));
        assert_eq!(options("library", &[("show", "favorites"), ("sortBy", "added"), ("order", "asc")]), options("library", &mac));
        assert_eq!(options("archive", &[]), defaults, "each page its own");
        assert_eq!(options("library", &[("owner", "Mine")]).owner, "mine", "only the Library reads whose photos it shows");
        assert_eq!(options("person", &[("owner", "Mine")]).owner, "anyone");
        assert_eq!(options("favorites", &[("show", "Favorites")]), defaults, "pages without a favorites filter ignore a kept one");
        assert_eq!(options("partner", &[("show", "Favorites"), ("mediaType", "VIDEO")]), defaults);
        assert_eq!(options("tag", &[("order", "Nonsense")]).order, "desc");
        let everything = [("show", "Favorites"), ("sortBy", "createdAt"), ("order", "asc"), ("mediaType", "VIDEO"), ("location", "All")];
        assert_eq!(options("videos", &everything), grid("favorites", "all", "taken", "asc", "all", "anyone"));
        assert_eq!(options("largeFiles", &[("mediaType", "IMAGE"), ("order", "asc")]), grid("all", "photos", "taken", "desc", "all", "anyone"));
        assert_eq!(options("geolocation", &[]).location, "missing", "Assign Location starts with the photos without a place");
        assert_eq!(options("geolocation", &everything), grid("all", "all", "added", "asc", "all", "anyone"));
        assert_eq!(options("library", &[("location", "Missing")]).location, "all", "other pages ignore a place filter");
        assert_eq!(options("everything", &mac), defaults, "a page the core does not know offers none");
    }

    #[test]
    fn a_code_kept_in_either_spelling_is_written_in_linuxs() {
        let code = |option: &str, code: &str| grid_option_code(option.to_owned(), code.to_owned());
        assert_eq!(code("mediaType", "VIDEO").as_deref(), Some("videos"));
        assert_eq!(code("mediaType", "photos").as_deref(), Some("photos"));
        assert_eq!(code("show", "Favorites").as_deref(), Some("favorites"));
        assert_eq!(code("sortBy", "createdAt").as_deref(), Some("added"));
        assert_eq!(code("sortBy", "takenAt").as_deref(), Some("taken"));
        assert_eq!(code("order", "asc").as_deref(), Some("asc"));
        assert_eq!(code("location", "Missing").as_deref(), Some("missing"));
        assert_eq!(code("owner", "Anyone").as_deref(), Some("anyone"));
        assert_eq!(code("order", "Nonsense"), None);
        assert_eq!(code("size", "large"), None);
    }

    #[test]
    fn pages_offer_their_options() {
        let media: Vec<&str> = ["library", "favorites", "archive", "partner", "person", "tag", "locked", "videos", "largeFiles", "geolocation"]
            .into_iter()
            .filter(|page| grid_offers((*page).to_owned()).media_type)
            .collect();
        assert_eq!(media, ["library", "favorites", "archive", "person", "tag", "locked", "largeFiles"]);
        let assign = grid_offers("geolocation".to_owned());
        assert!(assign.location && !assign.favorites && !assign.media_type && assign.sort_by && assign.order && assign.default_location == "missing");
        let library = grid_offers("library".to_owned());
        assert!(library.owner && !library.location && library.default_location == "all");
        assert!(!grid_offers("largeFiles".to_owned()).order && !grid_offers("videos".to_owned()).sort_by);
        assert!(!grid_offers("everything".to_owned()).favorites);
    }

    #[test]
    fn view_options_mean_what_immich_is_asked_and_what_the_grid_leaves_out() {
        let none = grid_facts(grid("all", "all", "taken", "desc", "all", "anyone"));
        assert_eq!(
            none,
            GridFacts { is_filtered: false, hides_located: false, favorites_only: false, asset_type: None, searches_timeline: false, sorts_by_date_added: false, own_photos_only: false, oldest_first: false },
            "the defaults ask the server for exactly what the page asks for"
        );
        assert!(grid_facts(grid("Favorites", "all", "taken", "desc", "all", "anyone")).favorites_only);
        let mine = grid_facts(grid("all", "all", "createdAt", "desc", "all", "Mine"));
        assert!(mine.own_photos_only && mine.is_filtered && !mine.searches_timeline && mine.sorts_by_date_added && !mine.favorites_only);
        let added = grid_facts(grid("all", "all", "added", "asc", "all", "anyone"));
        assert!(added.sorts_by_date_added && added.oldest_first && !added.is_filtered);
        let videos = grid_facts(grid("all", "VIDEO", "added", "desc", "all", "anyone"));
        assert!(videos.searches_timeline && videos.is_filtered && !videos.sorts_by_date_added);
        assert_eq!(videos.asset_type.as_deref(), Some("VIDEO"));
        assert_eq!(grid_facts(grid("all", "photos", "taken", "desc", "all", "anyone")).asset_type.as_deref(), Some("IMAGE"));
        let located = grid_facts(grid("all", "all", "taken", "desc", "Missing", "anyone"));
        assert!(located.hides_located && located.is_filtered && !located.searches_timeline);
    }

    #[test]
    fn a_photos_month_goes_by_its_own_clock_or_by_date_added_the_upload_in_utc() {
        let taken = "2026-01-01T00:30:00.000Z".to_owned();
        let uploaded = Some(SystemTime::UNIX_EPOCH + Duration::from_secs(1_767_223_800)); // 2025-12-31T23:30:00Z
        let month = |options: GridOptions, created_at: Option<SystemTime>| grid_month(options, taken.clone(), created_at);
        assert_eq!(month(grid("all", "all", "taken", "desc", "all", "anyone"), uploaded).as_deref(), Some("2026-01"));
        assert_eq!(month(grid("all", "all", "createdAt", "asc", "all", "anyone"), uploaded).as_deref(), Some("2025-12"));
        assert_eq!(month(grid("all", "all", "added", "asc", "all", "anyone"), None), None);
        assert_eq!(month(grid("all", "VIDEO", "added", "asc", "all", "anyone"), uploaded).as_deref(), Some("2026-01"), "search groups by the month taken");
    }

    /// A Mac's or an iPhone's page read with its options kept: the query the core makes.
    fn query(page: &str, source: TimelineSource, settings: TimelineSettings, kept_options: &[(&str, &str)]) -> GridQuery {
        grid_query(source, settings, Some(grid_options(page.to_owned(), kept(kept_options))))
    }

    /// The request a timeline query sends.
    fn sent(query: GridQuery) -> HashMap<String, String> {
        match query {
            GridQuery::Timeline { source, settings } => timeline_parameters(source, settings),
            GridQuery::Search { search } => panic!("a search: {search:?}"),
        }
    }

    fn settings(stacked: bool, favorites_only: bool, oldest_first: bool, by_date_added: bool) -> TimelineSettings {
        TimelineSettings { favorites_only, oldest_first, by_date_added, stacked, coordinates: false, without_place: false }
    }

    #[test]
    fn each_pages_timeline_asks_what_the_macs_typed_call_asked_for_its_view_options() {
        // Each page as the Mac and the iPhone read it without options: every timeline stacked (the library's scope is),
        // and the typed call the app made before for the same options, which the core's query sends the same.
        let stacked = settings(true, false, false, false);
        let library = |kept_options: &[(&str, &str)]| query("library", TimelineSource::LibraryStacked, TimelineSettings::default(), kept_options);
        let typed = |source: TimelineSource, settings: TimelineSettings| timeline_parameters(source, settings);
        assert_eq!(library(&[]), GridQuery::Timeline { source: TimelineSource::LibraryStacked, settings: TimelineSettings::default() });
        assert_eq!(sent(library(&[("show", "favorites")])), typed(TimelineSource::Library, settings(true, true, false, false)), "favorites without the partners'");
        assert_eq!(library(&[("owner", "mine")]), GridQuery::Timeline { source: TimelineSource::Library, settings: stacked }, "the account's own, stacked");
        assert_eq!(
            library(&[("owner", "Mine"), ("show", "Favorites"), ("order", "asc")]),
            GridQuery::Timeline { source: TimelineSource::Library, settings: settings(true, true, true, false) }
        );
        assert_eq!(
            library(&[("order", "asc"), ("sortBy", "createdAt")]),
            GridQuery::Timeline { source: TimelineSource::LibraryStacked, settings: settings(false, false, true, true) }
        );
        let page = |page: &str, source: TimelineSource, kept_options: &[(&str, &str)]| query(page, source, stacked, kept_options);
        assert_eq!(page("favorites", TimelineSource::Favorites, &[("order", "asc"), ("sortBy", "added")]), GridQuery::Timeline { source: TimelineSource::Favorites, settings: settings(true, false, true, true) });
        assert_eq!(page("archive", TimelineSource::Archive, &[("show", "favorites")]), GridQuery::Timeline { source: TimelineSource::Archive, settings: settings(true, true, false, false) });
        assert_eq!(page("locked", TimelineSource::Locked, &[("order", "asc")]), GridQuery::Timeline { source: TimelineSource::Locked, settings: settings(true, false, true, false) });
        let partner = TimelineSource::Partner { user_id: "u".to_owned() };
        assert_eq!(page("partner", partner.clone(), &[("order", "asc"), ("sortBy", "added"), ("show", "favorites")]), GridQuery::Timeline { source: partner, settings: settings(true, false, true, true) }, "a partner's favorites are their own");
        let person = TimelineSource::Person { id: "p".to_owned() };
        assert_eq!(page("person", person.clone(), &[("show", "favorites"), ("order", "asc")]), GridQuery::Timeline { source: person, settings: settings(true, true, true, false) });
        let tag = TimelineSource::Tag { id: "t".to_owned() };
        assert_eq!(page("tag", tag.clone(), &[("sortBy", "added")]), GridQuery::Timeline { source: tag, settings: settings(true, false, false, true) });
        // Assign Location: the library's own photos with their coordinates, those without a place alone where the server
        // can say (Immich v4); the grid leaves out the others an older server sends.
        let located = TimelineSettings { coordinates: true, ..stacked };
        let assign = query("geolocation", TimelineSource::Library, located, &[("order", "asc"), ("sortBy", "added")]);
        let placeless = TimelineSettings { oldest_first: true, by_date_added: true, without_place: true, ..located };
        assert_eq!(assign, GridQuery::Timeline { source: TimelineSource::Library, settings: placeless });
        assert_eq!(sent(assign).get("hasCoordinates").map(String::as_str), Some("false"));
        let every = query("geolocation", TimelineSource::Library, located, &[("location", "all")]);
        assert_eq!(every, GridQuery::Timeline { source: TimelineSource::Library, settings: located }, "with a place or not");
        // A page without view options reads as it is: an album in its order, the trash.
        let album = TimelineSource::Album { id: "a".to_owned() };
        let oldest = settings(true, false, true, false);
        assert_eq!(grid_query(album.clone(), oldest, None), GridQuery::Timeline { source: album, settings: oldest });
        assert_eq!(grid_query(TimelineSource::Trash, stacked, None), GridQuery::Timeline { source: TimelineSource::Trash, settings: stacked });
    }

    #[test]
    fn photos_or_videos_alone_search_as_the_macs_grid_searched() {
        let stacked = settings(true, false, false, false);
        let search = |page: &str, source: TimelineSource, kept_options: &[(&str, &str)]| match query(page, source, stacked, kept_options) {
            GridQuery::Search { search } => search,
            other => panic!("not a search: {other:?}"),
        };
        let found = |kind: &str, visibility: Option<&str>, favorites_only: bool, oldest_first: bool| GridSearch {
            kind: kind.to_owned(),
            visibility: visibility.map(str::to_owned),
            favorites_only,
            person_id: None,
            tag_id: None,
            album_id: None,
            oldest_first,
        };
        assert_eq!(search("library", TimelineSource::LibraryStacked, &[("mediaType", "photos")]), found("IMAGE", Some("timeline"), false, false));
        assert_eq!(search("library", TimelineSource::LibraryStacked, &[("mediaType", "VIDEO"), ("show", "Favorites"), ("order", "asc")]), found("VIDEO", Some("timeline"), true, true));
        assert_eq!(search("library", TimelineSource::LibraryStacked, &[("mediaType", "photos"), ("owner", "mine"), ("sortBy", "added")]), found("IMAGE", Some("timeline"), false, false), "search has no date added, and no partners");
        assert_eq!(search("favorites", TimelineSource::Favorites, &[("mediaType", "videos")]), found("VIDEO", None, true, false), "the favorites, archived ones included");
        assert_eq!(search("archive", TimelineSource::Archive, &[("mediaType", "photos")]), found("IMAGE", Some("archive"), false, false));
        assert_eq!(search("locked", TimelineSource::Locked, &[("mediaType", "videos")]), found("VIDEO", Some("locked"), false, false));
        let person = search("person", TimelineSource::Person { id: "p".to_owned() }, &[("mediaType", "photos")]);
        assert_eq!(person, GridSearch { person_id: Some("p".to_owned()), ..found("IMAGE", Some("timeline"), false, false) });
        let tag = search("tag", TimelineSource::Tag { id: "t".to_owned() }, &[("mediaType", "photos"), ("order", "asc")]);
        assert_eq!(tag, GridSearch { tag_id: Some("t".to_owned()), ..found("IMAGE", None, false, true) });
        // Pages without a media type keep their timeline, whatever is kept.
        let partner = TimelineSource::Partner { user_id: "u".to_owned() };
        assert_eq!(query("partner", partner.clone(), stacked, &[("mediaType", "VIDEO")]), GridQuery::Timeline { source: partner, settings: stacked });
        let located = TimelineSettings { coordinates: true, ..stacked };
        let placeless = TimelineSettings { without_place: true, ..located };
        assert_eq!(query("geolocation", TimelineSource::Library, located, &[("mediaType", "photos")]), GridQuery::Timeline { source: TimelineSource::Library, settings: placeless });
    }

    #[test]
    fn a_timeline_asked_as_a_request_sends_what_the_typed_call_sends() {
        let sent = |source: TimelineSource, settings: TimelineSettings| {
            let mut parameters: Vec<(String, String)> = timeline_parameters(source, settings).into_iter().collect();
            parameters.sort();
            parameters
        };
        let pairs = |pairs: &[(&str, &str)]| {
            let mut pairs: Vec<(String, String)> = pairs.iter().map(|(name, value)| ((*name).to_owned(), (*value).to_owned())).collect();
            pairs.sort();
            pairs
        };
        assert_eq!(sent(TimelineSource::LibraryStacked, TimelineSettings::default()), pairs(&[("visibility", "timeline"), ("withStacked", "true"), ("withPartners", "true")]));
        assert_eq!(
            sent(TimelineSource::LibraryStacked, settings(false, true, true, true)),
            pairs(&[("visibility", "timeline"), ("withStacked", "true"), ("isFavorite", "true"), ("order", "asc"), ("orderBy", "createdAt")])
        );
        assert_eq!(sent(TimelineSource::Library, TimelineSettings { coordinates: true, ..settings(true, false, false, false) }), pairs(&[("visibility", "timeline"), ("withStacked", "true"), ("withCoordinates", "true")]));
        assert_eq!(sent(TimelineSource::Album { id: "a".to_owned() }, settings(true, false, true, false)), pairs(&[("albumId", "a"), ("withStacked", "true"), ("order", "asc")]));
        assert_eq!(sent(TimelineSource::Trash, settings(true, false, false, false)), pairs(&[("isTrashed", "true"), ("withStacked", "true")]));
    }

    #[test]
    fn folders_come_in_the_languages_order_with_their_cards_photos() {
        let paths = vec!["/data/library/Zebra".to_owned(), "/data/library/Ålesund".to_owned(), "/data/upload/u1".to_owned()];
        let listed = gallery_folders(paths, ranked(&[&["library"], &["upload"], &["u1"], &["Zebra"], &["Ålesund"]]));
        assert_eq!(listed.start, "/data");
        assert_eq!(listed.first, ["/data/library", "/data/upload"]);
        let order: Vec<&str> = listed.folders.iter().map(|folder| folder.path.as_str()).collect();
        assert_eq!(order, ["/data", "/data/library", "/data/library/Zebra", "/data/library/Ålesund", "/data/upload", "/data/upload/u1"]);
        assert_eq!(listed.folders[1].cover_from, ["/data/library/Zebra", "/data/library/Ålesund"]);
        let photo = |id: &str, seconds: u64, hidden: bool| GalleryFolderPhoto {
            id: id.to_owned(),
            taken: Some(SystemTime::UNIX_EPOCH + Duration::from_secs(seconds)),
            hidden,
        };
        let contents = gallery_folder_contents(vec![photo("old", 10, false), photo("new", 20, false), photo("locked", 30, true)], None);
        assert_eq!(contents, GalleryFolderContents { count: 2, newest: vec!["new".into(), "old".into()] });
        assert_eq!(gallery_folder_card_photos(vec![Some(contents.clone()), None]), ["new", "old"]);
        assert!(gallery_folder_card_photos(vec![None, Some(contents)]).is_empty());
    }
}
