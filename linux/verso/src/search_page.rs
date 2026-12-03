//! Search, as the Mac gallery has it: words looked for in what photos show, file names, descriptions or the text in
//! photos; filters (people, place, camera, dates, media type, not in an album, archived, favorites, rating) set in a
//! sheet and shown as chips; the results' order; recent searches; and, with nothing to search for, a landing page
//! with quick filters, the recent searches and the places in the library (`verso_desktop::search`). The server's
//! folders whose names hold the words typed show under Folders: the first five in a bar under the header while words
//! are typed and not yet searched for, the first twelve as cards above a search's results (`folders_page`). With smart
//! albums
//! on (Preferences, General), Save as Smart Album keeps the search under a name; the same filters dialog edits a smart
//! album's rules (`filters_dialog`).

use std::cell::{Cell, RefCell};
use std::rc::Rc;

use adw::prelude::*;
use chrono::{Datelike, NaiveDate};
use gtk::{gio, glib};
use immich_api::{SuggestionKind, SuggestionQuery};
use verso_core::grid_options::MediaType;
use verso_core::smart_albums::Refused;
use verso_desktop::images::Kind as ImageKind;
use verso_desktop::library::{Source, Tile};
use verso_desktop::search::{self, Filters, Mode, Order, Words};
use verso_desktop::settings;
use verso_linux::i18n::{to_translate, tr, tr_in, tr_n};

use crate::collections::card;
use crate::folders_page::{self, CardRow, SEARCH_CARDS, SEARCH_SUGGESTIONS};
use crate::grid::Grid;
use crate::pages::{self, Kind};
use crate::window::Window;

/// Where the words are looked for: the menu at the start of Search's header, and the Look In row of a smart album.
const MODES: [(Mode, &str); 4] = [
    // Translators: A choice of where Search looks for the words typed (the menu at the start of Search's header, and a
    // smart album's Look In row): in what the photos show, found by the server's machine learning.
    (Mode::Context, to_translate("What Photos Show")),
    // Translators: A choice of where Search looks for the words typed: in the photos' file names.
    (Mode::FileName, to_translate("File Name")),
    // Translators: A choice of where Search looks for the words typed (in the photos' descriptions); also the title of
    // the description field in the editors of a shared link, an album and a photo's details.
    (Mode::Description, to_translate("Description")),
    // Translators: A choice of where Search looks for the words typed: in the text that shows in the photos (signs,
    // documents), read by the server.
    (Mode::Text, to_translate("Text in Photos")),
];

/// A smart album's orders: newest first unless its rule says otherwise.
const ORDERS: [(Order, &str); 3] = [
    (Order::NewestFirst, to_translate("Newest First")),
    (Order::OldestFirst, to_translate("Oldest First")),
    // Translators: An order for Search's results, in its Order menu and a smart album's Order row: as the server
    // finds them (best matches first for what photos show, else newest first).
    (Order::Default, to_translate("Default Order")),
];

/// Where smart albums are kept, said where one is made.
// Translators: The note where a smart album is made or edited (under the name asked for by Save as Smart Album, and at
// the foot of the smart album's filters dialog).
pub const KEPT_HERE: &str = to_translate("Smart albums are kept on this computer, not on your Immich server, so Immich's own apps don't show them.");

/// What `filters_dialog` does with the filters chosen, and with a smart album's rule; true closes the dialog.
pub type Apply = Rc<dyn Fn(Filters, Option<SmartRule>) -> bool>;

/// A smart album's rule beyond its filters, as the filters dialog edits it: the album's id (none for a new one), its
/// name, its words with where they are looked for, and its order.
#[derive(Debug, Clone)]
pub struct SmartRule {
    pub id: Option<String>,
    pub name: String,
    pub mode: Mode,
    pub text: String,
    pub order: Order,
}

/// The rows above a smart album's filters.
#[derive(Clone)]
struct SmartRows {
    name: adw::EntryRow,
    text: adw::EntryRow,
    mode: gtk::DropDown,
    order: gtk::DropDown,
}

impl SmartRows {
    /// The rule as the rows have it now, for the album of `rule`.
    fn read(&self, rule: &SmartRule) -> SmartRule {
        SmartRule {
            id: rule.id.clone(),
            name: self.name.text().trim().to_owned(),
            mode: MODES.get(self.mode.selected() as usize).map_or(Mode::Context, |(mode, _)| *mode),
            text: self.text.text().trim().to_owned(),
            order: ORDERS.get(self.order.selected() as usize).map_or(Order::NewestFirst, |(order, _)| *order),
        }
    }
}

/// A smart album's name, words, where they are looked for and order, first on the filters dialog's page.
fn smart_rule_rows(page: &adw::PreferencesPage, rule: &SmartRule) -> SmartRows {
    // Translators: The heading of the first group in a smart album's filters dialog, over its name, words and order.
    let group = adw::PreferencesGroup::builder().title(tr("Smart Album")).build();
    let name = adw::EntryRow::builder().title(tr("Name")).text(&rule.name).build();
    // Translators: A field's title in a smart album's filters dialog: the words its search looks for.
    let text = adw::EntryRow::builder().title(tr("Words to Look For")).text(&rule.text).build();
    let mode = gtk::DropDown::from_strings(&MODES.iter().map(|(_, title)| tr(title)).collect::<Vec<_>>());
    mode.set_selected(MODES.iter().position(|(known, _)| *known == rule.mode).unwrap_or(0) as u32);
    mode.set_valign(gtk::Align::Center);
    // Translators: A row's title, with a menu of where to look: in a smart album's filters dialog (where its words are
    // looked for: What Photos Show, File Name...), and in Find Similar Photos (the selected photos or a date range).
    let mode_row = adw::ActionRow::builder().title(tr("Look In")).build();
    mode_row.add_suffix(&mode);
    let order = gtk::DropDown::from_strings(&ORDERS.iter().map(|(_, title)| tr(title)).collect::<Vec<_>>());
    order.set_selected(ORDERS.iter().position(|(known, _)| *known == rule.order).unwrap_or(0) as u32);
    order.set_valign(gtk::Align::Center);
    let order_row = adw::ActionRow::builder().title(tr("Order")).build();
    order_row.add_suffix(&order);
    group.add(&name);
    group.add(&text);
    group.add(&mode_row);
    group.add(&order_row);
    page.add(&group);
    SmartRows { name, text, mode, order }
}

