//! The welcome, "Welcome to Verso" (SPEC.md, "The welcome"; ARCHITECTURE.md, "The welcome"): a dialog whose pages push
//! as GNOME's do, shown once on each device, after the first sign-in or at the first start of a version that has it,
//! with only the pages this device has not seen (`verso_core::welcome::unseen`); closing it counts as done. The main
//! menu's Welcome to Verso… shows every page again.
//!
//! Nothing lives in it: each page changes a setting that stays where it is. Your Library sets View Options' Month
//! Headings and Newest Photos and the toolbar's Square Photos at once; More in Your Library the account's Folders and
//! Tags in Immich (Preferences, Immich Features), Show Tags on Photos and Smart Albums (Preferences, General); Verso
//! Drive its switch (Preferences, Verso Drive). The pictures are drawn by the window, from the person's own newest
//! photos, so they follow the light and dark styles and their words are translated.

use std::cell::{Cell, RefCell};
use std::rc::Rc;

use adw::prelude::*;
use immich_api::{TimelineOptions, TimelineScope, YearMonth};
use serde_json::Value;
use verso_core::grid_options::{GridPage, Order};
use verso_core::welcome::{self as core, GridLook, Look, Page, MONTH_HEADINGS_KEY, NEWEST_END_KEY, SEEN_KEY};
use verso_desktop::images::Kind as ImageKind;
use verso_desktop::layout;
use verso_desktop::library::{self, Source, Tile};
use verso_desktop::{account_preferences, arrangement, settings, text};
use verso_linux::i18n::{tr, tr_in};

use crate::textures::Textures;
use crate::window::Window;

/// The width of a look's picture.
const PICTURE_WIDTH: i32 = 224;
const GAP: i32 = 2;
/// The Verso Drive mark, as Preferences shows it.
const DRIVE_MARK: &str = "dev.hviid.Verso-symbolic";

thread_local! {
    /// The welcome is open in one of the app's windows.
    static OPEN: Cell<bool> = const { Cell::new(false) };
}

/// The pages this platform shows: Verso Drive's only where Verso has the drive (not in the Flatpak or the AppImage).
fn offered() -> Vec<Page> {
    Page::offered(verso_core::product::current().drive, false)
}

/// An install signed in from before the welcome keeps what its grid showed until its welcome: before any grid is made,
/// the grid's settings it does not have yet are written as it showed them (`GridLook::kept_before`), its newest photos
/// where its Library's Order had them. Whether anything was written.
pub fn keep_earlier_look() -> bool {
    let settings = settings::shared();
    if settings.get(SEEN_KEY).is_some() {
        return false;
    }
    let oldest_first = arrangement::load(GridPage::Library, settings).order == Order::OldestFirst;
    let kept = GridLook::kept_before(true, oldest_first);
    let mut written = false;
    let mut keep = |key: &str, value: &str| {
        if settings.get(key).is_none() {
            settings.set(key, Some(value));
            written = true;
        }
    };
    keep(NEWEST_END_KEY, kept.newest_end.code());
    keep(MONTH_HEADINGS_KEY, if kept.month_headings { "true" } else { "false" });
    if let Some(squares) = kept.squares {
        keep(crate::grid::SQUARES, if squares { "true" } else { "false" });
    }
    written
}

/// A sign-in on a device with none: the welcome is still to come, but this is no install from before, so the grid has
/// Photos' defaults and the next start does not keep an earlier look.
pub fn signed_in_anew() {
    let settings = settings::shared();
    if settings.get(SEEN_KEY).is_none() {
        settings.set(SEEN_KEY, Some(""));
    }
}

/// Show the welcome's pages this device has not seen, if any.
pub fn offer(window: &Window) {
    let seen = settings::shared().get(SEEN_KEY).unwrap_or_default();
    let pages = core::unseen(&seen, &offered());
    if !pages.is_empty() {
        show(window, Some(pages));
    }
}

/// The newest photos, for the pictures: the newest month's and the one before's, newest first.
#[derive(Default)]
struct Newest {
    months: Vec<(YearMonth, Vec<Tile>)>,
}

impl Newest {
    fn photos(&self) -> Vec<Tile> {
        self.months.iter().flat_map(|(_, tiles)| tiles.iter().cloned()).collect()
    }
}

