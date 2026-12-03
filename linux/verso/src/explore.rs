//! The pages for finding photos: search, places, memories and tags (the server's folders are `folders_page`'s);
//! sharing (shared links, partners); and the utilities (duplicates, large files).

use std::cell::RefCell;
use std::rc::Rc;

use adw::prelude::*;
use gtk::{gio, glib};
use immich_api::search::AssetQuery;
use verso_desktop::images::Kind as ImageKind;
use verso_desktop::library::Source;
use verso_core::grid_options::GridPage;
use verso_desktop::settings;
use verso_core::links::ImmichItem;
use verso_core::names::caseless;
use verso_core::places::{self, GroupBy, Header, SortBy};
use verso_linux::i18n::{tr, tr_in, tr_n};

use crate::collections::{add_card, card_page, item_actions};
use crate::pages::{self, Kind, Spec};
use crate::window::Window;

// --- Search ---



// --- Places ---

/// A place: its city and country, and the photo that shows it.
#[derive(Debug, Clone)]
struct Place {
    city: String,
    country: String,
    photo_id: String,
}

/// A country and its places; `None` for places without a country.
struct Country {
    name: Option<String>,
    places: Vec<Place>,
}

/// The places by name, all of them or grouped by country, the places without one last (`verso_core::places`, which
/// arranges them for the Mac and the iPhone too, where they can also go by when each was last visited).
fn arranged(shown: &[Place], group_by: GroupBy) -> Vec<Country> {
    let read: Vec<places::Place> = shown.iter().map(|place| places::Place { city: place.city.clone(), country: Some(place.country.clone()), visit: None }).collect();
    places::Arrangement { group_by, sort_by: SortBy::Name }
        .groups(&read, caseless)
        .into_iter()
        .map(|group| Country {
            name: match group.header {
                Some(Header::Country(name)) => Some(name),
                Some(Header::UnknownCountry) | None => None,
            },
            places: group.places.into_iter().map(|index| shown[index].clone()).collect(),
        })
        .collect()
}