/// Why a smart album was not saved, as a toast says it.
pub fn refused(why: Refused) -> &'static str {
    match why {
        // Translators: A toast when a smart album is saved without a name.
        Refused::NoName => tr("Give the smart album a name"),
        // Translators: A toast when a smart album is saved with neither words nor a filter.
        Refused::NothingToLookFor => tr("A smart album needs words or a filter to look for"),
        // Translators: A toast when a smart album being saved was deleted meanwhile.
        Refused::Unknown => tr("The smart album is gone"),
    }
}

/// The key the window keeps an account's searches and smart albums under: its folder's name in the cache, one per
/// server and account (`Connection::account_key`).
pub fn account_key(session: &crate::window::Session) -> String {
    session.connection.cache_directory().file_name().map(|name| name.to_string_lossy().into_owned()).unwrap_or_default()
}

struct SearchPage {
    window: glib::WeakRef<Window>,
    account: String,
    entry: gtk::SearchEntry,
    modes: gtk::DropDown,
    order: Cell<Order>,
    filters: RefCell<Filters>,
    grid: Grid,
    stack: gtk::Stack,
    chips: gtk::FlowBox,
    chips_bar: gtk::Revealer,
    recent_box: gtk::FlowBox,
    recent_group: gtk::Box,
    recent_menu: gio::Menu,
    note: gtk::Label,
    /// Save as Smart Album, shown while there is a search and smart albums are on.
    save: gtk::Button,
    /// The folders whose names hold the words typed: under the header while typing, and above the results.
    folder_bar: gtk::Box,
    folder_pills: gtk::FlowBox,
    folder_strip: gtk::Box,
    folder_row: CardRow,
    /// The words last searched for, which the folders above the results are for.
    searched: RefCell<String>,
}

pub fn search_page(window: &Window) -> adw::NavigationPage {
    let Some(session) = window.session() else { return pages::message_page(tr("Search"), tr("Search"), "", "system-search-symbolic") };
    let account = account_key(&session);
    // Translators: The placeholder in Search's search field, in the middle of its header.
    let entry = gtk::SearchEntry::builder().placeholder_text(tr("Search your library")).hexpand(true).build();
    let modes = gtk::DropDown::from_strings(&MODES.iter().map(|(_, title)| tr(title)).collect::<Vec<_>>());
    // Translators: The tooltip of the menu at the start of Search's header that chooses where the words are looked for.
    modes.set_tooltip_text(Some(tr("Search In")));
    let filters_button = gtk::Button::builder()
        // Translators: The button in Search's header that opens the filters dialog (people, place, camera, dates...).
        .label(tr("Filters"))
        // Translators: The tooltip of Search's Filters button, and the title of the dialog it opens.
        .tooltip_text(tr("Search Filters"))
        .build();
    let order_menu = gio::Menu::new();
    for (label, target) in [(tr("Default Order"), "default"), (tr("Newest First"), "newest"), (tr("Oldest First"), "oldest")] {
        order_menu.append(Some(label), Some(&format!("search.order::{target}")));
    }
    let order_button = gtk::MenuButton::builder().icon_name("view-sort-descending-symbolic").tooltip_text(tr("Order")).menu_model(&order_menu).build();
    let recent_menu = gio::Menu::new();
    // Translators: The tooltip of the menu button in Search's header that lists the recent searches, and the heading
    // over them on Search's landing page.
    let recent_button = gtk::MenuButton::builder().icon_name("document-open-recent-symbolic").tooltip_text(tr("Recent Searches")).menu_model(&recent_menu).build();
    let clamp = adw::Clamp::builder().maximum_size(560).child(&entry).build();
    let header = adw::HeaderBar::builder().title_widget(&clamp).build();
    header.pack_start(&modes);
    header.pack_end(&recent_button);
    header.pack_end(&order_button);
    header.pack_end(&filters_button);
    // Translators: The tooltip of a button in Search's header that keeps the search shown as a smart album, under a name
    // asked for next.
    let save = gtk::Button::builder().icon_name(crate::albums_page::SMART_ICON).tooltip_text(tr("Save as Smart Album…")).visible(false).build();
    header.pack_end(&save);

    let chips = gtk::FlowBox::builder().selection_mode(gtk::SelectionMode::None).column_spacing(6).row_spacing(6).max_children_per_line(30).halign(gtk::Align::Start).hexpand(true).build();
    // Translators: A button at the end of the row of filter chips above Search's results, that takes every filter away.
    let clear = gtk::Button::builder().label(tr("Clear Filters")).css_classes(["flat"]).valign(gtk::Align::Center).build();
    let bar = gtk::Box::builder().spacing(6).margin_top(6).margin_bottom(6).margin_start(12).margin_end(12).build();
    bar.append(&chips);
    bar.append(&clear);
    // Hidden too while unrevealed: a revealer without a transition keeps its height.
    let chips_bar = gtk::Revealer::builder().child(&bar).reveal_child(false).visible(false).transition_type(gtk::RevealerTransitionType::None).build();
    // The folders the words typed name, while they are typed: a bar of pills, as the filters' chips.
    let folder_pills = gtk::FlowBox::builder().selection_mode(gtk::SelectionMode::None).column_spacing(6).row_spacing(6).max_children_per_line(SEARCH_SUGGESTIONS as u32).halign(gtk::Align::Start).hexpand(true).build();
    // Hidden rather than unrevealed: a revealer without a transition keeps its height.
    let folder_bar = gtk::Box::builder().spacing(12).margin_top(6).margin_bottom(6).margin_start(12).margin_end(12).visible(false).build();
    folder_bar.append(&gtk::Label::builder().label(tr("Folders")).css_classes(["heading"]).valign(gtk::Align::Center).build());
    folder_bar.append(&folder_pills);
    let note = gtk::Label::builder().css_classes(["dim-label", "caption"]).margin_top(6).margin_start(12).xalign(0.0).visible(false).build();

    let grid = Grid::new(
        session.connection.client.clone(),
        session.textures.clone(),
        session.tag_marks.clone(),
        Source::Tiles { tiles: Vec::new(), by_month: false },
        // Translators: The heading Search shows when a search finds nothing.
        tr("No Results"),
        "system-search-symbolic",
    );
    let (landing, recent_box, recent_group, places_flow, quick) = landing_page();
    let folder_row = CardRow::new();
    let folder_strip = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(6).margin_top(6).visible(false).build();
    folder_strip.append(&gtk::Label::builder().label(tr("Folders")).xalign(0.0).margin_start(12).css_classes(["heading"]).build());
    folder_strip.append(folder_row.widget());
    let results = gtk::Box::builder().orientation(gtk::Orientation::Vertical).build();
    results.append(&folder_strip);
    grid.widget().set_vexpand(true);
    results.append(grid.widget());
    let stack = gtk::Stack::new();
    stack.add_named(&landing, Some("landing"));
    stack.add_named(&results, Some("results"));
    let content = gtk::Box::builder().orientation(gtk::Orientation::Vertical).build();
    content.append(&folder_bar);
    content.append(&chips_bar);
    content.append(&note);
    content.append(&stack);
    stack.set_vexpand(true);
    let toolbar = adw::ToolbarView::new();
    toolbar.add_top_bar(&header);
    toolbar.set_content(Some(&content));
    let page = adw::NavigationPage::builder().title(tr("Search")).child(&toolbar).build();

    let state = Rc::new(SearchPage {
        window: window.downgrade(),
        account,
        entry: entry.clone(),
        modes: modes.clone(),
        order: Cell::new(Order::Default),
        filters: RefCell::default(),
        grid: grid.clone(),
        stack,
        chips,
        chips_bar,
        recent_box,
        recent_group,
        recent_menu,
        note,
        save: save.clone(),
        folder_bar,
        folder_pills,
        folder_strip,
        folder_row,
        searched: RefCell::default(),
    });

    let weak_window = window.downgrade();
    grid.on_open(move |tiles: Vec<Tile>, index| {
        if let Some(window) = weak_window.upgrade() {
            window.open_viewer(tiles, index, Kind::Plain);
        }
    });
    let weak_window = window.downgrade();
    grid.on_failed(move |message| {
        if let Some(window) = weak_window.upgrade() {
            window.toast(message);
        }
    });

    // Actions: the order, and a recent search made again.
    let group = gio::SimpleActionGroup::new();
    let order = gio::SimpleAction::new_stateful("order", Some(glib::VariantTy::STRING), &"default".to_variant());
    let weak = Rc::downgrade(&state);
    order.connect_change_state(move |action, value| {
        let (Some(state), Some(value)) = (weak.upgrade(), value) else { return };
        action.set_state(value);
        state.order.set(match value.get::<String>().as_deref() {
            Some("newest") => Order::NewestFirst,
            Some("oldest") => Order::OldestFirst,
            _ => Order::Default,
        });
        state.run(false);
    });
    group.add_action(&order);
    let again = gio::SimpleAction::new("again", Some(glib::VariantTy::STRING));
    let weak = Rc::downgrade(&state);
    again.connect_activate(move |_, value| {
        let (Some(state), Some(line)) = (weak.upgrade(), value.and_then(|value| value.get::<String>())) else { return };
        if let Some((mode, text)) = line.split_once('\t') {
            state.search_again(Mode::from_code(mode).unwrap_or_default(), text);
        }
    });
    group.add_action(&again);
    let clear_history = gio::SimpleAction::new("clear-history", None);
    let weak = Rc::downgrade(&state);
    clear_history.connect_activate(move |_, _| {
        if let Some(state) = weak.upgrade() {
            search::clear_recent(settings::shared(), &state.account);
            state.show_recent();
        }
    });
    group.add_action(&clear_history);
    page.insert_action_group("search", Some(&group));

    let weak = Rc::downgrade(&state);
    entry.connect_activate(move |_| {
        if let Some(state) = weak.upgrade() {
            state.run(true);
        }
    });
    let weak = Rc::downgrade(&state);
    entry.connect_search_changed(move |_| {
        if let Some(state) = weak.upgrade() {
            state.suggest_folders();
        }
    });
    let weak = Rc::downgrade(&state);
    modes.connect_selected_notify(move |_| {
        if let Some(state) = weak.upgrade() {
            state.run(false);
        }
    });
    let weak = Rc::downgrade(&state);
    save.connect_clicked(move |_| {
        if let Some(state) = weak.upgrade() {
            state.save_as_smart_album();
        }
    });
    let weak = Rc::downgrade(&state);
    filters_button.connect_clicked(move |_| {
        if let Some(state) = weak.upgrade() {
            state.edit_filters();
        }
    });
    let weak = Rc::downgrade(&state);
    clear.connect_clicked(move |_| {
        if let Some(state) = weak.upgrade() {
            state.filters.replace(Filters::default());
            state.run(false);
        }
    });
    for (button, set) in quick {
        let weak = Rc::downgrade(&state);
        button.connect_clicked(move |_| {
            if let Some(state) = weak.upgrade() {
                set(&mut state.filters.borrow_mut());
                state.run(false);
            }
        });
    }
    state.show_recent();
    state.fill_places(&places_flow);
    window.register_grid(&page, &grid);
    let held = state.clone();
    page.connect_destroy(move |_| {
        let _ = &held;
    });
    // Typing anywhere on the page searches; the field takes the focus once the page is on screen.
    entry.set_key_capture_widget(Some(&page));
    entry.connect_map(|entry| {
        let entry = entry.downgrade();
        glib::idle_add_local_once(move || {
            if let Some(entry) = entry.upgrade() {
                entry.grab_focus();
            }
        });
    });
    page
}