/// What fills the pictures once the newest photos are read.
type Fill = Box<dyn Fn(&Newest)>;

/// Show the welcome: `pages`, or every page the platform has.
pub fn show(window: &Window, pages: Option<Vec<Page>>) {
    if OPEN.get() {
        return;
    }
    let Some(session) = window.session() else { return };
    let pages = pages.unwrap_or_else(offered);
    if pages.is_empty() {
        return;
    }
    OPEN.set(true);
    let navigation = adw::NavigationView::new();
    let dialog = adw::Dialog::builder()
        // Translators: The title of the welcome dialog, a few pages shown after the first sign-in.
        .title(tr("Welcome to Verso"))
        .content_width(640)
        .content_height(620)
        .child(&navigation)
        .build();
    let fills: Rc<RefCell<Vec<Fill>>> = Rc::default();
    let built: Rc<RefCell<Vec<adw::NavigationPage>>> = Rc::default();
    for (index, page) in pages.iter().enumerate() {
        let last = index + 1 == pages.len();
        // Continue pushes the next page; Done, on the last, closes.
        let next: Rc<dyn Fn()> = {
            let (weak_navigation, weak_dialog, built) = (navigation.downgrade(), dialog.downgrade(), built.clone());
            Rc::new(move || {
                let following = built.borrow().get(index + 1).cloned();
                match (following, weak_navigation.upgrade()) {
                    (Some(following), Some(navigation)) => navigation.push(&following),
                    _ => {
                        if let Some(dialog) = weak_dialog.upgrade() {
                            dialog.close();
                        }
                    }
                }
            })
        };
        let place = (index, pages.len());
        let shown = match page {
            Page::Look => look_page(window, &session.textures, &fills, next, last, place),
            Page::More => more_page(window, next, last, place),
            Page::Drive => drive_page(window, &session.textures, &fills, next, last, place),
            Page::Backup => continue,
        };
        built.borrow_mut().push(shown);
    }
    let Some(first) = built.borrow().first().cloned() else {
        OPEN.set(false);
        return;
    };
    navigation.add(&first);
    // Closing counts as done: every page shown is seen, with what was chosen.
    let shown_pages = pages.clone();
    dialog.connect_closed(move |_| {
        OPEN.set(false);
        let settings = settings::shared();
        let seen = settings.get(SEEN_KEY).unwrap_or_default();
        settings.set(SEEN_KEY, Some(&core::seen_with(&seen, &shown_pages)));
    });
    dialog.present(Some(window));
    // The pictures, from the person's own newest photos.
    let client = session.connection.client.clone();
    crate::tasks::run(
        async move {
            let scope = TimelineScope::LibraryStacked;
            let sections = library::sections(&client, &Source::Timeline(scope.clone())).await?;
            let mut newest = Newest::default();
            // Enough months for the pictures' photos, of a library whose newest months hold few.
            for month in sections.iter().filter(|section| section.count > 0).filter_map(|section| section.month).take(12) {
                let tiles = library::month_with(&client, &scope, &TimelineOptions::default(), month).await?;
                newest.months.push((month, tiles));
                if newest.months.len() >= 2 && newest.photos().len() >= 11 {
                    break;
                }
            }
            Ok::<_, verso_desktop::errors::Failure>(newest)
        },
        move |outcome| {
            let newest = outcome.unwrap_or_default();
            for fill in fills.borrow().iter() {
                fill(&newest);
            }
        },
    );
}

