//! The Albums page, as Immich's web app and the Mac gallery have it: all albums, your own or the shared ones (a switch
//! in the header); as cards (`cards`: some of its photos, how many and the years they span, its description over
//! them on hover, whom it is shared with, a globe for a public link) or a list; cards grouped by year or owner, each group
//! folding away; sorted by one of six keys. The choices are remembered (`verso_desktop::albums`). With smart albums on
//! (Preferences, General), the smart albums come first, each a search kept on this computer under a name and run as
//! it opens (`smart_album_page`), with New Smart Album in the header.

use std::cell::{Cell, RefCell};
use std::rc::Rc;

use adw::prelude::*;
use gtk::{gio, glib};
use immich_api::{Album, AlbumChanges, AlbumRole, AssetQuery};
use verso_core::albums::{is_ascending, order_code, Arrangement, Filter, GroupBy, Header, SortBy, View};
use verso_core::smart_albums::SmartAlbum;
use verso_desktop::library::Source;
use verso_desktop::search::{self as searching, Filters, Mode, Order};
use verso_desktop::{albums, settings, text};
use verso_linux::i18n::{tr, tr_in, tr_n};

use crate::cards::{and_list, Card, Shown};
use crate::pages::{self, Kind, Spec};
use crate::search_page::{account_key, filters_dialog, refused, Apply, SmartRule};
use crate::sharing::{Audience, AudienceLook, SharePage};
use crate::window::{sort_labels, Session, Window};

/// A smart album's symbol: a gear, as the Apple apps and Photos mark smart albums (`gearshape`). Adwaita's gear is among
/// its legacy symbols, which GNOME 50 ships; its saved search is a magnifier that reads as Search in the header, and
/// `preferences-system-symbolic` crossed tools.
pub const SMART_ICON: &str = "emblem-system-symbolic";

struct AlbumsPage {
    window: glib::WeakRef<Window>,
    albums: RefCell<Vec<Album>>,
    arrangement: Cell<Arrangement>,
    stack: gtk::Stack,
    covers: gtk::Box,
    list: gtk::ColumnView,
    options: gtk::MenuButton,
    empty: adw::StatusPage,
    /// Set while the list's own sorting is shown, so it is not taken for a click on a column.
    showing_sort: Cell<bool>,
    /// The account's key, which its smart albums are kept by.
    account: String,
    /// The smart albums shown; none while they are off.
    smart: RefCell<Vec<SmartAlbum>>,
    /// New Album: a button straight to its dialog, or, while smart albums are on, a menu of the two kinds.
    new_button: gtk::Button,
    new_menu: gtk::MenuButton,
    /// The list view's smart albums, above the list: their names, each opening its album.
    strip: gtk::Box,
    strip_names: gtk::FlowBox,
}