type QuickFilter = (gtk::Button, fn(&mut Filters));

/// The landing page: a heading, quick filters, the recent searches, the places.
fn landing_page() -> (gtk::ScrolledWindow, gtk::FlowBox, gtk::Box, gtk::FlowBox, Vec<QuickFilter>) {
    let column = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(18).margin_top(24).margin_bottom(24).margin_start(24).margin_end(24).build();
    // Translators: The large heading of Search's landing page, shown before anything is searched for.
    column.append(&gtk::Label::builder().label(tr("Search Your Photos")).css_classes(["title-1"]).build());
    column.append(
        &gtk::Label::builder()
            // Translators: The text under the heading of Search's landing page. Translate the example in quotes too.
            .label(tr("Look for what photos show, such as “a dog on a beach” (it needs machine learning on the server), or for file names, descriptions and the text in photos. Filters narrow any search, or search on their own."))
            .wrap(true)
            .justify(gtk::Justification::Center)
            .css_classes(["dim-label"])
            .build(),
    );
    let quick_row = gtk::Box::builder().spacing(12).halign(gtk::Align::Center).build();
    let quick: Vec<QuickFilter> = vec![
        // Translators: A quick filter on Search's start page, and a switch in its filters dialog: only the photos
        // marked as favorites.
        (gtk::Button::builder().label(tr_in("filter", "Favorites")).css_classes(["pill"]).build(), |filters: &mut Filters| filters.favorites = true),
        // Translators: A quick filter on Search's start page, and a choice of its filters dialog's Media Type row:
        // only photos, no videos.
        (gtk::Button::builder().label(tr_in("filter", "Photos")).css_classes(["pill"]).build(), |filters: &mut Filters| filters.media_type = MediaType::Photos),
        (gtk::Button::builder().label(tr("Videos")).css_classes(["pill"]).build(), |filters: &mut Filters| filters.media_type = MediaType::Videos),
    ];
    for (button, _) in &quick {
        quick_row.append(button);
    }
    column.append(&quick_row);
    let recent_group = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(6).build();
    let recent_heading = gtk::Box::builder().spacing(6).build();
    recent_heading.append(&gtk::Label::builder().label(tr("Recent Searches")).xalign(0.0).hexpand(true).css_classes(["heading"]).build());
    // Translators: A button beside the Recent Searches heading on Search's landing page, and the last item of the Recent
    // Searches menu: forgets every recent search.
    recent_heading.append(&gtk::Button::builder().label(tr("Clear History")).action_name("search.clear-history").css_classes(["flat"]).build());
    recent_group.append(&recent_heading);
    let recent_box = gtk::FlowBox::builder().selection_mode(gtk::SelectionMode::None).column_spacing(6).row_spacing(6).max_children_per_line(6).build();
    recent_group.append(&recent_box);
    column.append(&recent_group);
    // Translators: A heading on Search's landing page, over cards of cities the library's photos were taken in.
    let places_heading = gtk::Label::builder().label(tr("Places in Your Library")).xalign(0.0).css_classes(["heading"]).build();
    column.append(&places_heading);
    let places_flow = gtk::FlowBox::builder().selection_mode(gtk::SelectionMode::None).activate_on_single_click(true).homogeneous(true).row_spacing(12).column_spacing(12).max_children_per_line(6).build();
    column.append(&places_flow);
    let clamp = adw::Clamp::builder().maximum_size(900).child(&column).build();
    (gtk::ScrolledWindow::builder().child(&clamp).hscrollbar_policy(gtk::PolicyType::Never).build(), recent_box, recent_group, places_flow, quick)
}