/// A page of the welcome: its title, one line, what it shows, and at its foot its buttons and a dot for each page,
/// this one's filled (`place`: its index, and how many pages there are). Back is in the header, as GNOME's dialogs
/// have it.
fn page(title: &str, line: &str, content: &impl IsA<gtk::Widget>, buttons: &[gtk::Widget], place: (usize, usize)) -> adw::NavigationPage {
    let heading = gtk::Label::builder().label(title).wrap(true).justify(gtk::Justification::Center).css_classes(["title-1"]).build();
    let said = gtk::Label::builder().label(line).wrap(true).justify(gtk::Justification::Center).max_width_chars(52).css_classes(["dim-label"]).build();
    let column = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(12).valign(gtk::Align::Center).margin_start(24).margin_end(24).margin_top(6).margin_bottom(12).build();
    column.append(&heading);
    column.append(&said);
    content.set_margin_top(12);
    column.append(content);
    let scrolled = gtk::ScrolledWindow::builder().hscrollbar_policy(gtk::PolicyType::Never).propagate_natural_height(true).vexpand(true).child(&column).build();
    let foot = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(12).halign(gtk::Align::Center).margin_top(12).margin_bottom(24).build();
    for button in buttons {
        foot.append(button);
    }
    let (index, count) = place;
    if count > 1 {
        let dots = gtk::Box::builder().spacing(8).halign(gtk::Align::Center).build();
        for dot in 0..count {
            let shown = gtk::Box::builder().width_request(7).height_request(7).valign(gtk::Align::Center).css_classes(["verso-welcome-dot"]).build();
            if dot == index {
                shown.add_css_class("current");
            }
            dots.append(&shown);
        }
        // Translators: What a screen reader says for the row of dots under a page of the welcome dialog. {page} is
        // this page's number, {count} how many pages there are, as "Page 2 of 3".
        let label = tr("Page {page} of {count}").replace("{page}", &(index + 1).to_string()).replace("{count}", &count.to_string());
        dots.update_property(&[gtk::accessible::Property::Label(&label)]);
        foot.append(&dots);
    }
    let toolbar = adw::ToolbarView::new();
    toolbar.add_top_bar(&adw::HeaderBar::builder().show_title(false).build());
    toolbar.set_content(Some(&scrolled));
    toolbar.add_bottom_bar(&foot);
    adw::NavigationPage::builder().title(title).child(&toolbar).build()
}

/// Continue, or Done on the last page.
fn continue_button(last: bool, next: Rc<dyn Fn()>) -> gtk::Button {
    let label = if last {
        tr("Done")
    } else {
        // Translators: The button at the foot of a page of the welcome dialog that goes on to the next page.
        tr("Continue")
    };
    let button = gtk::Button::builder().label(label).css_classes(["pill", "suggested-action"]).width_request(200).build();
    button.connect_clicked(move |_| next());
    button
}

// --- Your Library ---