pub fn albums_page(window: &Window) -> adw::NavigationPage {
    let header = adw::HeaderBar::new();
    let new_button = gtk::Button::builder().icon_name("list-add-symbolic").tooltip_text(tr("New Album")).action_name("win.new-album").build();
    header.pack_start(&new_button);
    let new_kinds = gio::Menu::new();
    // Translators: An item that makes a new album after asking its name: in the menu of the Albums page's + button
    // (beside New Smart Album…), and a row atop the list of albums in the Add to Album dialog.
    new_kinds.append(Some(tr("New Album…")), Some("win.new-album"));
    // Translators: An item in the menu of the Albums page's + button that makes a smart album: a search kept on this
    // computer under a name, which shows the photos it finds whenever it opens.
    new_kinds.append(Some(tr("New Smart Album…")), Some("albums.new-smart"));
    let new_menu = gtk::MenuButton::builder().icon_name("list-add-symbolic").tooltip_text(tr("New Album")).menu_model(&new_kinds).visible(false).build();
    header.pack_start(&new_menu);
    header.pack_start(&crate::cards::zoom_buttons());
    let filters = adw::ToggleGroup::new();
    for (filter, label) in [(Filter::All, tr("All Albums")), (Filter::Owned, tr("My Albums")), (Filter::Shared, tr("Shared Albums"))] {
        filters.add(adw::Toggle::builder().name(filter.code()).label(label).build());
    }
    header.set_title_widget(Some(&filters));
    let options = gtk::MenuButton::builder().icon_name("view-sort-descending-symbolic").tooltip_text(tr("View Options")).build();
    header.pack_end(&options);

    let covers = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(6).margin_top(12).margin_bottom(18).margin_start(18).margin_end(18).build();
    let list = gtk::ColumnView::builder().single_click_activate(true).show_column_separators(false).css_classes(["data-table"]).build();
    // Translators: The heading of the Albums page when the library has no albums.
    let empty = adw::StatusPage::builder().icon_name("folder-pictures-symbolic").title(tr("No Albums")).build();
    let spinner = adw::Spinner::builder().halign(gtk::Align::Center).valign(gtk::Align::Center).width_request(48).height_request(48).build();
    let stack = gtk::Stack::new();
    stack.add_named(&spinner, Some("loading"));
    stack.add_named(&gtk::ScrolledWindow::builder().child(&covers).hscrollbar_policy(gtk::PolicyType::Never).vexpand(true).build(), Some("covers"));
    let strip_names = gtk::FlowBox::builder().selection_mode(gtk::SelectionMode::None).column_spacing(6).row_spacing(6).max_children_per_line(12).hexpand(true).build();
    let strip = gtk::Box::builder().spacing(12).margin_top(8).margin_bottom(8).margin_start(12).margin_end(12).visible(false).build();
    strip.append(&gtk::Label::builder().label(tr("Smart Albums")).css_classes(["heading"]).valign(gtk::Align::Center).build());
    strip.append(&strip_names);
    let listed = gtk::Box::builder().orientation(gtk::Orientation::Vertical).build();
    listed.append(&strip);
    listed.append(&gtk::ScrolledWindow::builder().child(&list).vexpand(true).build());
    stack.add_named(&listed, Some("list"));
    stack.add_named(&empty, Some("empty"));
    let toolbar = adw::ToolbarView::new();
    toolbar.add_top_bar(&header);
    toolbar.set_content(Some(&stack));
    let page = adw::NavigationPage::builder().title(tr_in("page", "Albums")).child(&toolbar).css_classes(["verso-card-page"]).build();

    let arrangement = albums::load(settings::shared());
    filters.set_active_name(Some(arrangement.filter.code()));
    let state = Rc::new(AlbumsPage {
        window: window.downgrade(),
        albums: RefCell::default(),
        arrangement: Cell::new(arrangement),
        stack,
        covers,
        list,
        options,
        empty,
        showing_sort: Cell::new(false),
        account: window.session().map(|session| account_key(&session)).unwrap_or_default(),
        smart: RefCell::default(),
        new_button,
        new_menu,
        strip,
        strip_names,
    });
    state.build_columns();
    state.install_actions(&page);
    // Back in the window (from Preferences, or another window that changed them): the smart albums as they are now.
    let weak = Rc::downgrade(&state);
    let watching = window.connect_is_active_notify(move |window| {
        if let (true, Some(state)) = (window.is_active(), weak.upgrade()) {
            state.refresh_smart();
        }
    });
    let weak_window = window.downgrade();
    let watching = RefCell::new(Some(watching));
    page.connect_destroy(move |_| {
        if let (Some(window), Some(watching)) = (weak_window.upgrade(), watching.take()) {
            window.disconnect(watching);
        }
    });

    let weak = Rc::downgrade(&state);
    filters.connect_active_name_notify(move |filters| {
        let (Some(state), Some(name)) = (weak.upgrade(), filters.active_name()) else { return };
        if let Some(filter) = Filter::from_code(&name) {
            state.change(|arrangement| arrangement.filter = filter);
        }
    });
    let weak = Rc::downgrade(&state);
    state.list.connect_activate(move |list, position| {
        let Some(state) = weak.upgrade() else { return };
        let album = list.model().and_then(|model| model.item(position)).and_downcast::<glib::BoxedAnyObject>().map(|object| object.borrow::<Album>().clone());
        if let (Some(window), Some(album)) = (state.window.upgrade(), album) {
            window.open_album(&album.id, &album.name);
        }
    });
    // The page holds its state; it reads the albums when shown.
    let held = state.clone();
    page.connect_destroy(move |_| {
        let _ = &held;
    });

    let Some(session) = window.session() else { return page };
    let client = session.connection.client.clone();
    let weak = Rc::downgrade(&state);
    let read = client.clone();
    crate::tasks::run(async move { read.albums().await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| {
        let Some(state) = weak.upgrade() else { return };
        match outcome {
            Ok(albums) => {
                state.albums.replace(albums);
                state.render();
            }
            Err(message) => {
                state.stack.set_visible_child_name("empty");
                if let Some(window) = state.window.upgrade() {
                    window.toast(&message);
                }
            }
        }
    });
    // Shown again, back from an album whose name, description or photos may have changed there (or in Immich
    // meanwhile): read them again, and show them again only if they changed, where the page was. The smart albums too,
    // made, edited or deleted on a smart album's page.
    let (weak, first) = (Rc::downgrade(&state), Cell::new(true));
    page.connect_shown(move |_| {
        if !first.replace(false) {
            if let Some(state) = weak.upgrade() {
                state.refresh_smart();
                state.reload();
            }
        }
    });
    page
}

impl AlbumsPage {
    /// Change the arrangement, remember it, and show the albums again.
    fn change(self: &Rc<Self>, edit: impl FnOnce(&mut Arrangement)) {
        let mut arrangement = self.arrangement.get();
        edit(&mut arrangement);
        albums::save(&arrangement, settings::shared());
        self.arrangement.set(arrangement);
        self.render();
    }

    fn user_id(&self) -> Option<String> {
        self.window.upgrade().and_then(|window| window.session()).and_then(|session| session.connection.user_id().map(str::to_owned))
    }

    /// Read the albums again, and show them again where the page was if one changed.
    fn reload(self: &Rc<Self>) {
        let Some(session) = self.window.upgrade().and_then(|window| window.session()) else { return };
        let (client, weak) = (session.connection.client.clone(), Rc::downgrade(self));
        crate::tasks::run(async move { client.albums().await.ok() }, move |albums| {
            let (Some(state), Some(albums)) = (weak.upgrade(), albums) else { return };
            if *state.albums.borrow() != albums {
                state.albums.replace(albums);
                state.render_in_place();
            }
        });
    }

    /// [`Self::render`], kept scrolled where it was.
    fn render_in_place(self: &Rc<Self>) {
        let scrolled = self.covers.ancestor(gtk::ScrolledWindow::static_type()).and_downcast::<gtk::ScrolledWindow>();
        let was = scrolled.as_ref().map(|scrolled| scrolled.vadjustment().value());
        self.render();
        // Once the albums are laid out, so the page is as tall as before.
        if let (Some(scrolled), Some(was)) = (scrolled, was) {
            glib::idle_add_local_once(move || scrolled.vadjustment().set_value(was));
        }
    }

    /// The account's smart albums, while they are on.
    fn read_smart(&self) -> Vec<SmartAlbum> {
        if verso_desktop::preferences::smart_albums_on() { searching::smart_albums(settings::shared(), &self.account) } else { Vec::new() }
    }

    /// Show the smart albums again where they changed, or were switched on or off.
    fn refresh_smart(self: &Rc<Self>) {
        if self.read_smart() != *self.smart.borrow() || self.new_menu.is_visible() != verso_desktop::preferences::smart_albums_on() {
            self.render_in_place();
        }
    }

    fn render(self: &Rc<Self>) {
        let arrangement = self.arrangement.get();
        self.options.set_menu_model(Some(&options_menu(&arrangement)));
        let smart_on = verso_desktop::preferences::smart_albums_on();
        self.new_button.set_visible(!smart_on);
        self.new_menu.set_visible(smart_on);
        self.smart.replace(self.read_smart());
        let groups = albums::groups(&arrangement, &self.albums.borrow(), self.user_id().as_deref());
        // Smart albums alone show as covers, whatever the view.
        if groups.is_empty() && !self.smart.borrow().is_empty() {
            self.fill_covers(&arrangement, groups);
            self.stack.set_visible_child_name("covers");
            return;
        }
        if groups.is_empty() {
            let filtered = arrangement.filter != Filter::All && !self.albums.borrow().is_empty();
            self.empty.set_title(if filtered {
                // Translators: The heading of the Albums page when the switch in its header (My Albums, Shared
                // Albums) leaves no album to show, though there are others.
                tr("No Matching Albums")
            } else {
                tr("No Albums")
            });
            let show_all = filtered.then(|| {
                // Translators: A button under No Matching Albums on the Albums page that shows every album again.
                let button = gtk::Button::builder().label(tr("Show All Albums")).halign(gtk::Align::Center).css_classes(["pill"]).build();
                let weak = Rc::downgrade(self);
                button.connect_clicked(move |_| {
                    if let Some(state) = weak.upgrade() {
                        state.change(|arrangement| arrangement.filter = Filter::All);
                    }
                });
                button
            });
            self.empty.set_child(show_all.as_ref());
            self.stack.set_visible_child_name("empty");
            return;
        }
        match arrangement.view {
            View::Covers => {
                self.fill_covers(&arrangement, groups);
                self.stack.set_visible_child_name("covers");
            }
            View::List => {
                let albums: Vec<Album> = groups.into_iter().flat_map(|group| group.albums).collect();
                self.fill_strip();
                self.fill_list(&arrangement, albums);
                self.stack.set_visible_child_name("list");
            }
        }
    }

    fn fill_covers(self: &Rc<Self>, arrangement: &Arrangement, groups: Vec<albums::Group>) {
        while let Some(child) = self.covers.first_child() {
            self.covers.remove(&child);
        }
        let Some(window) = self.window.upgrade() else { return };
        let Some(session) = window.session() else { return };
        let group_by = arrangement.effective_group_by();
        let folded = albums::collapsed(group_by, settings::shared());
        let smart = self.smart.borrow().clone();
        if !smart.is_empty() {
            let content = gtk::Box::builder().spacing(8).build();
            content.append(&gtk::Label::builder().label(tr("Smart Albums")).xalign(0.0).css_classes(["gallery-month"]).build());
            content.append(&gtk::Label::builder().label(album_count(smart.len())).css_classes(["dim-label"]).build());
            self.covers.append(&content);
            let flow = crate::cards::flow();
            flow.set_margin_bottom(12);
            for album in &smart {
                let card = smart_card(&session, album);
                card.set_widget_name(&album.id);
                flow.append(&card);
            }
            let weak = Rc::downgrade(self);
            flow.connect_child_activated(move |_, child| {
                let Some(state) = weak.upgrade() else { return };
                let Some(id) = child.child().map(|card| card.widget_name().to_string()) else { return };
                let album = state.smart.borrow().iter().find(|album| album.id == id).cloned();
                if let (Some(window), Some(album)) = (state.window.upgrade(), album) {
                    window.open_smart_album(&album);
                }
            });
            self.covers.append(&flow);
        }
        for group in groups {
            let flow = crate::cards::flow();
            flow.set_margin_bottom(12);
            for album in &group.albums {
                let card = album_card(&window, &session, album);
                card.set_widget_name(&album.id);
                flow.append(&card);
            }
            let weak = Rc::downgrade(self);
            flow.connect_child_activated(move |_, child| {
                let Some(state) = weak.upgrade() else { return };
                let Some(id) = child.child().map(|card| card.widget_name().to_string()) else { return };
                let album = state.albums.borrow().iter().find(|album| album.id == id).cloned();
                if let (Some(window), Some(album)) = (state.window.upgrade(), album) {
                    window.open_album(&album.id, &album.name);
                }
            });
            if let Some(header) = &group.header {
                let title = match header {
                    Header::Year(year) => year.to_string(),
                    // Translators: The heading of a group of albums on the Albums page, grouped by year, for the albums
                    // whose photos have no date.
                    Header::UnknownYear => tr("Unknown Year").to_owned(),
                    Header::Mine => tr("My Albums").to_owned(),
                    Header::Owner(name) => name.clone(),
                };
                let is_folded = folded.is_collapsed(&group.id, group_by);
                let arrow = gtk::Image::from_icon_name(if is_folded { "pan-end-symbolic" } else { "pan-down-symbolic" });
                let label = gtk::Label::builder().label(&title).xalign(0.0).css_classes(["gallery-month"]).build();
                let count = gtk::Label::builder().label(album_count(group.albums.len())).css_classes(["dim-label"]).build();
                let content = gtk::Box::builder().spacing(8).build();
                content.append(&arrow);
                content.append(&label);
                content.append(&count);
                let button = gtk::Button::builder().child(&content).css_classes(["flat"]).halign(gtk::Align::Start).build();
                button.update_property(&[gtk::accessible::Property::Label(&title)]);
                flow.set_visible(!is_folded);
                let (weak_flow, id) = (flow.downgrade(), group.id.clone());
                button.connect_clicked(move |_| {
                    let Some(flow) = weak_flow.upgrade() else { return };
                    let folding = flow.is_visible();
                    flow.set_visible(!folding);
                    arrow.set_icon_name(Some(if folding { "pan-end-symbolic" } else { "pan-down-symbolic" }));
                    albums::set_collapsed(group_by, &id, folding, settings::shared());
                });
                self.covers.append(&button);
            }
            self.covers.append(&flow);
        }
    }

    /// The list view's smart albums, above the list: a button each.
    fn fill_strip(self: &Rc<Self>) {
        self.strip_names.remove_all();
        let smart = self.smart.borrow().clone();
        for album in &smart {
            let content = adw::ButtonContent::builder().icon_name(SMART_ICON).label(&album.name).build();
            let button = gtk::Button::builder().child(&content).css_classes(["pill", "small"]).tooltip_text(rule_summary(album)).build();
            let (weak_window, album) = (self.window.clone(), album.clone());
            button.connect_clicked(move |_| {
                if let Some(window) = weak_window.upgrade() {
                    window.open_smart_album(&album);
                }
            });
            self.strip_names.append(&button);
        }
        self.strip.set_visible(!smart.is_empty());
    }

    fn build_columns(self: &Rc<Self>) {
        type Cell = fn(&Album) -> String;
        let columns: [(SortBy, &str, Cell, bool); 6] = [
            (SortBy::Title, tr("Title"), |album| album.name.clone(), true),
            // Translators: The title of the column of how many photos and videos each album holds, in the Albums
            // page's list view.
            (SortBy::ItemCount, tr("Items"), |album| album.asset_count.to_string(), false),
            (SortBy::DateModified, tr("Date Modified"), |album| text::short_day(album.updated_at.date_naive()), false),
            (SortBy::DateCreated, tr("Date Created"), |album| text::short_day(album.created_at.date_naive()), false),
            (SortBy::MostRecentPhoto, tr("Most Recent Photo"), |album| album.end_date.map(|date| text::short_day(date.date_naive())).unwrap_or_default(), false),
            (SortBy::OldestPhoto, tr("Oldest Photo"), |album| album.start_date.map(|date| text::short_day(date.date_naive())).unwrap_or_default(), false),
        ];
        for (key, title, value, expand) in columns {
            let factory = gtk::SignalListItemFactory::new();
            let window = self.window.clone();
            factory.connect_setup(move |_, item| {
                if let Some(item) = item.downcast_ref::<gtk::ListItem>() {
                    let label = gtk::Label::builder().xalign(0.0).hexpand(true).ellipsize(gtk::pango::EllipsizeMode::End).build();
                    // Files dropped on an album's row join it, as on its card: each cell is named by the album it shows.
                    if let Some(window) = window.upgrade() {
                        window.take_imports_into_named(&label);
                    }
                    // The title, after a pin when its owner pinned it.
                    let cell = gtk::Box::builder().spacing(6).build();
                    if key == SortBy::Title {
                        cell.append(&gtk::Image::builder().icon_name("view-pin-symbolic").tooltip_text(tr("Pinned")).visible(false).build());
                    }
                    cell.append(&label);
                    item.set_child(Some(&cell));
                }
            });
            factory.connect_bind(move |_, item| {
                let Some(item) = item.downcast_ref::<gtk::ListItem>() else { return };
                let (Some(cell), Some(object)) = (item.child().and_downcast::<gtk::Box>(), item.item().and_downcast::<glib::BoxedAnyObject>()) else { return };
                let album = object.borrow::<Album>();
                if let Some(label) = cell.last_child().and_downcast::<gtk::Label>() {
                    label.set_label(&value(&album));
                    label.set_widget_name(&album.id);
                }
                if let Some(pin) = cell.first_child().and_downcast::<gtk::Image>() {
                    pin.set_visible(album.pinned == Some(true));
                }
            });
            let column = gtk::ColumnViewColumn::builder().title(title).factory(&factory).expand(expand).resizable(true).build();
            // A sorter only so the heading can be clicked; the albums come sorted already.
            column.set_sorter(Some(&gtk::CustomSorter::new(|_, _| gtk::Ordering::Equal)));
            column.set_id(Some(key.code()));
            self.list.append_column(&column);
        }
        let weak = Rc::downgrade(self);
        if let Some(sorter) = self.list.sorter() {
            sorter.connect_changed(move |sorter, _| {
                let Some(state) = weak.upgrade() else { return };
                if state.showing_sort.get() {
                    return;
                }
                let Some(sorter) = sorter.downcast_ref::<gtk::ColumnViewSorter>() else { return };
                let Some(key) = sorter.primary_sort_column().and_then(|column| column.id()).and_then(|id| SortBy::from_code(&id)) else { return };
                let ascending = sorter.primary_sort_order() == gtk::SortType::Ascending;
                state.change(|arrangement| {
                    arrangement.sort_by = key;
                    arrangement.ascending = ascending;
                });
            });
        }
    }

    fn fill_list(&self, arrangement: &Arrangement, albums: Vec<Album>) {
        let store = gio::ListStore::new::<glib::BoxedAnyObject>();
        for album in albums {
            store.append(&glib::BoxedAnyObject::new(album));
        }
        self.list.set_model(Some(&gtk::NoSelection::new(Some(store))));
        // Show the order chosen on its column's heading.
        self.showing_sort.set(true);
        let columns = self.list.columns();
        let column = (0..columns.n_items()).filter_map(|index| columns.item(index).and_downcast::<gtk::ColumnViewColumn>()).find(|column| column.id().as_deref() == Some(arrangement.sort_by.code()));
        self.list.sort_by_column(column.as_ref(), if arrangement.ascending { gtk::SortType::Ascending } else { gtk::SortType::Descending });
        self.showing_sort.set(false);
    }

    fn install_actions(self: &Rc<Self>, page: &adw::NavigationPage) {
        let group = gio::SimpleActionGroup::new();
        let arrangement = self.arrangement.get();
        let stateful = |name: &str, value: &str| gio::SimpleAction::new_stateful(name, Some(glib::VariantTy::STRING), &value.to_variant());
        let actions = [
            stateful("view", arrangement.view.code()),
            stateful("group-by", arrangement.group_by.code()),
            stateful("group-order", order_code(arrangement.groups_ascending)),
            stateful("sort-by", arrangement.sort_by.code()),
            stateful("sort-order", order_code(arrangement.ascending)),
        ];
        for action in actions {
            let weak = Rc::downgrade(self);
            action.connect_change_state(move |action, value| {
                let (Some(state), Some(value)) = (weak.upgrade(), value) else { return };
                action.set_state(value);
                let chosen = value.get::<String>().unwrap_or_default();
                match action.name().as_str() {
                    "view" => state.change(|arrangement| arrangement.view = View::from_code(&chosen).unwrap_or_default()),
                    "group-by" => state.change(|arrangement| *arrangement = arrangement.grouped_by(GroupBy::from_code(&chosen).unwrap_or_default())),
                    "group-order" => state.change(|arrangement| arrangement.groups_ascending = is_ascending(&chosen)),
                    "sort-by" => state.change(|arrangement| *arrangement = arrangement.sorted_by(SortBy::from_code(&chosen).unwrap_or_default())),
                    _ => state.change(|arrangement| arrangement.ascending = is_ascending(&chosen)),
                }
            });
            group.add_action(&action);
        }
        let new_smart = gio::SimpleAction::new("new-smart", None);
        let weak = Rc::downgrade(self);
        new_smart.connect_activate(move |_, _| {
            if let Some(window) = weak.upgrade().and_then(|state| state.window.upgrade()) {
                edit_smart_album(&window, None, false);
            }
        });
        group.add_action(&new_smart);
        // An album card's menu (`card_menu`): open it, share it, its link, and pin or unpin it.
        for name in ["open", "share", "copy-link", "open-link", "pin"] {
            let action = gio::SimpleAction::new(name, Some(glib::VariantTy::STRING));
            let weak = Rc::downgrade(self);
            action.connect_activate(move |action, value| {
                let (Some(state), Some(id)) = (weak.upgrade(), value.and_then(|value| value.get::<String>())) else { return };
                let Some(window) = state.window.upgrade() else { return };
                let Some(album) = state.albums.borrow().iter().find(|album| album.id == id).cloned() else { return };
                match action.name().as_str() {
                    "open" => window.open_album(&album.id, &album.name),
                    "share" => {
                        let again = Rc::downgrade(&state);
                        let changed: Rc<dyn Fn()> = Rc::new(move || {
                            if let Some(state) = again.upgrade() {
                                state.reload();
                            }
                        });
                        crate::sharing::share_album(&window, &album.id, SharePage::Links, Some(changed));
                    }
                    "pin" => {
                        let Some(session) = window.session() else { return };
                        let changes = AlbumChanges { pinned: Some(album.pinned != Some(true)), ..AlbumChanges::default() };
                        let (client, again) = (session.connection.client.clone(), Rc::downgrade(&state));
                        crate::tasks::run(async move { client.update_album(&album.id, &changes).await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| match outcome {
                            Ok(_) => {
                                if let Some(state) = again.upgrade() {
                                    state.reload();
                                }
                                window.refresh_albums();
                            }
                            Err(message) => window.toast(&message),
                        });
                    }
                    name => use_link(&window, &album.id, name == "copy-link"),
                }
            });
            group.add_action(&action);
        }
        // A smart album card's menu (`smart_card_menu`): open it, edit its rules and name, or delete it.
        for name in ["smart-open", "smart-edit", "smart-delete"] {
            let action = gio::SimpleAction::new(name, Some(glib::VariantTy::STRING));
            let weak = Rc::downgrade(self);
            action.connect_activate(move |action, value| {
                let (Some(state), Some(id)) = (weak.upgrade(), value.and_then(|value| value.get::<String>())) else { return };
                let Some(window) = state.window.upgrade() else { return };
                let Some(album) = state.smart.borrow().iter().find(|album| album.id == id).cloned() else { return };
                match action.name().as_str() {
                    "smart-open" => window.open_smart_album(&album),
                    "smart-edit" => edit_smart_album(&window, Some(&album), false),
                    _ => {
                        let again = Rc::downgrade(&state);
                        delete_smart_album(&window, &album, false, move || {
                            if let Some(state) = again.upgrade() {
                                state.refresh_smart();
                            }
                        });
                    }
                }
            });
            group.add_action(&action);
        }
        for (name, folding) in [("expand-all", false), ("collapse-all", true)] {
            let action = gio::SimpleAction::new(name, None);
            let weak = Rc::downgrade(self);
            action.connect_activate(move |_, _| {
                let Some(state) = weak.upgrade() else { return };
                let arrangement = state.arrangement.get();
                let group_by = arrangement.effective_group_by();
                for group in albums::groups(&arrangement, &state.albums.borrow(), state.user_id().as_deref()) {
                    albums::set_collapsed(group_by, &group.id, folding, settings::shared());
                }
                state.render();
            });
            group.add_action(&action);
        }
        page.insert_action_group("albums", Some(&group));
    }
}

/// The View Options menu; Year grouping is left out while sorting by the albums' own dates, which turns it off.
/// An album as a card: its cover and two more of its photos (read as the card first shows), its name, how many and
/// the years they span on the photos, its description over them on hover; the people it is shared with at the photos' foot,
/// with their pictures; and a globe when it has a public link, its address on hover, copied with a click. Files dropped
/// on it are imported into the album.
fn album_card(window: &Window, session: &Session, album: &Album) -> gtk::Box {
    let card = Card::new(&album.name, true);
    let cover: Vec<String> = album.thumbnail_asset_id.iter().cloned().collect();
    card.set_photos(&session.textures, &cover.iter().map(|id| Shown::photo(id)).collect::<Vec<_>>());
    let span = match (album.start_date, album.end_date) {
        (Some(first), Some(last)) => crate::cards::years(chrono::Datelike::year(&first), chrono::Datelike::year(&last)),
        _ => String::new(),
    };
    card.line(&crate::cards::joined(&[text::items(album.asset_count), span]));
    if !album.description.trim().is_empty() {
        card.note(album.description.trim());
    }
    // Whom it is shared with: its owner first when it is another's, then the others, never yourself.
    let me = session.connection.user_id();
    let mut people: Vec<&immich_api::User> = Vec::new();
    if let Some(owner) = album.owner().filter(|owner| Some(owner.id.as_str()) != me) {
        people.push(owner);
    }
    people.extend(album.members.iter().filter(|member| member.role != AlbumRole::Owner && Some(member.user.id.as_str()) != me).map(|member| &member.user));
    for user in people.iter().take(4) {
        card.person(&crate::avatars::avatar(&session.connection.client, user, 26));
    }
    if people.len() > 4 {
        let more = gtk::Label::builder().label(format!("+{}", people.len() - 4)).css_classes(["verso-card-more"]).tooltip_text(and_list(&people.iter().skip(4).map(|user| crate::avatars::name(user)).collect::<Vec<_>>())).build();
        card.person(&more);
    }
    card_menu(&card.root, album, me);
    if album.pinned == Some(true) {
        // Translators: The meaning of the pin on an album's card on the Albums page, and beside its title in the list
        // view: its owner pinned it, so it comes first.
        card.chip_start(&crate::cards::chip(Some("view-pin-symbolic"), None, tr("Pinned")));
    }
    if album.has_shared_link {
        // How far its links reach, once read: the globe, with a padlock when every working link has a password;
        // nothing once they have all expired. The address on hover; a click copies it.
        let globe = crate::cards::chip_button(Audience::Public.icon(), Audience::Public.meaning());
        globe.set_visible(false);
        card.chip_end(&globe);
        let (client, server, id, weak_globe) = (session.connection.client.clone(), session.connection.server.clone(), album.id.clone(), globe.downgrade());
        let address: Rc<RefCell<Option<String>>> = Rc::default();
        let known = address.clone();
        crate::tasks::run(async move { client.shared_links(Some(&id)).await.unwrap_or_default() }, move |links| {
            let now = chrono::Utc::now();
            let working: Vec<_> = links.iter().filter_map(|link| Audience::of_working_link(link, now).map(|reach| (reach, link))).collect();
            let (Some(globe), Some(reach)) = (weak_globe.upgrade(), working.iter().map(|(reach, _)| *reach).max()) else { return };
            let addresses: Vec<String> = working.iter().map(|(_, link)| verso_desktop::shared_links::address(&server, link)).collect();
            globe.set_icon_name(reach.icon());
            globe.set_tooltip_text(Some(&match addresses.as_slice() {
                // Translators: The tooltip of the globe on an album's card, on the Albums page, when the album has one
                // working public link. {reach} is how far it reaches ("Shared publicly", "Shared with a password"),
                // {address} the link's web address.
                [one] => tr("{reach}: {address}. Click to copy the link.").replace("{reach}", &reach.label(0)).replace("{address}", one),
                // Translators: The tooltip of the globe on an album's card, on the Albums page, when the album has
                // several working public links. {reach} is how far they reach ("Shared publicly"), {count} how many
                // links there are, always 2 or more.
                _ => tr_n("{reach} through {count} link. Click to copy the first.", "{reach} through {count} links. Click to copy the first.", addresses.len() as u64)
                    .replace("{reach}", &reach.label(0))
                    .replace("{count}", &addresses.len().to_string()),
            }));
            globe.set_visible(true);
            known.replace(addresses.into_iter().next());
        });
        let weak_window = window.downgrade();
        globe.connect_clicked(move |_| {
            let (Some(window), Some(address)) = (weak_window.upgrade(), address.borrow().clone()) else { return };
            window.clipboard().set_text(&address);
            window.toast(tr("Link copied"));
        });
    }
    // Two more of its photos, once the card shows.
    if album.asset_count > 1 {
        let (client, textures, asked, weak) = (session.connection.client.clone(), session.textures.clone(), Cell::new(false), card.photos.downgrade());
        let query = AssetQuery { album_ids: Some(vec![album.id.clone()]), ..AssetQuery::default() };
        card.root.connect_map(move |_| {
            if asked.replace(true) {
                return;
            }
            let (client, query, textures, weak, cover) = (client.clone(), query.clone(), textures.clone(), weak.clone(), cover.clone());
            crate::tasks::run(async move { client.search_assets(&query, 4, None).await.map(|page| page.assets).unwrap_or_default() }, move |found| {
                let Some(photos) = weak.upgrade() else { return };
                let mut shown = cover;
                for asset in found {
                    if shown.len() < 3 && !shown.contains(&asset.id) {
                        shown.push(asset.id);
                    }
                }
                crate::cards::fill(&photos, &textures, &shown.iter().map(|id| Shown::photo(id)).collect::<Vec<_>>());
            });
        });
    }
    window.take_imports_into(&card.root, &album.id);
    card.root.clone()
}

/// How many albums a group on the Albums page holds, beside its heading.
fn album_count(count: usize) -> String {
    // Translators: How many albums a group holds, beside its heading on the Albums page (Smart Albums, a year, an
    // owner). {count} is the number.
    tr_n("{count} album", "{count} albums", count as u64).replace("{count}", &count.to_string())
}

/// What a smart album's rule looks for, in a line: its words, then each filter as its chip says it.
fn rule_summary(album: &SmartAlbum) -> String {
    let (_, words, filters, _) = searching::from_rule(&album.search);
    let mut facts = vec![if words.is_empty() { String::new() } else { format!("“{words}”") }];
    facts.extend(filters.chips(|text| tr(text).to_owned()).into_iter().map(|(_, label)| label));
    crate::cards::joined(&facts)
}

/// A smart album as a card: the first photos its search finds (read as the card first shows), its name, what it
/// looks for, and its symbol in the corner.
fn smart_card(session: &Session, album: &SmartAlbum) -> gtk::Box {
    let card = Card::new(&album.name, true);
    card.set_photos(&session.textures, &[]);
    card.line(&rule_summary(album));
    card.chip_end(&crate::cards::chip(Some(SMART_ICON), None, tr("Smart Album")));
    smart_card_menu(&card.root, album);
    if let Some(source) = searching::smart_album_source(album) {
        let (client, textures, asked, weak) = (session.connection.client.clone(), session.textures.clone(), Cell::new(false), card.photos.downgrade());
        card.root.connect_map(move |_| {
            if asked.replace(true) {
                return;
            }
            let (client, source, textures, weak) = (client.clone(), source.clone(), textures.clone(), weak.clone());
            let read = async move {
                match source {
                    Source::Search(query) => client.search_assets(&query, 3, None).await.map(|page| page.assets.into_iter().map(|asset| asset.id).collect()).unwrap_or_default(),
                    Source::Smart(query, _) => client.smart_search(&query, 3).await.map(|found| found.into_iter().map(|asset| asset.id).collect()).unwrap_or_default(),
                    _ => Vec::<String>::new(),
                }
            };
            crate::tasks::run(read, move |found| {
                if let Some(photos) = weak.upgrade() {
                    crate::cards::fill(&photos, &textures, &found.iter().map(|id| Shown::photo(id)).collect::<Vec<_>>());
                }
            });
        });
    }
    card.root.clone()
}

/// A smart album card's menu, on a right click: Open, Edit Smart Album… and Delete Smart Album….
fn smart_card_menu(card: &gtk::Box, album: &SmartAlbum) {
    let menu = gio::Menu::new();
    let items = [
        (tr("Open"), "smart-open"),
        // Translators: An item in a smart album's menu (on its card on the Albums page, and on its own page) that opens
        // the dialog of its name and what it searches for.
        (tr("Edit Smart Album…"), "smart-edit"),
        // Translators: An item in a smart album's menu (on its card on the Albums page, and on its own page) that
        // deletes it after asking; the photos it shows stay in the library.
        (tr("Delete Smart Album…"), "smart-delete"),
    ];
    for (label, action) in items {
        let entry = gio::MenuItem::new(Some(label), None);
        entry.set_action_and_target_value(Some(&format!("albums.{action}")), Some(&album.id.to_variant()));
        menu.append_item(&entry);
    }
    let popover = gtk::PopoverMenu::from_model(Some(&menu));
    popover.set_parent(card);
    popover.set_has_arrow(false);
    // Beside the pointer, as the photo menu opens (`pages::popup_menu`).
    popover.set_position(gtk::PositionType::Right);
    popover.set_valign(gtk::Align::Start);
    let click = gtk::GestureClick::builder().button(gtk::gdk::BUTTON_SECONDARY).build();
    let weak = popover.downgrade();
    click.connect_pressed(move |_, _, x, y| {
        if let Some(popover) = weak.upgrade() {
            popover.set_pointing_to(Some(&gtk::gdk::Rectangle::new(x as i32, y as i32, 1, 1)));
            popover.popup();
        }
    });
    card.add_controller(click);
}

/// The filters dialog for a smart album, with its name, words and order: a new one (`album` none), which opens once
/// saved, or one to edit, which opens again (in place of the page shown, from its own page: `in_place`).
fn edit_smart_album(window: &Window, album: Option<&SmartAlbum>, in_place: bool) {
    let Some(session) = window.session() else { return };
    let account = account_key(&session);
    let (filters, rule) = match album {
        Some(album) => {
            let (mode, text, filters, order) = searching::from_rule(&album.search);
            (filters, SmartRule { id: Some(album.id.clone()), name: album.name.clone(), mode, text, order })
        }
        None => (Filters::default(), SmartRule { id: None, name: String::new(), mode: Mode::Context, text: String::new(), order: Order::NewestFirst }),
    };
    let weak_window = window.downgrade();
    let apply: Apply = Rc::new(move |filters, rule| {
        let (Some(window), Some(rule)) = (weak_window.upgrade(), rule) else { return true };
        let kept = searching::rule(rule.mode, &rule.text, &filters, rule.order);
        match searching::save_smart_album(settings::shared(), &account, rule.id.as_deref(), &rule.name, kept) {
            Ok(id) => {
                if let Some(saved) = searching::smart_albums(settings::shared(), &account).into_iter().find(|album| album.id == id) {
                    if in_place {
                        window.replace_shown_page(&smart_album_page(&window, &saved));
                    } else {
                        window.open_smart_album(&saved);
                    }
                }
                true
            }
            Err(why) => {
                window.toast(refused(why));
                false
            }
        }
    });
    filters_dialog(window, filters, Some(rule), apply);
}

/// Delete a smart album after asking; its photos stay where they are. From its own page (`leave`), back from it.
fn delete_smart_album(window: &Window, album: &SmartAlbum, leave: bool, then: impl Fn() + 'static) {
    let Some(session) = window.session() else { return };
    let (account, id, weak_window) = (account_key(&session), album.id.clone(), window.downgrade());
    // Translators: The heading of the dialog that asks before a smart album is deleted. {name} is the smart album's
    // name.
    let heading = tr("Delete “{name}”?").replace("{name}", &album.name);
    // Translators: The body of the dialog that asks before a smart album (a search kept on this computer) is deleted.
    let body = tr("The smart album goes from this computer. The photos it shows stay in your library.");
    crate::dialogs::confirm(window, &heading, body, tr("Delete"), true, move || {
        searching::delete_smart_album(settings::shared(), &account, &id);
        if let (true, Some(window)) = (leave, weak_window.upgrade()) {
            window.pop_page();
        }
        then();
    });
}

/// A smart album's page: what its search finds, read anew each time it opens, under what it looks for; Edit Smart
/// Album… and Delete Smart Album… in its menu.
pub fn smart_album_page(window: &Window, album: &SmartAlbum) -> adw::NavigationPage {
    let source = searching::smart_album_source(album).unwrap_or(Source::Tiles { tiles: Vec::new(), by_month: false });
    // Translators: The heading of a smart album's page when its search finds no photos.
    let mut spec = Spec::new(&album.name, source, Kind::Plain).empty(tr("No Photos Match"), SMART_ICON);
    let menu = gio::Menu::new();
    menu.append(Some(tr("Edit Smart Album…")), Some("page.edit-smart"));
    menu.append(Some(tr("Delete Smart Album…")), Some("page.delete-smart"));
    spec.menu = Some(menu);
    let edit = gio::SimpleAction::new("edit-smart", None);
    let (weak_window, kept) = (window.downgrade(), album.clone());
    edit.connect_activate(move |_, _| {
        if let Some(window) = weak_window.upgrade() {
            edit_smart_album(&window, Some(&kept), true);
        }
    });
    let delete = gio::SimpleAction::new("delete-smart", None);
    let (weak_window, kept) = (window.downgrade(), album.clone());
    delete.connect_activate(move |_, _| {
        if let Some(window) = weak_window.upgrade() {
            delete_smart_album(&window, &kept, true, || {});
        }
    });
    spec.actions = vec![edit, delete];
    let looks_for = gtk::Box::builder().spacing(6).css_classes(["dim-label"]).margin_top(6).margin_bottom(6).margin_start(12).margin_end(12).build();
    looks_for.append(&gtk::Image::from_icon_name(SMART_ICON));
    looks_for.append(&gtk::Label::builder().label(rule_summary(album)).xalign(0.0).wrap(true).build());
    spec.above = Some(looks_for.upcast());
    let (page, _) = pages::grid_page(window, spec);
    page.set_tag(Some(&format!("smart-album:{}", album.id)));
    page
}

/// An album card's menu, on a right click: Open, Share…, and Copy Link and Open Link when it has a link; Pin Album or
/// Unpin Album for its owner, where the server keeps pins (Immich v4).
fn card_menu(card: &gtk::Box, album: &Album, me: Option<&str>) {
    let menu = gio::Menu::new();
    let item = |menu: &gio::Menu, label: &str, action: &str| {
        let entry = gio::MenuItem::new(Some(label), None);
        entry.set_action_and_target_value(Some(&format!("albums.{action}")), Some(&album.id.to_variant()));
        menu.append_item(&entry);
    };
    let opening = gio::Menu::new();
    item(&opening, tr("Open"), "open");
    menu.append_section(None, &opening);
    let sharing = gio::Menu::new();
    item(&sharing, tr("Share…"), "share");
    if album.has_shared_link {
        item(&sharing, tr("Copy Link"), "copy-link");
        item(&sharing, tr("Open Link"), "open-link");
    }
    menu.append_section(None, &sharing);
    if let Some(pinned) = album.pinned.filter(|_| me.is_some() && album.owner().map(|owner| owner.id.as_str()) == me) {
        let pinning = gio::Menu::new();
        if pinned {
            // Translators: An item in an album card's menu on the Albums page, for its owner, that unpins the album: it
            // no longer comes first.
            item(&pinning, tr("Unpin Album"), "pin");
        } else {
            // Translators: An item in an album card's menu on the Albums page, for its owner, that pins the album: it
            // comes first on the Albums page, for everyone the album is shared with too.
            item(&pinning, tr("Pin Album"), "pin");
        }
        menu.append_section(None, &pinning);
    }
    let popover = gtk::PopoverMenu::from_model(Some(&menu));
    popover.set_parent(card);
    popover.set_has_arrow(false);
    // Beside the pointer, as the photo menu opens (`pages::popup_menu`).
    popover.set_position(gtk::PositionType::Right);
    popover.set_valign(gtk::Align::Start);
    let click = gtk::GestureClick::builder().button(gtk::gdk::BUTTON_SECONDARY).build();
    let weak = popover.downgrade();
    click.connect_pressed(move |_, _, x, y| {
        if let Some(popover) = weak.upgrade() {
            popover.set_pointing_to(Some(&gtk::gdk::Rectangle::new(x as i32, y as i32, 1, 1)));
            popover.popup();
        }
    });
    card.add_controller(click);
}

/// An album's first link still working: copied, or opened in the browser.
fn use_link(window: &Window, album_id: &str, copy: bool) {
    let Some(session) = window.session() else { return };
    let (client, server, id, shown) = (session.connection.client.clone(), session.connection.server.clone(), album_id.to_owned(), window.clone());
    crate::tasks::run(async move { client.shared_links(Some(&id)).await.unwrap_or_default() }, move |links| {
        let now = chrono::Utc::now();
        let Some(link) = links.iter().find(|link| Audience::of_working_link(link, now).is_some()) else {
            // Translators: A toast after Copy Link or Open Link in an album card's menu, when every public link of the
            // album has expired.
            return shown.toast(tr("None of its links works any more"));
        };
        let address = verso_desktop::shared_links::address(&server, link);
        if copy {
            shown.clipboard().set_text(&address);
            shown.toast(tr("Link copied"));
        } else {
            gtk::UriLauncher::new(&address).launch(Some(&shown), gio::Cancellable::NONE, |_| {});
        }
    });
}

fn options_menu(arrangement: &Arrangement) -> gio::Menu {
    let menu = gio::Menu::new();
    let section = |items: &[(&str, &str)], action: &str| {
        let part = gio::Menu::new();
        for (label, target) in items {
            part.append(Some(label), Some(&format!("albums.{action}::{target}")));
        }
        part
    };
    let views = [
        // Translators: A choice under View in the Albums page's View Options menu: the albums as cards, each with some
        // of its photos.
        (tr("Covers"), View::Covers.code()),
        // Translators: A choice under View in the Albums page's View Options menu: the albums as rows of a table.
        (tr("List"), View::List.code()),
    ];
    // Translators: A heading in the Albums page's View Options menu, over the choices Covers and List.
    menu.append_section(Some(tr("View")), &section(&views, "view"));
    // Translators: Ascending, a choice in the Albums page's View Options menu, under Group Order and under Album
    // Order: smallest or oldest first, A to Z.
    let ascending = tr("Ascending");
    // Translators: Descending, a choice in the Albums page's View Options menu, under Group Order and under Album
    // Order: largest or newest first, Z to A.
    let descending = tr("Descending");
    if arrangement.view == View::Covers {
        // Translators: A choice under Group By in the Albums page's View Options menu: the albums in one group, not
        // grouped.
        let mut groupings = vec![(tr("No Grouping"), GroupBy::None.code())];
        if arrangement.allows(GroupBy::Year) {
            // Translators: A choice under Group By in the Albums page's View Options menu: the albums grouped by the
            // year of their photos.
            groupings.push((tr("Year"), GroupBy::Year.code()));
        }
        groupings.push((tr("Owner"), GroupBy::Owner.code()));
        // Translators: A heading in the Albums page's View Options menu, over how the albums are grouped (No
        // Grouping, Year, Owner).
        menu.append_section(Some(tr("Group By")), &section(&groupings, "group-by"));
        if arrangement.effective_group_by() != GroupBy::None {
            // Translators: A heading in the Albums page's View Options menu, over the order the groups of albums come
            // in (Ascending, Descending).
            menu.append_section(Some(tr("Group Order")), &section(&[(ascending, "asc"), (descending, "desc")], "group-order"));
            let fold = gio::Menu::new();
            // Translators: An item in the Albums page's View Options menu that opens every folded group of albums.
            fold.append(Some(tr("Expand All Groups")), Some("albums.expand-all"));
            // Translators: An item in the Albums page's View Options menu that folds every group of albums away, leaving
            // their headings.
            fold.append(Some(tr("Collapse All Groups")), Some("albums.collapse-all"));
            menu.append_section(None, &fold);
        }
    }
    let keys: Vec<(&str, &str)> = sort_labels().iter().map(|(key, label)| (*label, key.code())).collect();
    menu.append_section(Some(tr("Sort By")), &section(&keys, "sort-by"));
    // Translators: A heading in the Albums page's View Options menu, over the order the albums come in within each
    // group (Ascending, Descending), by the key chosen under Sort By.
    menu.append_section(Some(tr("Album Order")), &section(&[(ascending, "asc"), (descending, "desc")], "sort-order"));
    menu
}