impl SearchPage {
    fn mode(&self) -> Mode {
        MODES.get(self.modes.selected() as usize).map_or(Mode::Context, |(mode, _)| *mode)
    }

    /// Search with what is set now; `remember` keeps the words among the recent searches.
    fn run(self: &Rc<Self>, remember: bool) {
        let text = self.entry.text().trim().to_owned();
        let filters = self.filters.borrow().clone();
        self.show_chips(&filters);
        let order = self.order.get();
        self.note.set_visible(order != Order::Default && self.mode() == Mode::Context && !text.is_empty());
        // Translators: A note above Search's results when a search for what photos show is sorted by date: the server
        // finds its 250 best matches, which are shown in date order.
        self.note.set_label(tr("Sorted by date: the best 250 matches."));
        let source = search::source(self.mode(), &text, &filters, order);
        self.save.set_visible(source.is_some() && verso_desktop::preferences::smart_albums_on());
        match source {
            Some(source) => {
                if remember && !text.is_empty() {
                    search::remember(settings::shared(), &self.account, Words { mode: self.mode(), text: text.clone() });
                    self.show_recent();
                }
                self.stack.set_visible_child_name("results");
                self.grid.set_source(source);
            }
            None => self.stack.set_visible_child_name("landing"),
        }
        self.searched.replace(if self.stack.visible_child_name().as_deref() == Some("results") { text } else { String::new() });
        self.folder_bar.set_visible(false);
        self.show_folders();
    }

    /// The server's folders, read once for the session (`FolderContents::with_tree`), then `then` with them.
    fn with_folders(self: &Rc<Self>, then: impl FnOnce(&Rc<Self>, &Window, Rc<verso_core::folders::FolderTree>) + 'static) {
        let Some(window) = self.window.upgrade() else { return };
        let Some(session) = window.session() else { return };
        let weak = Rc::downgrade(self);
        session.folders.clone().with_tree(&session.connection.client, move |tree| {
            let (Some(state), Some(tree)) = (weak.upgrade(), tree) else { return };
            let Some(window) = state.window.upgrade() else { return };
            then(&state, &window, tree);
        });
    }

    /// While words are typed and not yet searched for, the first five folders whose names hold them, under the header.
    fn suggest_folders(self: &Rc<Self>) {
        let typed = self.entry.text().trim().to_owned();
        if typed.is_empty() || typed == *self.searched.borrow() {
            self.folder_bar.set_visible(false);
            return;
        }
        self.with_folders(|state, window, tree| {
            let typed = state.entry.text().trim().to_owned();
            if typed.is_empty() || typed == *state.searched.borrow() {
                return;
            }
            state.folder_pills.remove_all();
            let found = tree.matching(&typed, SEARCH_SUGGESTIONS);
            for folder in &found {
                let content = gtk::Box::builder().spacing(6).build();
                content.append(&gtk::Image::from_icon_name("folder-symbolic"));
                content.append(&gtk::Label::new(Some(&folder.name)));
                let button = gtk::Button::builder().child(&content).css_classes(["pill"]).tooltip_text(&folder.path).build();
                let (weak_window, tree, shown) = (window.downgrade(), tree.clone(), (*folder).clone());
                button.connect_clicked(move |_| {
                    if let Some(window) = weak_window.upgrade() {
                        folders_page::open_folder(&window, &tree, &shown);
                    }
                });
                state.folder_pills.append(&button);
            }
            state.folder_bar.set_visible(!found.is_empty());
        });
    }

    /// Above a search's results, the first twelve folders whose names hold its words, as cards.
    fn show_folders(self: &Rc<Self>) {
        let words = self.searched.borrow().clone();
        self.folder_strip.set_visible(false);
        if words.is_empty() {
            return;
        }
        // Searches run one after another show theirs in turn, the last search's last.
        self.with_folders(move |state, window, tree| {
            let found = tree.matching(&words, SEARCH_CARDS);
            state.folder_row.show(window, &tree, &found);
            state.folder_strip.set_visible(!found.is_empty());
        });
    }

    /// Keep the search shown as a smart album, under a name asked for: newest first, unless an order was chosen.
    fn save_as_smart_album(self: &Rc<Self>) {
        let Some(window) = self.window.upgrade() else { return };
        let order = match self.order.get() {
            Order::Default => Order::NewestFirst,
            chosen => chosen,
        };
        let rule = search::rule(self.mode(), &self.entry.text(), &self.filters.borrow(), order);
        let (account, weak_window) = (self.account.clone(), window.downgrade());
        // Translators: The heading of the dialog that asks for a name to keep a search under as a smart album.
        let heading = tr("Save as Smart Album");
        // Translators: A button that keeps what was typed or chosen in a dialog or editor: a smart album's name or
        // filters, a shared link, an album, a tag, a person's name and birthday, a crop.
        let save = tr("Save");
        crate::dialogs::ask_text_explained(&window, heading, Some(tr(KEPT_HERE)), tr("Name"), "", save, move |name| {
            let Some(window) = weak_window.upgrade() else { return };
            match search::save_smart_album(settings::shared(), &account, None, &name, rule.clone()) {
                // Translators: A toast after a search was kept as a smart album. {name} is the name it was given.
                Ok(_) => window.toast(tr("“{name}” is among your albums").replace("{name}", name.trim())),
                Err(why) => window.toast(refused(why)),
            }
        });
    }