/// Like Apple Photos or like Immich: a picture of each, from the person's own newest photos, as it lays them out.
fn look_page(window: &Window, textures: &Rc<Textures>, fills: &Rc<RefCell<Vec<Fill>>>, next: Rc<dyn Fn()>, last: bool, place: (usize, usize)) -> adw::NavigationPage {
    let settings = settings::shared();
    // A device whose grid has settings of its own has the look they make chosen, or none for a mix of the two, and
    // Continue keeps them; a new device has none chosen, and Continue waits for a choice.
    let has_settings = [NEWEST_END_KEY, MONTH_HEADINGS_KEY, crate::grid::SQUARES].iter().any(|key| settings.get(key).is_some());
    let current = GridLook { newest_end: crate::grid::newest_end(), month_headings: crate::grid::month_headings_shown(), squares: Some(crate::grid::squares_shown()) };
    let chosen = has_settings.then(|| Look::of(current)).flatten();
    let proceed = continue_button(last, next);
    proceed.set_sensitive(has_settings);
    // Under the choices, while none is: on a new device, that one is needed; on one whose settings are a mix, that it
    // is kept.
    let note = gtk::Label::builder()
        .label(if has_settings {
            // Translators: A note under the two looks to choose from on the welcome dialog's page "How Should Your
            // Library Look?", when this computer's grid settings are a mix of the two.
            tr("Your own mix is kept unless you choose one.")
        } else {
            // Translators: A note under the two looks to choose from on the welcome dialog's page "How Should Your
            // Library Look?": Continue waits until one is chosen.
            tr("Choose one to go on.")
        })
        .wrap(true)
        .visible(chosen.is_none())
        .css_classes(["caption", "dim-label"])
        .build();
    let choices = gtk::Box::builder().spacing(18).homogeneous(true).halign(gtk::Align::Center).build();
    let mut group: Option<gtk::ToggleButton> = None;
    for look in Look::ALL {
        let (name, line) = match look {
            Look::Photos => (
                // Translators: The name of a look to choose on the welcome dialog's page "How Should Your Library
                // Look?", under a picture of it: the library laid out as Apple's Photos app does.
                tr("Like Apple Photos"),
                // Translators: The line under "Like Apple Photos" on the welcome dialog: the newest photos come last,
                // in one grid without month headings.
                tr("Newest at the bottom, one grid"),
            ),
            Look::Immich => (
                // Translators: The name of a look to choose on the welcome dialog's page "How Should Your Library
                // Look?", under a picture of it: the library laid out as Immich's web page does.
                tr("Like Immich"),
                // Translators: The line under "Like Immich" on the welcome dialog: the newest photos come first,
                // under a heading for each month.
                tr("Newest at the top, by month"),
            ),
        };
        let picture = gtk::Box::builder().halign(gtk::Align::Center).build();
        picture.append(&look_picture(look, &Newest::default(), textures));
        let filled = picture.downgrade();
        let textures = textures.clone();
        fills.borrow_mut().push(Box::new(move |newest| {
            if let Some(picture) = filled.upgrade() {
                while let Some(child) = picture.first_child() {
                    picture.remove(&child);
                }
                picture.append(&look_picture(look, newest, &textures));
            }
        }));
        let content = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(6).build();
        content.append(&picture);
        content.append(&gtk::Label::builder().label(name).margin_top(6).css_classes(["verso-welcome-choice-name"]).build());
        content.append(&gtk::Label::builder().label(line).wrap(true).justify(gtk::Justification::Center).css_classes(["caption", "dim-label"]).build());
        let toggle = gtk::ToggleButton::builder().child(&content).active(chosen == Some(look)).css_classes(["verso-welcome-choice"]).build();
        toggle.update_property(&[gtk::accessible::Property::Label(name)]);
        toggle.set_group(group.as_ref());
        group.get_or_insert(toggle.clone());
        let (weak_window, weak_proceed, weak_note) = (window.downgrade(), proceed.downgrade(), note.downgrade());
        toggle.connect_toggled(move |toggle| {
            if !toggle.is_active() {
                return;
            }
            if let Some(window) = weak_window.upgrade() {
                apply(&window, look);
            }
            if let Some(proceed) = weak_proceed.upgrade() {
                proceed.set_sensitive(true);
            }
            if let Some(note) = weak_note.upgrade() {
                note.set_visible(false);
            }
        });
        choices.append(&toggle);
    }
    let column = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(18).build();
    column.append(&choices);
    column.append(&note);
    page(
        // Translators: The heading of the welcome dialog's page that offers two layouts of the photo grid.
        tr("How Should Your Library Look?"),
        // Translators: The line under "How Should Your Library Look?". "View Options" names a menu in the window.
        tr("Choose the way you know. View Options changes each part of it later."),
        &column,
        &[proceed.upcast()],
        place,
    )
}

/// Set the grid's settings a look makes, through the window's switches, so every grid and View Options follow.
fn apply(window: &Window, look: Look) {
    let chosen = look.settings(true);
    window.change_action_state("squares", &chosen.squares.unwrap_or(true).to_variant());
    window.change_action_state("month-headings", &chosen.month_headings.to_variant());
    window.change_action_state("newest-end", &chosen.newest_end.code().to_variant());
}

/// A photo's tile in a picture, at its size whatever the thumbnail's, its thumbnail once read.
fn tile(photo: Option<&Tile>, width: i32, height: i32, textures: &Rc<Textures>) -> gtk::Widget {
    let picture = gtk::Picture::builder().content_fit(gtk::ContentFit::Cover).can_shrink(true).build();
    let frame = crate::collections::SquareFrame::sized(width.max(1), height.max(1), &picture);
    frame.set_overflow(gtk::Overflow::Hidden);
    frame.add_css_class("verso-welcome-tile");
    if let Some(photo) = photo {
        if let Some(placeholder) = photo.thumbhash.as_deref().and_then(|hash| textures.placeholder(hash)) {
            picture.set_paintable(Some(&placeholder));
        }
        let weak = picture.downgrade();
        textures.get(ImageKind::Thumbnail, &photo.id, photo.thumbhash.as_deref(), move |texture| {
            if let (Some(picture), Some(texture)) = (weak.upgrade(), texture) {
                picture.set_paintable(Some(&texture));
            }
        });
    }
    frame.upcast()
}

/// A row of tiles: each photo at its width, all at one height.
fn tile_row(photos: &[Option<&Tile>], widths: &[u32], height: u32, textures: &Rc<Textures>) -> gtk::Box {
    let row = gtk::Box::builder().spacing(GAP).halign(gtk::Align::Start).build();
    for (photo, width) in photos.iter().zip(widths) {
        row.append(&tile(*photo, *width as i32, height as i32, textures));
    }
    row
}