pub fn places_page(window: &Window) -> adw::NavigationPage {
    let cards = card_page(
        tr_in("page", "Places"),
        // Translators: The heading on the Places page, or on a country's page of cities, when no photo has a place.
        tr("No Places"),
        "mark-location-symbolic",
    );
    cards.page.add_css_class("verso-card-page");
    cards.header.pack_start(&crate::cards::zoom_buttons());
    // Cities, or countries, each opening its cities (the Mac gallery's and Immich's grouping), remembered.
    let modes = adw::ToggleGroup::new();
    // Translators: One of two toggles at the top of the Places page: show the places as cities.
    modes.add(adw::Toggle::builder().name(GroupBy::None.code()).label(tr("Cities")).build());
    // Translators: One of two toggles at the top of the Places page: show the places grouped by country.
    modes.add(adw::Toggle::builder().name(GroupBy::Country.code()).label(tr("Countries")).build());
    let group_by = settings::shared().get("places.groupBy").and_then(|code| GroupBy::from_code(&code)).unwrap_or_default();
    modes.set_active_name(Some(group_by.code()));
    cards.header.set_title_widget(Some(&modes));
    let Some(session) = window.session() else { return cards.page };
    let client = session.connection.client.clone();
    let places: Rc<RefCell<Vec<Place>>> = Rc::default();
    let render = {
        let (weak_window, flow, stack, places, weak_modes) = (window.downgrade(), cards.flow.clone(), cards.stack.clone(), places.clone(), modes.downgrade());
        Rc::new(move || {
            let (Some(window), Some(modes)) = (weak_window.upgrade(), weak_modes.upgrade()) else { return };
            while let Some(child) = flow.first_child() {
                flow.remove(&child);
            }
            let places = places.borrow();
            stack.set_visible_child_name(if places.is_empty() { "empty" } else { "cards" });
            // Countries as cards; cities, often many, as square tiles, as People's faces.
            let group_by = modes.active_name().and_then(|code| GroupBy::from_code(&code)).unwrap_or_default();
            if group_by == GroupBy::Country {
                flow.set_max_children_per_line(5);
                flow.remove_css_class("verso-faces");
                flow.add_css_class("verso-cards");
                for country in arranged(&places, group_by) {
                    add_country_card(&window, &flow, country);
                }
            } else {
                city_flow(&flow);
                for place in arranged(&places, group_by).into_iter().flat_map(|group| group.places) {
                    add_city_card(&window, &flow, &place, true);
                }
            }
        })
    };
    let again = render.clone();
    modes.connect_active_name_notify(move |modes| {
        settings::shared().set("places.groupBy", Some(modes.active_name().as_deref().unwrap_or(GroupBy::None.code())));
        again();
    });
    let (weak_window, read) = (window.downgrade(), places.clone());
    crate::tasks::run(async move { client.city_assets().await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| {
        let Some(window) = weak_window.upgrade() else { return };
        match outcome {
            Ok(assets) => {
                let found: Vec<Place> = assets
                    .iter()
                    .filter_map(|details| {
                        let exif = details.exif.as_ref()?;
                        let city = exif.city.clone().filter(|city| !city.is_empty())?;
                        Some(Place { city, country: exif.country.clone().unwrap_or_default(), photo_id: details.id.clone() })
                    })
                    .collect();
                read.replace(found);
                render();
            }
            Err(message) => window.load_failed(&message),
        }
    });
    cards.page
}

/// A flow of cities: square tiles, as many on a line as fit, as People's faces.
fn city_flow(flow: &gtk::FlowBox) {
    flow.set_max_children_per_line(20);
    flow.remove_css_class("verso-cards");
    flow.add_css_class("verso-faces");
}

/// A city as a square tile: its photo, its name on it, and its country under the name where cities of several
/// countries show (`with_country`); it opens the city's photos.
fn add_city_card(window: &Window, flow: &gtk::FlowBox, place: &Place, with_country: bool) {
    let Some(session) = window.session() else { return };
    let picture = crate::cards::picture(&session.textures, ImageKind::Thumbnail, &place.photo_id);
    let (tile, _) = crate::cards::square_tile(&picture, &place.city, with_country.then_some(place.country.as_str()));
    let (weak_window, city, country) = (window.downgrade(), place.city.clone(), place.country.clone());
    add_card(flow, &tile, &format!("{} {}", place.city, place.country), move || {
        if let Some(window) = weak_window.upgrade() {
            window.push_page(&place_page(&window, Some(city.clone()), Some(country.clone()).filter(|country| !country.is_empty())));
        }
    });
}

/// How many cities a country's card names on hover, the last place given to how many more there are.
const HOVER_CITIES: usize = 12;

/// A country as a card: three of its places' photos, each labelled with its city; its name, how many places and the
/// years its photos span on the photos (the years read as the card first shows); its first places by name on hover.
fn add_country_card(window: &Window, flow: &gtk::FlowBox, country: Country) {
    let Some(session) = window.session() else { return };
    // Translators: The name on a country's card on the Places page for the places whose country is not known.
    let name = country.name.clone().unwrap_or_else(|| tr("Unknown Country").to_owned());
    let shown = crate::cards::Card::new(&name, true);
    shown.set_photos(&session.textures, &country.places.iter().take(3).map(|place| crate::cards::Shown::labelled(&place.photo_id, &place.city)).collect::<Vec<_>>());
    let count = country.places.len();
    // Translators: The line under a country's name on its card on the Places page: how many places (cities) it has.
    // {count} is the number. The years its photos span may follow, after a dot.
    let places = tr_n("{count} place", "{count} places", count as u64).replace("{count}", &count.to_string());
    // Its first cities on hover, and how many more: all of them are a click away.
    let mut cities: Vec<String> = country.places.iter().take(if count > HOVER_CITIES { HOVER_CITIES - 1 } else { count }).map(|place| place.city.clone()).collect();
    if count > HOVER_CITIES {
        let more = count - cities.len();
        cities.push(tr_n("{count} more", "{count} more", more as u64).replace("{count}", &more.to_string()));
    }
    shown.root.set_tooltip_text(Some(&crate::cards::and_list(&cities)));
    let line = shown.line(&places);
    if let Some(named) = country.name.clone() {
        // Its first and its last photo, once the card shows.
        let (client, asked) = (session.connection.client.clone(), std::cell::Cell::new(false));
        let line = line.downgrade();
        shown.root.connect_map(move |_| {
            if asked.replace(true) {
                return;
            }
            let query = AssetQuery { country: Some(named.clone()), visibility: Some(immich_api::Visibility::Timeline), ..AssetQuery::default() };
            let oldest = AssetQuery { oldest_first: true, ..query.clone() };
            let (client, line, places) = (client.clone(), line.clone(), places.clone());
            crate::tasks::run(
                async move {
                    let first = client.search_assets(&oldest, 1, None).await.ok()?.assets.into_iter().next()?;
                    let last = client.search_assets(&query, 1, None).await.ok()?.assets.into_iter().next()?;
                    Some((chrono::Datelike::year(&first.local_date_time), chrono::Datelike::year(&last.local_date_time)))
                },
                move |span| {
                    if let (Some((first, last)), Some(line)) = (span, line.upgrade()) {
                        crate::cards::say(&line, &crate::cards::joined(&[places, crate::cards::years(first, last)]));
                    }
                },
            );
        });
    }
    let card = shown.root.clone();
    let (weak_window, title) = (window.downgrade(), name.clone());
    add_card(flow, &card, &name, move || {
        let Some(window) = weak_window.upgrade() else { return };
        let cities = card_page(&title, tr("No Places"), "mark-location-symbolic");
        cities.page.add_css_class("verso-card-page");
        cities.header.pack_start(&crate::cards::zoom_buttons());
        cities.stack.set_visible_child_name("cards");
        city_flow(&cities.flow);
        for place in &country.places {
            add_city_card(&window, &cities.flow, place, false);
        }
        window.push_page(&cities.page);
    });
}

/// The photos of a city (in a country), or of a whole country.
pub fn place_page(window: &Window, city: Option<String>, country: Option<String>) -> adw::NavigationPage {
    let title = city.clone().or_else(|| country.clone()).unwrap_or_default();
    let query = AssetQuery { city: city.clone(), country: country.clone(), visibility: Some(immich_api::Visibility::Timeline), ..AssetQuery::default() };
    let mut spec = Spec::new(&title, Source::Search(Box::new(query)), Kind::Plain);
    let item = match (city, country) {
        (Some(city), country) => Some(ImmichItem::City { country, city }),
        (None, Some(country)) => Some(ImmichItem::Country(country)),
        _ => None,
    };
    if let Some(item) = item {
        let menu = gio::Menu::new();
        crate::crosslink::append(&menu, item.kind().as_str(), "page");
        spec.menu = Some(menu);
        spec.actions = item_actions(window, item);
    }
    pages::grid_page(window, spec).0
}

// --- Memories ---

// --- Utilities ---

pub fn large_files_page(window: &Window) -> adw::NavigationPage {
    // Translators: The title of the page that lists the library's largest photos and videos, biggest first; also its
    // entry in the sidebar.
    let title = tr("Large Files");
    // Translators: The heading on the Large Files page when the library has no photos or videos.
    let spec = Spec::new(title, Source::LargeFiles { favorites_only: false, kind: None }, Kind::Plain).arranged(GridPage::LargeFiles).empty(tr("No Large Files"), "drive-harddisk-symbolic");
    pages::grid_page(window, spec).0
}

/// Assign Location: the photos without a location, each with its place on it, as the Mac gallery's page; or every
/// photo, to see which have one. Assign Location sets the selection's place.
pub fn assign_location_page(window: &Window) -> adw::NavigationPage {
    let all = settings::shared().get("grid.geolocation.location").as_deref() == Some("all");
    // Translators: The title of the page that shows the photos without a location, to give them one; also its entry
    // in the sidebar.
    let title = tr("Assign Location");
    // Translators: The heading on the Assign Location page when every photo and video has a location.
    let mut spec = Spec::new(title, Source::WithoutLocation { all }, Kind::Plain).empty(tr("All Items Have a Location"), "mark-location-symbolic");
    let location = gio::Menu::new();
    // Translators: A choice in the Assign Location page's menu, under Location: show only the photos without a
    // location. The other choice is All Items.
    location.append(Some(tr("Without Location")), Some("page.location::missing"));
    location.append(Some(tr("All Items")), Some("page.location::all"));
    let menu = gio::Menu::new();
    menu.append_section(Some(tr("Location")), &location);
    spec.menu = Some(menu);
    let action = gio::SimpleAction::new_stateful("location", Some(glib::VariantTy::STRING), &(if all { "all" } else { "missing" }).to_variant());
    let shown_grid: Rc<RefCell<Option<crate::grid::WeakGrid>>> = Rc::default();
    let holder = shown_grid.clone();
    action.connect_change_state(move |action, value| {
        let Some(value) = value else { return };
        action.set_state(value);
        let all = value.get::<String>().as_deref() == Some("all");
        settings::shared().set("grid.geolocation.location", all.then_some("all"));
        if let Some(grid) = holder.borrow().as_ref().and_then(crate::grid::WeakGrid::upgrade) {
            grid.set_empty_title(if all { tr("No Photos") } else { tr("All Items Have a Location") });
            grid.set_source_and_land(Source::WithoutLocation { all });
        }
    });
    spec.actions.push(action);
    let assign = gtk::Button::builder()
        // Translators: The button on the Assign Location page that opens a map to set the place of the photos selected.
        .label(tr("Assign Location…"))
        .action_name("selection.place")
        // Translators: The tooltip of the Assign Location… button on the Assign Location page.
        .tooltip_text(tr("Set the place of the photos selected"))
        .build();
    spec.buttons.push(assign.upcast());
    let (page, grid) = pages::grid_page(window, spec);
    if let Some(grid) = &grid {
        grid.show_place_badges();
    }
    shown_grid.replace(grid.as_ref().map(crate::grid::Grid::downgrade));
    page
}