    fn search_again(self: &Rc<Self>, mode: Mode, text: &str) {
        if let Some(index) = MODES.iter().position(|(known, _)| *known == mode) {
            self.modes.set_selected(index as u32);
        }
        self.entry.set_text(text);
        self.run(true);
    }

    fn show_chips(self: &Rc<Self>, filters: &Filters) {
        while let Some(child) = self.chips.first_child() {
            self.chips.remove(&child);
        }
        for (chip, label) in filters.chips(|text| tr(text).to_owned()) {
            let content = gtk::Box::builder().spacing(4).build();
            content.append(&gtk::Label::new(Some(&label)));
            content.append(&gtk::Image::from_icon_name("window-close-symbolic"));
            // Translators: The tooltip of a filter's chip above Search's results: clicking it takes the filter away.
            let button = gtk::Button::builder().child(&content).css_classes(["pill", "small"]).tooltip_text(tr("Remove the Filter")).build();
            let weak = Rc::downgrade(self);
            button.connect_clicked(move |_| {
                if let Some(state) = weak.upgrade() {
                    state.filters.borrow_mut().remove(chip);
                    state.run(false);
                }
            });
            self.chips.append(&button);
        }
        self.chips_bar.set_reveal_child(!filters.is_empty());
        self.chips_bar.set_visible(!filters.is_empty());
    }

    fn show_recent(self: &Rc<Self>) {
        let recent = search::recent(settings::shared(), &self.account);
        self.recent_menu.remove_all();
        while let Some(child) = self.recent_box.first_child() {
            self.recent_box.remove(&child);
        }
        let searches = gio::Menu::new();
        for known in recent.iter() {
            let target = format!("{}\t{}", known.mode.code(), known.text);
            let item = gio::MenuItem::new(Some(&known.text), None);
            item.set_action_and_target_value(Some("search.again"), Some(&target.to_variant()));
            searches.append_item(&item);
        }
        self.recent_menu.append_section(None, &searches);
        let clearing = gio::Menu::new();
        clearing.append(Some(tr("Clear History")), Some("search.clear-history"));
        self.recent_menu.append_section(None, &clearing);
        for known in recent.iter().take(6) {
            let button = gtk::Button::builder().label(&known.text).css_classes(["pill"]).build();
            let (weak, mode, text) = (Rc::downgrade(self), known.mode, known.text.clone());
            button.connect_clicked(move |_| {
                if let Some(state) = weak.upgrade() {
                    state.search_again(mode, &text);
                }
            });
            self.recent_box.append(&button);
        }
        self.recent_group.set_visible(!recent.is_empty());
    }