/// The newest row, ringed in the accent colour.
fn ringed(row: &gtk::Box) -> gtk::Box {
    let ring = gtk::Box::builder().halign(gtk::Align::Start).css_classes(["verso-welcome-newest"]).build();
    ring.append(row);
    ring
}

/// The look's little grid, from the newest photos (grey tiles until they are read).
fn look_picture(look: Look, newest: &Newest, textures: &Rc<Textures>) -> gtk::Widget {
    match look {
        Look::Photos => photos_picture(newest, textures),
        Look::Immich => immich_picture(newest, textures),
    }
}

/// Photos': squares in one grid, the oldest at the top and the newest row at the bottom, the days at the top left.
fn photos_picture(newest: &Newest, textures: &Rc<Textures>) -> gtk::Widget {
    const COLUMNS: usize = 4;
    const SHOWN: usize = 11;
    let side = ((PICTURE_WIDTH - GAP * (COLUMNS as i32 - 1)) / COLUMNS as i32) as u32;
    let mut photos: Vec<Option<Tile>> = newest.photos().into_iter().take(SHOWN).map(Some).collect();
    photos.resize(SHOWN, None);
    photos.reverse();
    let grid = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(GAP).build();
    let rows: Vec<&[Option<Tile>]> = photos.chunks(COLUMNS).collect();
    for (index, chunk) in rows.iter().enumerate() {
        let shown: Vec<Option<&Tile>> = chunk.iter().map(Option::as_ref).collect();
        let row = tile_row(&shown, &vec![side; shown.len()], side, textures);
        grid.append(&if index + 1 == rows.len() { ringed(&row) } else { row });
    }
    let overlay = gtk::Overlay::builder().child(&grid).width_request(PICTURE_WIDTH).build();
    let days = photos.iter().flatten().map(|photo| photo.taken.date()).fold(None, |range: Option<(chrono::NaiveDate, chrono::NaiveDate)>, day| {
        Some(range.map_or((day, day), |(first, last)| (first.min(day), last.max(day))))
    });
    if let Some((first, last)) = days {
        let label = gtk::Label::builder().label(text::days(first, last)).xalign(0.0).ellipsize(gtk::pango::EllipsizeMode::End).css_classes(["verso-welcome-days"]).build();
        let fade = gtk::Box::builder().valign(gtk::Align::Start).css_classes(["verso-welcome-fade"]).build();
        fade.append(&label);
        overlay.add_overlay(&fade);
    }
    overlay.upcast()
}

/// Immich's: rows fitted to the photos, the newest row at the top under its month's heading, the rest of that month in a
/// row left partly filled, then the month before under its own heading.
fn immich_picture(newest: &Newest, textures: &Rc<Textures>) -> gtk::Widget {
    const HEIGHT: u32 = 46;
    let column = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(GAP).width_request(PICTURE_WIDTH).build();
    let fallback = |count: usize| -> Vec<Option<Tile>> { vec![None; count] };
    let mut months: Vec<(Option<YearMonth>, Vec<Option<Tile>>)> = newest.months.iter().map(|(month, tiles)| (Some(*month), tiles.iter().cloned().map(Some).collect())).collect();
    if months.is_empty() {
        months = vec![(None, fallback(5)), (None, fallback(3))];
    }
    for (index, (month, photos)) in months.iter().take(2).enumerate() {
        let heading = gtk::Label::builder().label(month.map(text::month_title).unwrap_or_default()).xalign(0.0).css_classes(["verso-welcome-month"]).build();
        if index > 0 {
            heading.set_margin_top(4);
        }
        column.append(&heading);
        let ratios: Vec<f64> = photos.iter().map(|photo| photo.as_ref().map_or(1.33, |photo| photo.ratio)).collect();
        let (first, rest) = photos.split_at(photos.len().min(3));
        // The month's first row fills the width, or is left partly filled where the month ends in it; so is the
        // newest month's next row.
        let fitted = layout::justified_between(&ratios[..first.len()], PICTURE_WIDTH as u32, HEIGHT, GAP as u32, rest.is_empty());
        for row in fitted.iter().take(1) {
            let shown: Vec<Option<&Tile>> = first.iter().map(Option::as_ref).collect();
            let built = tile_row(&shown, &row.widths, row.height.min(HEIGHT * 3 / 2), textures);
            column.append(&if index == 0 { ringed(&built) } else { built });
        }
        if index == 0 && !rest.is_empty() {
            let shown: Vec<Option<&Tile>> = rest.iter().take(2).map(Option::as_ref).collect();
            let widths: Vec<u32> = ratios[first.len()..first.len() + shown.len()].iter().map(|ratio| (ratio.clamp(0.5, 3.0) * f64::from(HEIGHT)).round() as u32).collect();
            column.append(&tile_row(&shown, &widths, HEIGHT, textures));
        }
    }
    column.upcast()
}