    /// Up to twelve cities of the library; one sets the City filter.
    fn fill_places(self: &Rc<Self>, flow: &gtk::FlowBox) {
        let Some(window) = self.window.upgrade() else { return };
        let Some(session) = window.session() else { return };
        let client = session.connection.client.clone();
        let (weak, weak_flow, textures) = (Rc::downgrade(self), flow.downgrade(), session.textures.clone());
        crate::tasks::run(async move { client.city_assets().await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| {
            let (Some(state), Some(flow), Ok(assets)) = (weak.upgrade(), weak_flow.upgrade(), outcome) else { return };
            for details in assets.iter().take(12) {
                let Some(exif) = details.exif.as_ref() else { continue };
                let Some(city) = exif.city.clone().filter(|city| !city.is_empty()) else { continue };
                let country = exif.country.clone().unwrap_or_default();
                let card = card(&textures, ImageKind::Thumbnail, Some(&details.id), &city, &country, 120);
                let (weak, city, country) = (Rc::downgrade(&state), city.clone(), country.clone());
                crate::collections::add_card(&flow, &card, &city.clone(), move || {
                    if let Some(state) = weak.upgrade() {
                        {
                            let mut filters = state.filters.borrow_mut();
                            filters.country = Some(country.clone()).filter(|country| !country.is_empty());
                            filters.state = None;
                            filters.city = Some(city.clone());
                        }
                        state.run(false);
                    }
                });
            }
        });
    }

    /// The filters dialog for this search: Search applies its filters.
    fn edit_filters(self: &Rc<Self>) {
        let Some(window) = self.window.upgrade() else { return };
        let weak = Rc::downgrade(self);
        let apply: Apply = Rc::new(move |filters, _| {
            if let Some(state) = weak.upgrade() {
                state.filters.replace(filters);
                state.run(false);
            }
            true
        });
        filters_dialog(&window, self.filters.borrow().clone(), None, apply);
    }
}

/// The filters dialog: changes apply when Search (or, for a smart album, Save) is pressed, and `apply` says whether
/// the dialog closes. For a smart album (`smart`) it has the album's name, its words with where they are looked for,
/// and its order above the filters, and says under them where smart albums are kept.
pub fn filters_dialog(window: &Window, filters: Filters, smart: Option<SmartRule>, apply: Apply) {
    let Some(session) = window.session() else { return };
    let draft = Rc::new(RefCell::new(filters));
    let page = adw::PreferencesPage::new();
    let smart_rows = smart.as_ref().map(|rule| smart_rule_rows(&page, rule));

    // People: faces to pick, narrowed by name. A library can name hundreds: the first twelve show, in Immich's
    // order (favorites, then those in the most photos), with any already picked, and Show All unfolds the rest;
    // a name typed finds anyone. Only the faces shown are made, so their pictures are read as they show.
    // Translators: A heading in Search's filters dialog (also the dialog that makes or edits a smart album), over the
    // people and pets the photos must show.
    let people_group = adw::PreferencesGroup::builder().title(tr_in("filter", "People")).build();
    // Translators: The placeholder of the field over the faces in Search's filters dialog, which narrows them by name.
    let people_filter = gtk::SearchEntry::builder().placeholder_text(tr("Filter people by name")).build();
    let people = gtk::FlowBox::builder().selection_mode(gtk::SelectionMode::None).max_children_per_line(8).column_spacing(6).row_spacing(6).build();
    let more = gtk::Button::builder().css_classes(["flat"]).halign(gtk::Align::Center).margin_top(6).visible(false).build();
    people_group.add(&people_filter);
    people_group.add(&people);
    people_group.add(&more);
    page.add(&people_group);
    let everyone: Rc<RefCell<Vec<immich_api::Person>>> = Rc::default();
    let unfolded = Rc::new(Cell::new(false));
    let show_people: Rc<dyn Fn()> = {
        let (weak_people, weak_more, weak_filter) = (people.downgrade(), more.downgrade(), people_filter.downgrade());
        let (everyone, unfolded, chosen, textures) = (everyone.clone(), unfolded.clone(), draft.clone(), session.textures.clone());
        Rc::new(move || {
            let (Some(people), Some(more), Some(filter)) = (weak_people.upgrade(), weak_more.upgrade(), weak_filter.upgrade()) else { return };
            people.remove_all();
            let everyone = everyone.borrow();
            let wanted = filter.text().to_lowercase();
            let picked = |id: &str| chosen.borrow().people.iter().any(|(known, _)| known == id);
            for person in people_shown(&everyone, &wanted, unfolded.get(), picked) {
                people.append(&person_toggle(person, &chosen, &textures));
            }
            more.set_visible(wanted.is_empty() && everyone.len() > FIRST_PEOPLE);
            more.set_label(&if unfolded.get() {
                // Translators: A button under the faces in Search's filters dialog, once all are shown: shows the
                // first twelve again.
                tr("Show Fewer").to_owned()
            } else {
                // Translators: A button under the first twelve faces in Search's filters dialog that shows every
                // named person. {count} is how many there are (more than twelve).
                tr_n("Show All {count} Person", "Show All {count} People", everyone.len() as u64).replace("{count}", &everyone.len().to_string())
            });
        })
    };
    let again = show_people.clone();
    people_filter.connect_search_changed(move |_| again());
    let (again, flip) = (show_people.clone(), unfolded.clone());
    more.connect_clicked(move |_| {
        flip.set(!flip.get());
        again();
    });
    let client = session.connection.client.clone();
    crate::tasks::run(async move { client.people().await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| {
        let Ok(found) = outcome else { return };
        everyone.replace(found.into_iter().filter(|person| !person.name.is_empty() && !person.is_hidden).collect());
        show_people();
    });

    // Place and camera: each list narrowed by the one above it.
    let place = adw::PreferencesGroup::builder().title(tr("Location")).build();
    // Translators: The heading over the camera filters (make, model, lens) in Search's filters dialog, and a row's title
    // in a photo's details, beside the camera it was taken with.
    let camera = adw::PreferencesGroup::builder().title(tr("Camera")).build();
    let rows: Vec<(adw::ComboRow, SuggestionKind)> = vec![
        // Translators: A row's title in Search's filters dialog, under Location: the country photos were taken in.
        (combo(tr("Country")), SuggestionKind::Country),
        // Translators: A row's title in Search's filters dialog, under Location: the state or region photos were taken
        // in (a part of a country, not a condition).
        (combo(tr("State")), SuggestionKind::State),
        // Translators: A row's title in Search's filters dialog, under Location: the city photos were taken in.
        (combo(tr("City")), SuggestionKind::City),
        // Translators: A row's title in Search's filters dialog, under Camera: the camera's maker (Canon, Apple).
        (combo(tr("Make")), SuggestionKind::CameraMake),
        // Translators: A row's title in Search's filters dialog, under Camera: the camera's model (EOS R6, iPhone 15).
        (combo(tr("Model")), SuggestionKind::CameraModel),
        (combo(tr("Lens")), SuggestionKind::LensModel),
    ];
    for (index, (row, _)) in rows.iter().enumerate() {
        if index < 3 { place.add(row) } else { camera.add(row) }
    }
    page.add(&place);
    page.add(&camera);
    let rows = Rc::new(rows);
    let filling = Rc::new(Cell::new(false));
    for index in 0..rows.len() {
        fill_suggestions(window, &rows, index, &draft, &filling);
        let (all, chosen, filling, weak_window) = (rows.clone(), draft.clone(), filling.clone(), window.downgrade());
        rows[index].0.connect_selected_notify(move |row| {
            if filling.get() {
                return;
            }
            let value = combo_value(row);
            {
                let mut draft = chosen.borrow_mut();
                match all[index].1 {
                    SuggestionKind::Country => {
                        draft.country = value;
                        draft.state = None;
                        draft.city = None;
                    }
                    SuggestionKind::State => {
                        draft.state = value;
                        draft.city = None;
                    }
                    SuggestionKind::City => draft.city = value,
                    SuggestionKind::CameraMake => {
                        draft.make = value;
                        draft.model = None;
                        draft.lens = None;
                    }
                    SuggestionKind::CameraModel => {
                        draft.model = value;
                        draft.lens = None;
                    }
                    _ => draft.lens = value,
                }
            }
            // Those below it list again, within the new choice.
            let Some(window) = weak_window.upgrade() else { return };
            let below: &[usize] = match index {
                0 => &[1, 2],
                1 => &[2],
                3 => &[4, 5],
                4 => &[5],
                _ => &[],
            };
            for lower in below {
                fill_suggestions(&window, &all, *lower, &chosen, &filling);
            }
        });
    }

    // Dates.
    let dates = adw::PreferencesGroup::builder().title(tr("Date Taken")).build();
    // Translators: A row's title in Search's filters dialog, under Date Taken, with a button for a day: only photos taken
    // on or after it. The toast "“After” is later than “Before”" names this row.
    dates.add(&date_row(tr("After"), draft.clone(), |filters| &mut filters.taken_after));
    // Translators: A row's title in Search's filters dialog, under Date Taken, with a button for a day: only photos taken
    // on or before it. The toast "“After” is later than “Before”" names this row.
    dates.add(&date_row(tr("Before"), draft.clone(), |filters| &mut filters.taken_before));
    page.add(&dates);

    // What to show.
    // Translators: A heading in Search's filters dialog, over the filters of which items to show (media type, not in an
    // album, archived, favorites, rating).
    let display = adw::PreferencesGroup::builder().title(tr("Display")).build();
    let media = adw::ComboRow::builder()
        .title(tr("Media Type"))
        // Translators: A choice in Search's filters dialog, Media Type row: photos and videos alike. Also the first of
        // the map's date ranges, for photos of any date.
        .model(&gtk::StringList::new(&[tr("All"), tr_in("filter", "Photos"), tr("Videos")]))
        .build();
    media.set_selected(MediaType::ALL.iter().position(|kind| *kind == draft.borrow().media_type).unwrap_or(0) as u32);
    let chosen = draft.clone();
    media.connect_selected_notify(move |row| chosen.borrow_mut().media_type = MediaType::ALL.get(row.selected() as usize).copied().unwrap_or_default());
    display.add(&media);
    let switch = |title: &str, value: bool, set: fn(&mut Filters, bool)| {
        let row = adw::SwitchRow::builder().title(title).active(value).build();
        let chosen = draft.clone();
        row.connect_active_notify(move |row| set(&mut chosen.borrow_mut(), row.is_active()));
        row
    };
    let current = draft.borrow().clone();
    // Translators: A switch in Search's filters dialog, and its chip above the results: only photos that are in no
    // album.
    display.add(&switch(tr("Not in an Album"), current.not_in_album, |filters, on| filters.not_in_album = on));
    // Translators: A switch in Search's filters dialog, and its chip above the results: only archived photos. Also a
    // toast in the photo viewer after a photo was archived.
    display.add(&switch(tr("Archived"), current.archived, |filters, on| filters.archived = on));
    display.add(&switch(tr_in("filter", "Favorites"), current.favorites, |filters, on| filters.favorites = on));
    let stars: Vec<String> = std::iter::once(tr("Any").to_owned())
        .chain((1..=5).map(|count| tr_n("{count} Star", "{count} Stars", count).replace("{count}", &count.to_string())))
        .collect();
    // Translators: A row's title in Search's filters dialog, with a choice of how many stars photos are rated; also a
    // row's title in a photo's details, with its stars.
    let rating = adw::ComboRow::builder().title(tr("Rating")).model(&gtk::StringList::new(&stars.iter().map(String::as_str).collect::<Vec<_>>())).build();
    rating.set_selected(u32::from(current.rating.unwrap_or(0)));
    let chosen = draft.clone();
    rating.connect_selected_notify(move |row| chosen.borrow_mut().rating = Some(row.selected() as u8).filter(|stars| *stars > 0));
    display.add(&rating);
    page.add(&display);

    // Translators: A button row at the foot of Search's filters dialog that clears every filter in it.
    let reset = adw::ButtonRow::builder().title(tr("Reset Filters")).build();
    let reset_group = adw::PreferencesGroup::new();
    reset_group.add(&reset);
    page.add(&reset_group);
    // Where they are kept, under the rules where a smart album is made.
    if smart.is_some() {
        page.add(&adw::PreferencesGroup::builder().description(tr(KEPT_HERE)).build());
    }

    let cancel = gtk::Button::with_label(tr("Cancel"));
    let done = gtk::Button::builder().label(if smart.is_some() { tr("Save") } else { tr("Search") }).css_classes(["suggested-action"]).build();
    let header = adw::HeaderBar::builder().show_start_title_buttons(false).show_end_title_buttons(false).build();
    header.pack_start(&cancel);
    header.pack_end(&done);
    let toolbar = adw::ToolbarView::new();
    toolbar.add_top_bar(&header);
    toolbar.set_content(Some(&page));
    let title = match &smart {
        None => tr("Search Filters"),
        // Translators: The title of the dialog that makes a smart album: its name, words and filters.
        Some(rule) if rule.id.is_none() => tr("New Smart Album"),
        // Translators: The title of the dialog that changes a smart album's name, words and filters.
        Some(_) => tr("Edit Smart Album"),
    };
    let dialog = adw::Dialog::builder().title(title).content_width(560).content_height(720).child(&toolbar).build();
    let weak_dialog = dialog.downgrade();
    cancel.connect_clicked(move |_| {
        if let Some(dialog) = weak_dialog.upgrade() {
            dialog.close();
        }
    });
    // The dialog again, its filters cleared and its smart album's rows as they are now.
    let (weak_dialog, weak_window, again, smart_again) = (dialog.downgrade(), window.downgrade(), apply.clone(), smart_rows.clone());
    let kept_smart = smart.clone();
    reset.connect_activated(move |_| {
        if let (Some(dialog), Some(window)) = (weak_dialog.upgrade(), weak_window.upgrade()) {
            dialog.close();
            let smart = smart_again.as_ref().zip(kept_smart.as_ref()).map(|(rows, rule)| rows.read(rule));
            filters_dialog(&window, Filters::default(), smart, again.clone());
        }
    });
    let (weak_dialog, weak_window) = (dialog.downgrade(), window.downgrade());
    done.connect_clicked(move |_| {
        let (Some(dialog), Some(window)) = (weak_dialog.upgrade(), weak_window.upgrade()) else { return };
        let chosen = draft.borrow().clone();
        if let (Some(after), Some(before)) = (chosen.taken_after, chosen.taken_before) {
            if after > before {
                // Translators: A toast when Search's filters are applied with the After day later than the Before day.
                // The quoted words are the two rows' titles, so translate them as those are.
                window.toast(tr("“After” is later than “Before”"));
                return;
            }
        }
        let rule = smart_rows.as_ref().zip(smart.as_ref()).map(|(rows, rule)| rows.read(rule));
        if apply(chosen, rule) {
            dialog.close();
        }
    });
    dialog.present(Some(window));
}

/// List the values a row offers, within those chosen above it, and show its own choice.
fn fill_suggestions(window: &Window, rows: &Rc<Vec<(adw::ComboRow, SuggestionKind)>>, index: usize, draft: &Rc<RefCell<Filters>>, filling: &Rc<Cell<bool>>) {
    let Some(session) = window.session() else { return };
    let filters = draft.borrow().clone();
    let kind = rows[index].1.clone();
    let query = SuggestionQuery { kind: kind.clone(), country: filters.country.clone(), state: filters.state.clone(), camera_make: filters.make.clone(), camera_model: filters.model.clone() };
    let chosen = match kind {
        SuggestionKind::Country => filters.country,
        SuggestionKind::State => filters.state,
        SuggestionKind::City => filters.city,
        SuggestionKind::CameraMake => filters.make,
        SuggestionKind::CameraModel => filters.model,
        _ => filters.lens,
    };
    let (client, weak_row, filling) = (session.connection.client.clone(), rows[index].0.downgrade(), filling.clone());
    crate::tasks::run(async move { client.suggestions(&query).await.unwrap_or_default() }, move |mut values| {
        let Some(row) = weak_row.upgrade() else { return };
        values.retain(|value| !value.is_empty());
        values.sort_by_key(|value| value.to_lowercase());
        let mut shown: Vec<String> = vec![tr("Any").to_owned()];
        shown.extend(values);
        if let Some(chosen) = chosen.as_ref().filter(|chosen| !shown.contains(chosen)) {
            shown.push(chosen.clone());
        }
        filling.set(true);
        row.set_model(Some(&gtk::StringList::new(&shown.iter().map(String::as_str).collect::<Vec<_>>())));
        row.set_selected(chosen.and_then(|chosen| shown.iter().position(|value| *value == chosen)).unwrap_or(0) as u32);
        filling.set(false);
    });
}

fn combo(title: &str) -> adw::ComboRow {
    // Translators: The first choice of a row in Search's filters dialog and the map's filters: no filter on it (any
    // country, camera, rating or date); also the label of a date's button while no date is chosen.
    adw::ComboRow::builder().title(title).model(&gtk::StringList::new(&[tr("Any")])).enable_search(true).build()
}

/// The row's choice, `None` for Any (the first).
fn combo_value(row: &adw::ComboRow) -> Option<String> {
    if row.selected() == 0 {
        return None;
    }
    row.selected_item().and_downcast::<gtk::StringObject>().map(|item| item.string().to_string())
}

/// A date chosen on a calendar, or Any.
/// How many people the filters show before Show All.
const FIRST_PEOPLE: usize = 12;

/// The people the filters show: those whose name has `wanted` in it; else all of them, `unfolded`; else the first
/// twelve and any picked.
fn people_shown<'a>(everyone: &'a [immich_api::Person], wanted: &str, unfolded: bool, picked: impl Fn(&str) -> bool) -> Vec<&'a immich_api::Person> {
    if !wanted.is_empty() {
        return everyone.iter().filter(|person| person.name.to_lowercase().contains(wanted)).collect();
    }
    everyone.iter().enumerate().filter(|(index, person)| unfolded || *index < FIRST_PEOPLE || picked(&person.id)).map(|(_, person)| person).collect()
}