// --- More in Your Library ---

/// Folders and Tags, Immich's own settings for the account, where the server has them and the sign-in may change them;
/// and Smart Albums, Verso's own.
fn more_page(window: &Window, next: Rc<dyn Fn()>, last: bool, place: (usize, usize)) -> adw::NavigationPage {
    let group = adw::PreferencesGroup::new();
    let smart = switch_row(
        "emblem-system-symbolic",
        tr("Smart Albums"),
        // Translators: The subtitle of the Smart Albums switch on the welcome dialog's page "More in Your Library".
        tr("Searches kept as albums, which fill themselves. They are kept on this computer, so Immich's own apps don't show them."),
    );
    smart.set_active(verso_desktop::preferences::smart_albums_on());
    let weak_window = window.downgrade();
    smart.connect_active_notify(move |row| {
        if let Err(message) = verso_desktop::preferences::change("smart_albums.enabled", if row.is_active() { "true" } else { "false" }) {
            if let Some(window) = weak_window.upgrade() {
                window.toast(&message);
            }
        }
    });
    group.add(&smart);
    if let Some(session) = window.session() {
        let (client, with_api_key) = (session.connection.client.clone(), session.connection.with_api_key);
        let (weak_window, weak_group, weak_smart) = (window.downgrade(), group.downgrade(), smart.downgrade());
        crate::tasks::run(
            async move {
                let raw = client.preferences().await.map(|preferences| preferences.raw).ok()?;
                // A key may change them only with the permission to.
                let may_change = !with_api_key || client.api_key_permissions().await.is_ok_and(|permissions| permissions.iter().any(|permission| permission == "all" || permission == "userPreference.update"));
                may_change.then_some(raw)
            },
            move |raw| {
                let (Some(window), Some(group), Some(smart), Some(raw)) = (weak_window.upgrade(), weak_group.upgrade(), weak_smart.upgrade(), raw) else { return };
                // Above Smart Albums, in the order Preferences has them.
                group.remove(&smart);
                for (icon, title, line, path) in [
                    (
                        "folder-symbolic",
                        tr("Folders"),
                        // Translators: The subtitle of the Folders switch on the welcome dialog's page "More in Your
                        // Library": a page of the library by the server's folders. It is an Immich account setting.
                        tr("Your photos by the folders your server keeps them in. Changed in Immich too, for all its apps."),
                        &["folders", "enabled"],
                    ),
                    (
                        "verso-tag-symbolic",
                        // Translators: Tags: Immich's labels put on photos. The title of a switch on the welcome
                        // dialog, of the page that lists them, of a group in a photo's details and of a submenu.
                        tr("Tags"),
                        // Translators: The subtitle of the Tags switch on the welcome dialog's page "More in Your
                        // Library". It is an Immich account setting.
                        tr("Your tags as a page of their own, and a tag on each photo that has one. Changed in Immich too, for all its apps."),
                        &["tags", "enabled"],
                    ),
                ] {
                    let Some(on) = account_preferences::value(&raw, path).and_then(Value::as_bool) else { continue };
                    let row = switch_row(icon, title, line);
                    row.set_active(on);
                    let (weak_window, pending) = (window.downgrade(), Rc::new(RefCell::new(None)));
                    let tags = path[0] == "tags";
                    row.connect_active_notify(move |row| {
                        let Some(window) = weak_window.upgrade() else { return };
                        crate::account_settings::save_later(&window, path, Value::Bool(row.is_active()), &pending);
                        // Tags also shows the mark on photos with tags (Show Tags on Photos).
                        if tags {
                            match verso_desktop::preferences::change("grid.tags", if row.is_active() { "true" } else { "false" }) {
                                Ok(_) => window.gather_tag_marks(),
                                Err(message) => window.toast(&message),
                            }
                        }
                    });
                    group.add(&row);
                }
                group.add(&smart);
            },
        );
    }
    page(
        // Translators: The heading of the welcome dialog's page with switches for more parts of the library (Folders,
        // Tags, Smart Albums).
        tr("More in Your Library"),
        // Translators: The line under "More in Your Library" on the welcome dialog.
        tr("Turn on what you would like to see. Preferences has each of these too."),
        &group,
        &[continue_button(last, next).upcast()],
        place,
    )
}

/// A row with a symbol, a name, a line and a switch.
fn switch_row(icon: &str, title: &str, line: &str) -> adw::SwitchRow {
    let row = adw::SwitchRow::builder().title(title).subtitle(line).build();
    row.add_prefix(&gtk::Image::from_icon_name(icon));
    row
}

// --- Verso Drive ---

/// Verso Drive: a Files window drawn with the library in it, Turn On Verso Drive and Not Now; while it is on, it says
/// so.
fn drive_page(window: &Window, textures: &Rc<Textures>, fills: &Rc<RefCell<Vec<Fill>>>, next: Rc<dyn Fn()>, last: bool, place: (usize, usize)) -> adw::NavigationPage {
    let picture = gtk::Box::builder().halign(gtk::Align::Center).build();
    picture.append(&files_window(&Newest::default(), textures));
    let (filled, shown_textures) = (picture.downgrade(), textures.clone());
    fills.borrow_mut().push(Box::new(move |newest| {
        if let Some(picture) = filled.upgrade() {
            while let Some(child) = picture.first_child() {
                picture.remove(&child);
            }
            picture.append(&files_window(newest, &shown_textures));
        }
    }));
    // Translators: A line on the welcome dialog's Verso Drive page, once the drive is switched on.
    let state = gtk::Label::builder().label(tr("Verso Drive is on")).wrap(true).justify(gtk::Justification::Center).css_classes(["heading"]).build();
    // Translators: A button on the welcome dialog's Verso Drive page that switches the drive on.
    let turn_on = gtk::Button::builder().label(tr("Turn On Verso Drive")).css_classes(["pill", "suggested-action"]).width_request(200).build();
    // Translators: A button on the welcome dialog's Verso Drive page that leaves the drive off and goes on.
    let not_now = gtk::Button::builder().label(tr("Not Now")).css_classes(["pill"]).width_request(200).build();
    let done = continue_button(last, next.clone());
    let show = {
        let (state, turn_on, not_now, done) = (state.downgrade(), turn_on.downgrade(), not_now.downgrade(), done.downgrade());
        move |on: bool| {
            let (Some(state), Some(turn_on), Some(not_now), Some(done)) = (state.upgrade(), turn_on.upgrade(), not_now.upgrade(), done.upgrade()) else { return };
            state.set_visible(on);
            turn_on.set_visible(!on);
            not_now.set_visible(!on);
            done.set_visible(on);
        }
    };
    show(crate::drive_on());
    let weak_window = window.downgrade();
    turn_on.connect_clicked(move |button| {
        button.set_sensitive(false);
        let (weak_window, weak_button, show) = (weak_window.clone(), button.downgrade(), show.clone());
        // As Preferences' switch: `mount.enabled`, and the service restarted, which mounts it.
        crate::tasks::run(async { verso_desktop::session::set_drive(true).await }, move |outcome| {
            if let Some(button) = weak_button.upgrade() {
                button.set_sensitive(true);
            }
            if let (Err(message), Some(window)) = (&outcome, weak_window.upgrade()) {
                window.toast(message);
            }
            show(crate::drive_on());
        });
    });
    not_now.connect_clicked(move |_| next());
    let column = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(18).build();
    column.append(&picture);
    column.append(&state);
    page(
        tr("Verso Drive"),
        // Translators: The line under the heading of the welcome dialog's Verso Drive page. "Files" is the desktop's
        // file manager; "Upload" is the drive's folder of that name, which keeps its English name.
        tr("Your library as a drive in Files: open photos in any app, and copy photos into its Upload folder to add them to Immich."),
        &column,
        &[turn_on.upcast(), not_now.upcast(), done.upcast()],
        place,
    )
}