/// A person to pick in the filters: their face and name, pressed while picked.
fn person_toggle(person: &immich_api::Person, chosen: &Rc<RefCell<Filters>>, textures: &Rc<crate::textures::Textures>) -> gtk::FlowBoxChild {
    let picture = gtk::Picture::builder().content_fit(gtk::ContentFit::Cover).can_shrink(true).build();
    let frame = crate::collections::SquareFrame::new(48, &picture);
    frame.add_css_class("gallery-face");
    let weak_picture = picture.downgrade();
    textures.get(ImageKind::Person, &person.id, None, move |texture| {
        if let (Some(picture), Some(texture)) = (weak_picture.upgrade(), texture) {
            picture.set_paintable(Some(&texture));
        }
    });
    let content = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(4).build();
    content.append(&frame);
    content.append(&gtk::Label::builder().label(&person.name).ellipsize(gtk::pango::EllipsizeMode::End).max_width_chars(10).css_classes(["caption"]).build());
    let toggle = gtk::ToggleButton::builder().child(&content).css_classes(["flat"]).active(chosen.borrow().people.iter().any(|(id, _)| *id == person.id)).build();
    let (chosen, id, name) = (chosen.clone(), person.id.clone(), person.name.clone());
    toggle.connect_toggled(move |toggle| {
        let mut draft = chosen.borrow_mut();
        draft.people.retain(|(known, _)| *known != id);
        if toggle.is_active() {
            draft.people.push((id.clone(), name.clone()));
        }
    });
    gtk::FlowBoxChild::builder().child(&toggle).name(&person.name).build()
}