/// A Files window, drawn: Verso Drive in its sidebar, and the newest photos' month folder open in it, its path in the
/// header and the photos as files named as the drive names them (SPEC.md, "Names").
fn files_window(newest: &Newest, textures: &Rc<Textures>) -> gtk::Widget {
    let drive = verso_desktop::preferences::drive_name();
    // The newest month's folder, holding that month's photos alone.
    let photos: Vec<Tile> = newest.months.first().map(|(_, tiles)| tiles.clone()).unwrap_or_default();
    let taken = photos.first().map_or_else(|| chrono::Local::now().naive_local(), |photo| photo.taken);
    let year = verso_core::layout::year_folder_name(chrono::Datelike::year(&taken));
    let month = verso_core::layout::month_folder_name(chrono::Datelike::month(&taken)).unwrap_or_default();
    let frame = gtk::Box::builder().orientation(gtk::Orientation::Vertical).width_request(520).overflow(gtk::Overflow::Hidden).css_classes(["verso-files-window"]).build();
    let header = gtk::Box::builder().spacing(10).css_classes(["verso-files-header"]).build();
    let arrows = gtk::Box::builder().spacing(6).margin_start(10).valign(gtk::Align::Center).build();
    for icon in ["go-previous-symbolic", "go-next-symbolic"] {
        arrows.append(&gtk::Image::builder().icon_name(icon).css_classes(["dim-label"]).build());
    }
    header.append(&arrows);
    let path = [drive.to_owned(), tr("Photos").to_owned(), year, month].join(" › ");
    header.append(&gtk::Label::builder().label(path).hexpand(true).xalign(0.0).ellipsize(gtk::pango::EllipsizeMode::Start).valign(gtk::Align::Center).css_classes(["verso-files-path"]).build());
    frame.append(&header);
    let body = gtk::Box::builder().build();
    let sidebar = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(2).width_request(132).css_classes(["verso-files-sidebar"]).build();
    for (icon, name, selected) in [
        // Translators: A place in the sidebar of a drawn picture of the Files app on the welcome dialog: the home
        // folder, named as Files names it.
        ("user-home-symbolic", tr("Home"), false),
        ("folder-pictures-symbolic", tr("Pictures"), false),
        // Translators: A place in the sidebar of a drawn picture of the Files app on the welcome dialog: the Downloads
        // folder, named as Files names it.
        ("folder-download-symbolic", tr_in("folder", "Downloads"), false),
        (DRIVE_MARK, drive, true),
    ] {
        let row = gtk::Box::builder().spacing(8).css_classes(["verso-files-row"]).build();
        if selected {
            row.add_css_class("selected");
        }
        row.append(&gtk::Image::from_icon_name(icon));
        row.append(&gtk::Label::builder().label(name).xalign(0.0).ellipsize(gtk::pango::EllipsizeMode::End).build());
        sidebar.append(&row);
    }
    body.append(&sidebar);
    let items = gtk::FlowBox::builder().selection_mode(gtk::SelectionMode::None).min_children_per_line(4).max_children_per_line(4).homogeneous(true).row_spacing(12).column_spacing(6).hexpand(true).valign(gtk::Align::Start).margin_top(14).margin_bottom(14).margin_start(8).margin_end(8).can_target(false).build();
    // Oldest first, as Files sorts the drive's names.
    let mut shown: Vec<Option<&Tile>> = photos.iter().take(8).map(Some).collect();
    if shown.is_empty() {
        shown.resize(4, None);
    }
    shown.reverse();
    for photo in shown {
        let name = photo.map(|photo| format!("{}.{}", photo.taken.format("%Y-%m-%d %H.%M.%S"), if photo.is_video { "mp4" } else { "jpg" })).unwrap_or_default();
        let picture = tile(photo, 64, 48, textures);
        picture.set_halign(gtk::Align::Center);
        let column = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(4).build();
        column.append(&picture);
        column.append(&gtk::Label::builder().label(name).wrap(true).wrap_mode(gtk::pango::WrapMode::WordChar).justify(gtk::Justification::Center).lines(2).ellipsize(gtk::pango::EllipsizeMode::End).max_width_chars(10).css_classes(["caption"]).build());
        items.append(&column);
    }
    body.append(&items);
    frame.append(&body);
    frame.upcast()
}