fn date_row(title: &str, draft: Rc<RefCell<Filters>>, field: fn(&mut Filters) -> &mut Option<NaiveDate>) -> adw::ActionRow {
    let row = adw::ActionRow::builder().title(title).build();
    let shown = |date: Option<NaiveDate>| date.map_or_else(|| tr("Any").to_owned(), |date| date.format("%Y-%m-%d").to_string());
    let button = gtk::MenuButton::builder().label(shown(*field(&mut draft.borrow_mut()))).valign(gtk::Align::Center).build();
    let calendar = gtk::Calendar::new();
    if let Some(date) = *field(&mut draft.borrow_mut()) {
        if let Ok(date) = glib::DateTime::from_local(date.year(), date.month() as i32, date.day() as i32, 0, 0, 0.0) {
            calendar.select_day(&date);
        }
    }
    // Translators: A button under the calendar of a date filter (in Search's filters dialog and the map's) that takes
    // the chosen day away.
    let clear = gtk::Button::builder().label(tr("Any Date")).css_classes(["flat"]).build();
    let content = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(6).build();
    content.append(&calendar);
    content.append(&clear);
    let popover = gtk::Popover::builder().child(&content).build();
    button.set_popover(Some(&popover));
    let (chosen, weak_button) = (draft.clone(), button.downgrade());
    calendar.connect_day_selected(move |calendar| {
        let date = calendar.date();
        let picked = NaiveDate::from_ymd_opt(date.year(), date.month() as u32, date.day_of_month() as u32);
        *field(&mut chosen.borrow_mut()) = picked;
        if let Some(button) = weak_button.upgrade() {
            button.set_label(&shown(picked));
        }
    });
    let (weak_button, weak_popover) = (button.downgrade(), popover.downgrade());
    clear.connect_clicked(move |_| {
        *field(&mut draft.borrow_mut()) = None;
        if let Some(button) = weak_button.upgrade() {
            button.set_label(tr("Any"));
        }
        if let Some(popover) = weak_popover.upgrade() {
            popover.popdown();
        }
    });
    row.add_suffix(&button);
    row
}

#[cfg(test)]
mod people_tests {
    use super::*;

    fn people(count: usize) -> Vec<immich_api::Person> {
        (1..=count)
            .map(|number| serde_json::from_value(serde_json::json!({"id": format!("p{number}"), "name": format!("Person {number}"), "isHidden": false, "isFavorite": false, "thumbnailPath": ""})).unwrap())
            .collect()
    }

    #[test]
    fn twelve_show_with_the_picked_and_show_all_shows_everyone() {
        let everyone = people(20);
        let names = |shown: Vec<&immich_api::Person>| shown.iter().map(|person| person.id.clone()).collect::<Vec<_>>();
        let folded = names(people_shown(&everyone, "", false, |_| false));
        assert_eq!(folded.len(), 12);
        assert_eq!(folded.last().map(String::as_str), Some("p12"));
        // One picked beyond the twelve stays in sight.
        let with_picked = names(people_shown(&everyone, "", false, |id| id == "p17"));
        assert_eq!((with_picked.len(), with_picked.last().map(String::as_str)), (13, Some("p17")));
        assert_eq!(people_shown(&everyone, "", true, |_| false).len(), 20);
        // A name typed finds anyone, folded or not.
        assert_eq!(names(people_shown(&everyone, "person 19", false, |_| false)), ["p19"]);
    }
}
