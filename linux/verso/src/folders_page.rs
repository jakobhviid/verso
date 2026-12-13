//! The Folders page: the server's folders that hold the originals, as Immich's folder view has them, as cards (`cards`)
//! as the Albums page shows albums. A card shows a folder's newest photos, or its first subfolders' covers, its name,
//! and how many folders and items it holds (`verso_core::folders`, which works them out for the Mac and the iPhone
//! too); a folder that holds folders has a folder's sign in its corner. A folder with folders in it opens a page of
//! their cards, its own photos first as a card of their own; one without opens its photos. A card reads its folders'
//! photos once it comes into view, a few folders at a time, and the session keeps what each holds (`FolderContents`),
//! so a folder is read once however many cards show it.
//!
//! View Options orders the cards by name, A to Z or Z to A, at every level (`folders.order`). A photo on a folder's
//! page can be the folder's cover (Use as Folder Cover), kept on this computer for the account
//! (`verso_desktop::folders`); every card on screen that takes its photos from the folder shows it at once, and the
//! folder's card offers Use Automatic Cover. Search finds folders by name from the same tree (`CardRow`,
//! `open_folder`).

use std::cell::RefCell;
use std::collections::HashMap;
use std::rc::{Rc, Weak};
use std::sync::Arc;

use adw::prelude::*;
use gtk::{gio, glib};
use immich_api::Client;
use verso_core::folders::{self, Folder, FolderPhoto, FolderSummary, FolderTree};
use verso_desktop::folders::{self as kept, Order};
use verso_desktop::library::Source;
use verso_desktop::{settings, text};
use verso_linux::i18n::{tr, tr_n};

use crate::cards::{Card, Shown};
use crate::collections::{add_card, card_page};
use crate::pages::{self, Kind, Spec};
use crate::window::Window;

/// The most cards a page of folders shows; a server can have tens of thousands of folders.
const FOLDER_CARDS: usize = 400;
/// How many folders are read at once: a folder's answer is every photo in it, which may be thousands.
const READS_AT_ONCE: usize = 4;
/// How far beyond the view a card starts reading, so the next line of cards is ready as it scrolls in.
const READ_AHEAD: f32 = 400.0;
/// The sign in the corner of a folder that holds folders.
const HOLDS_FOLDERS: &str = "folder-symbolic";

/// What runs once a folder is read.
type Then = Box<dyn FnOnce()>;
/// What a card does to read its folders.
type Read = Box<dyn Fn()>;
/// What waits for the server's folders.
type WithTree = Box<dyn FnOnce(Option<Rc<FolderTree>>)>;
/// A card made: the folders it takes its photos from, and what shows them anew, held weakly.
type Follower = (Vec<String>, Weak<dyn Fn()>);

/// What the session's folders hold, read as their cards come into view and kept for the session; the server's
/// folders, read once for the Folders page and Search; and the covers chosen for them.
pub struct FolderContents {
    /// The account's key, which its chosen covers are kept by.
    account: String,
    read: RefCell<HashMap<String, Rc<FolderSummary>>>,
    /// The photos directly in each folder read, so a cover chosen sums the folder up again without reading it again.
    photos: RefCell<HashMap<String, Rc<Vec<FolderPhoto>>>>,
    /// What waits for a folder being read, by its path.
    waiting: RefCell<HashMap<String, Vec<Then>>>,
    turns: Arc<tokio::sync::Semaphore>,
    /// The cards made, each with the folders it takes its photos from, so a cover chosen shows at once.
    cards: RefCell<Vec<Follower>>,
    /// The server's folders, as Immich lists them (`GET /view/folder/unique-paths`).
    paths: RefCell<Option<Rc<Vec<String>>>>,
    /// Their tree in the order chosen, made from `paths` when first needed.
    tree: RefCell<Option<Rc<FolderTree>>>,
    /// What waits for the paths being read, for Search.
    waiting_for_tree: RefCell<Option<Vec<WithTree>>>,
}

impl FolderContents {
    pub fn new(account: String) -> Rc<FolderContents> {
        Rc::new(FolderContents {
            account,
            read: RefCell::default(),
            photos: RefCell::default(),
            waiting: RefCell::default(),
            turns: Arc::new(tokio::sync::Semaphore::new(READS_AT_ONCE)),
            cards: RefCell::default(),
            paths: RefCell::default(),
            tree: RefCell::default(),
            waiting_for_tree: RefCell::default(),
        })
    }

    /// What the folder at `path` holds, once read.
    fn summary(&self, path: &str) -> Option<Rc<FolderSummary>> {
        self.read.borrow().get(path).cloned()
    }

    /// The photo chosen as the cover of the folder at `path`, if one is.
    fn cover(&self, path: &str) -> Option<String> {
        kept::cover(settings::shared(), &self.account, path)
    }

    /// Choose the photo of `id` as the cover of the folder at `path` (none: the automatic cover), and show it on the
    /// cards that take their photos from the folder.
    pub fn set_cover(&self, path: &str, id: Option<&str>) {
        kept::set_cover(settings::shared(), &self.account, path, id);
        let photos = self.photos.borrow().get(path).cloned();
        if let Some(photos) = photos {
            self.read.borrow_mut().insert(path.to_owned(), Rc::new(folders::summary(photos.iter().cloned(), id)));
        }
        let shown: Vec<Rc<dyn Fn()>> = {
            let mut cards = self.cards.borrow_mut();
            cards.retain(|(_, show)| show.strong_count() > 0);
            cards.iter().filter(|(from, _)| from.iter().any(|folder| folder == path)).filter_map(|(_, show)| show.upgrade()).collect()
        };
        for show in shown {
            show();
        }
    }

    /// Show a card's photos anew, through `show`, whenever a cover is chosen for one of the folders it takes them from.
    fn follow(&self, cover_from: &[String], show: &Rc<dyn Fn()>) {
        self.cards.borrow_mut().push((cover_from.to_vec(), Rc::downgrade(show)));
    }

    /// Read the folder at `path`, unless it is read or being read, then run `then`: also when the read failed, which
    /// leaves the folder to be read again by the next card that shows it.
    fn read(self: &Rc<Self>, client: &Client, path: &str, then: impl FnOnce() + 'static) {
        if self.read.borrow().contains_key(path) {
            return then();
        }
        if let Some(waiting) = self.waiting.borrow_mut().get_mut(path) {
            waiting.push(Box::new(then));
            return;
        }
        self.waiting.borrow_mut().insert(path.to_owned(), vec![Box::new(then)]);
        let (client, turns, asked, path, weak) = (client.clone(), self.turns.clone(), path.to_owned(), path.to_owned(), Rc::downgrade(self));
        crate::tasks::run(
            async move {
                let _turn = turns.acquire_owned().await.ok()?;
                let assets = client.folder_assets(&asked).await.ok()?;
                Some(assets.iter().map(FolderPhoto::from).collect::<Vec<_>>())
            },
            move |photos| {
                let Some(contents) = weak.upgrade() else { return };
                if let Some(photos) = photos {
                    let summary = folders::summary(photos.iter().cloned(), contents.cover(&path).as_deref());
                    contents.read.borrow_mut().insert(path.clone(), Rc::new(summary));
                    contents.photos.borrow_mut().insert(path.clone(), Rc::new(photos));
                }
                let waiting = contents.waiting.borrow_mut().remove(&path).unwrap_or_default();
                for then in waiting {
                    then();
                }
            },
        );
    }

    /// Keep the server's folders as just read, and their tree in the order chosen.
    fn set_paths(&self, paths: Vec<String>) -> Rc<FolderTree> {
        self.paths.replace(Some(Rc::new(paths)));
        self.tree.replace(None);
        self.tree().unwrap_or_default()
    }

    /// The server's folders as a tree in the order chosen, once read.
    fn tree(&self) -> Option<Rc<FolderTree>> {
        if let Some(tree) = self.tree.borrow().as_ref() {
            return Some(tree.clone());
        }
        let paths = self.paths.borrow().clone()?;
        let order = kept::load_order(settings::shared());
        let tree = Rc::new(FolderTree::new(&paths, |first, second| order.compare(first, second)));
        self.tree.replace(Some(tree.clone()));
        Some(tree)
    }

    /// Make the tree again in the order just chosen.
    fn reorder(&self) {
        self.tree.replace(None);
    }

    /// The server's folders as a tree, read once if no page has read them yet; none when they could not be read.
    pub fn with_tree(self: &Rc<Self>, client: &Client, then: impl FnOnce(Option<Rc<FolderTree>>) + 'static) {
        if let Some(tree) = self.tree() {
            return then(Some(tree));
        }
        if let Some(waiting) = self.waiting_for_tree.borrow_mut().as_mut() {
            waiting.push(Box::new(then));
            return;
        }
        self.waiting_for_tree.replace(Some(vec![Box::new(then)]));
        let (client, weak) = (client.clone(), Rc::downgrade(self));
        crate::tasks::run(async move { client.folder_paths().await.ok() }, move |paths| {
            let Some(contents) = weak.upgrade() else { return };
            let tree = paths.map(|paths| contents.set_paths(paths));
            let waiting = contents.waiting_for_tree.take().unwrap_or_default();
            for then in waiting {
                then(tree.clone());
            }
        });
    }
}

/// The cards of one page or row that have not read their folders yet: each reads once it is in view, or nearly.
struct InView {
    scrolled: gtk::ScrolledWindow,
    waiting: RefCell<Vec<(glib::WeakRef<gtk::Widget>, Read)>>,
}

impl InView {
    /// Watch `scrolled`: its scrolling either way, and its cards laid out anew (a new size, a search, the window's).
    fn watch(scrolled: &gtk::ScrolledWindow) -> Rc<InView> {
        let in_view = Rc::new(InView { scrolled: scrolled.clone(), waiting: RefCell::default() });
        for adjustment in [scrolled.vadjustment(), scrolled.hadjustment()] {
            let weak = Rc::downgrade(&in_view);
            adjustment.connect_value_changed(move |_| {
                if let Some(in_view) = weak.upgrade() {
                    in_view.check();
                }
            });
            let weak = Rc::downgrade(&in_view);
            adjustment.connect_changed(move |_| {
                if let Some(in_view) = weak.upgrade() {
                    in_view.check();
                }
            });
        }
        in_view
    }

    fn add(&self, card: &impl IsA<gtk::Widget>, read: impl Fn() + 'static) {
        self.waiting.borrow_mut().push((card.upcast_ref::<gtk::Widget>().downgrade(), Box::new(read)));
    }

    /// Forget the cards of a page made anew.
    fn clear(&self) {
        self.waiting.borrow_mut().clear();
    }

    /// Start the reads of the cards in view, or within `READ_AHEAD` beyond it.
    fn check(&self) {
        let (width, height) = (self.scrolled.width() as f32, self.scrolled.height() as f32);
        if height <= 0.0 || width <= 0.0 {
            return;
        }
        let mut due: Vec<Read> = Vec::new();
        self.waiting.borrow_mut().retain_mut(|(card, read)| {
            let Some(card) = card.upgrade() else { return false };
            // A card not laid out yet, or filtered out by the search, waits.
            if card.width() == 0 || !card.is_drawable() {
                return true;
            }
            let Some(bounds) = card.compute_bounds(&self.scrolled) else { return true };
            let off_vertically = bounds.y() + bounds.height() < 0.0 || bounds.y() > height + READ_AHEAD;
            let off_sideways = bounds.x() + bounds.width() < 0.0 || bounds.x() > width + READ_AHEAD;
            if off_vertically || off_sideways {
                return true;
            }
            due.push(std::mem::replace(read, Box::new(|| {})));
            false
        });
        for read in due {
            read();
        }
    }

    /// Check once the cards just added are laid out; the session's folders read before show at once.
    fn check_soon(self: &Rc<Self>) {
        let weak = Rc::downgrade(self);
        glib::idle_add_local_once(move || {
            if let Some(in_view) = weak.upgrade() {
                in_view.check();
            }
        });
    }
}

/// A page of folders' cards: the top's, or a folder's that holds folders.
struct FolderPage {
    window: glib::WeakRef<Window>,
    flow: gtk::FlowBox,
    header: adw::HeaderBar,
    stack: gtk::Stack,
    /// The folder whose cards it shows, `None` for the Folders page itself, which starts where the tree does.
    path: Option<String>,
    title: String,
    in_view: Rc<InView>,
    /// The tree its cards were made from: another (the order changed, or the folders were read again) makes them
    /// again as the page shows.
    tree: RefCell<Option<Rc<FolderTree>>>,
    order: gio::SimpleAction,
}

impl FolderPage {
    /// A card page of folders, its size the zoom's, as the other card pages are, with View Options' order.
    fn new(window: &Window, title: &str, path: Option<String>) -> (adw::NavigationPage, Rc<FolderPage>) {
        let cards = card_page(
            title,
            // Translators: The heading on the Folders page, or a folder's page, when it has no folders to show.
            tr("No Folders"),
            "folder-symbolic",
        );
        cards.page.add_css_class("verso-card-page");
        cards.header.pack_start(&crate::cards::zoom_buttons());
        cards.flow.set_max_children_per_line(5);
        cards.flow.add_css_class("verso-cards");
        let options = gio::Menu::new();
        let orders = gio::Menu::new();
        let order_labels = [
            // Translators: An item under Order in the View Options menu of the Folders page: folders by name,
            // alphabetically.
            (Order::Name, tr("Name A to Z")),
            // Translators: An item under Order in the View Options menu of the Folders page: folders by name, in
            // reverse alphabetical order.
            (Order::NameReversed, tr("Name Z to A")),
        ];
        for (order, label) in order_labels {
            orders.append(Some(label), Some(&format!("folders.order::{}", order.code())));
        }
        // Translators: A heading in a page's View Options menu (Folders, a photo grid), over the orders the page can
        // show its items in; on the search page, the title of the row and the tooltip of the button that choose
        // the order of the results. A noun.
        options.append_section(Some(tr("Order")), &orders);
        cards.header.pack_end(
            &gtk::MenuButton::builder()
                .icon_name("view-sort-descending-symbolic")
                // Translators: The tooltip of the button in a page's header (a photo grid, Albums, People, Folders,
                // Shared Links, Duplicates) that opens a menu of what the page shows and in which order.
                .tooltip_text(tr("View Options"))
                .menu_model(&options)
                .build(),
        );
        let order = gio::SimpleAction::new_stateful("order", Some(glib::VariantTy::STRING), &kept::load_order(settings::shared()).code().to_variant());
        let actions = gio::SimpleActionGroup::new();
        actions.add_action(&order);
        cards.page.insert_action_group("folders", Some(&actions));
        let state = Rc::new(FolderPage {
            window: window.downgrade(),
            flow: cards.flow.clone(),
            header: cards.header.clone(),
            stack: cards.stack.clone(),
            path,
            title: title.to_owned(),
            in_view: InView::watch(&cards.scrolled),
            tree: RefCell::default(),
            order: order.clone(),
        });
        let weak = Rc::downgrade(&state);
        order.connect_change_state(move |action, value| {
            let (Some(state), Some(chosen)) = (weak.upgrade(), value.and_then(|value| value.get::<String>()).and_then(|code| Order::from_code(&code))) else { return };
            action.set_state(&chosen.code().to_variant());
            kept::save_order(chosen, settings::shared());
            if let Some(session) = state.window.upgrade().and_then(|window| window.session()) {
                session.folders.reorder();
            }
            state.again();
        });
        // A page shown again follows an order chosen on a page above it.
        let weak = Rc::downgrade(&state);
        cards.page.connect_showing(move |_| {
            if let Some(state) = weak.upgrade() {
                state.again();
            }
        });
        // The page keeps its state for as long as it lives.
        let kept_state = RefCell::new(Some(state.clone()));
        cards.page.connect_destroy(move |_| {
            kept_state.borrow_mut().take();
        });
        (cards.page, state)
    }

    /// Make the cards again where the tree is not the one they were made from: in another order, say.
    fn again(self: &Rc<Self>) {
        self.order.set_state(&kept::load_order(settings::shared()).code().to_variant());
        let Some(window) = self.window.upgrade() else { return };
        let Some(session) = window.session() else { return };
        let mine = self.tree.borrow().clone();
        let (Some(mine), Some(current)) = (mine, session.folders.tree()) else { return };
        if !Rc::ptr_eq(&mine, &current) {
            self.fill(&current);
        }
    }

    /// The cards of the folder the page shows (the tree's start for the Folders page): its own photos first where it
    /// has any, then the folders in it. The header names it, with its path under the name.
    fn fill(self: &Rc<Self>, tree: &Rc<FolderTree>) {
        let Some(window) = self.window.upgrade() else { return };
        self.tree.replace(Some(tree.clone()));
        self.in_view.clear();
        self.flow.remove_all();
        let path = self.path.clone().unwrap_or_else(|| tree.start().to_owned());
        let inside = tree.folders_in(&path);
        let subtitle = if inside.len() > FOLDER_CARDS {
            // Translators: The subtitle under a folder's name in the header of its page, when it holds more folders
            // than the page shows. {count} is how many it shows (400), {total} how many there are (650).
            tr_n("The first {count} of {total} folders", "The first {count} of {total} folders", inside.len() as u64)
                .replace("{count}", &FOLDER_CARDS.to_string())
                .replace("{total}", &inside.len().to_string())
        } else {
            path.clone()
        };
        self.header.set_title_widget(Some(&adw::WindowTitle::new(&self.title, &subtitle)));
        if let Some(folder) = tree.folder(&path).filter(|folder| folder.has_photos) {
            // Translators: The title of the first card on a folder's page, which opens the photos the folder holds
            // itself (not those in its subfolders).
            let photos_title = tr("Photos in This Folder");
            let (weak_window, shown) = (window.downgrade(), folder.clone());
            let open: Rc<dyn Fn()> = Rc::new(move || {
                if let Some(window) = weak_window.upgrade() {
                    window.push_page(&folder_photos_page(&window, &shown));
                }
            });
            let card = folder_card(&window, &self.in_view, photos_title, folder, true, open.clone());
            add_card(&self.flow, &card, photos_title, move || open());
        }
        for folder in inside.into_iter().take(FOLDER_CARDS) {
            let (weak_window, tree, shown) = (window.downgrade(), tree.clone(), folder.clone());
            let open: Rc<dyn Fn()> = Rc::new(move || {
                if let Some(window) = weak_window.upgrade() {
                    open_folder(&window, &tree, &shown);
                }
            });
            let card = folder_card(&window, &self.in_view, &folder.name, folder, false, open.clone());
            add_card(&self.flow, &card, &folder.name, move || open());
        }
        self.in_view.check_soon();
    }
}

pub fn folders_page(window: &Window) -> adw::NavigationPage {
    let (page, state) = FolderPage::new(window, tr("Folders"), None);
    let empty = state.stack.child_by_name("empty").and_downcast::<adw::StatusPage>();
    if let Some(empty) = empty {
        empty.set_description(Some(
            // Translators: The text under "No Folders" on the Folders page, saying what the page would show.
            tr("The folders on the server that hold your originals, as Immich's folder view shows them."),
        ));
    }
    let Some(session) = window.session() else { return page };
    let (client, contents) = (session.connection.client.clone(), session.folders.clone());
    let weak_window = window.downgrade();
    crate::tasks::run(async move { client.folder_paths().await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| {
        let Some(window) = weak_window.upgrade() else { return };
        match outcome {
            Ok(paths) => {
                state.stack.set_visible_child_name(if paths.is_empty() { "empty" } else { "cards" });
                let tree = contents.set_paths(paths);
                state.fill(&tree);
            }
            Err(message) => {
                state.stack.set_visible_child_name("empty");
                window.load_failed(&message);
            }
        }
    });
    page
}

/// Open a folder as the Folders page does: one with folders in it as a page of their cards, one without as its photos.
pub fn open_folder(window: &Window, tree: &Rc<FolderTree>, folder: &Folder) {
    if folder.subfolders.is_empty() {
        window.push_page(&folder_photos_page(window, folder));
        return;
    }
    let (page, state) = FolderPage::new(window, &folder.name, Some(folder.path.clone()));
    state.stack.set_visible_child_name("cards");
    state.fill(tree);
    window.push_page(&page);
}

/// A folder's own photos, where each can be its cover.
fn folder_photos_page(window: &Window, folder: &Folder) -> adw::NavigationPage {
    let kind = Kind::Folder { path: folder.path.clone() };
    pages::grid_page(window, Spec::new(&folder.name, Source::Folder(folder.path.clone()), kind)).0
}

/// A folder as a card: its newest photos (the chosen cover first), or its first subfolders' covers
/// (`Folder::cover_from`), a folder's symbol until they are read; its name, and how many folders and items it holds; a
/// folder's sign in its corner when it holds folders. `own_photos` makes it the card of the folder's own photos, which
/// shows those alone. Its menu opens it (`open`), and offers Use Automatic Cover while a cover is chosen.
fn folder_card(window: &Window, in_view: &Rc<InView>, title: &str, folder: &Folder, own_photos: bool, open: Rc<dyn Fn()>) -> gtk::Box {
    let card = Card::new(title, true);
    card.root.set_tooltip_text(Some(&folder.path));
    let line = card.line("");
    let subfolders = if own_photos { 0 } else { folder.subfolders.len() };
    if subfolders > 0 {
        card.chip_end(&crate::cards::chip(
            Some(HOLDS_FOLDERS),
            None,
            // Translators: The tooltip of the small folder sign in the corner of a folder's card, when the folder
            // holds other folders.
            tr("Holds Folders"),
        ));
    }
    let Some(session) = window.session() else { return card.root };
    let own = folder.has_photos.then(|| folder.path.clone());
    card_menu(&card.root, open, &session.folders, own.clone());
    let cover_from: Vec<String> = if own_photos { vec![folder.path.clone()] } else { folder.cover_from.clone() };
    let (contents, textures) = (session.folders.clone(), session.textures.clone());
    let (photos, line) = (card.photos.downgrade(), line.downgrade());
    let shown_from = cover_from.clone();
    let show: Rc<dyn Fn()> = Rc::new(move || {
        let (Some(photos), Some(line)) = (photos.upgrade(), line.upgrade()) else { return };
        let summaries: Vec<Option<Rc<FolderSummary>>> = shown_from.iter().map(|path| contents.summary(path)).collect();
        let shown = folders::card_photos(&summaries.iter().map(Option::as_deref).collect::<Vec<_>>());
        crate::cards::fill_or(&photos, &textures, &shown.iter().map(|id| Shown::photo(id)).collect::<Vec<_>>(), "folder-symbolic");
        let items = own.as_deref().and_then(|path| contents.summary(path)).map(|summary| summary.count);
        crate::cards::say(&line, &facts(subfolders, items));
    });
    show();
    session.folders.follow(&cover_from, &show);
    let (client, contents, reading) = (session.connection.client.clone(), session.folders.clone(), show.clone());
    in_view.add(&card.root, move || {
        for path in &cover_from {
            let show = reading.clone();
            contents.read(&client, path, move || show());
        }
    });
    // The card keeps what shows its photos for as long as it lives; the session follows it weakly.
    let kept_show = RefCell::new(Some(show));
    card.root.connect_destroy(move |_| {
        kept_show.borrow_mut().take();
    });
    card.root.clone()
}

/// A folder card's menu, on a right click: Open, and Use Automatic Cover while a photo is chosen as the cover of the
/// folder whose own photos it shows (`own`).
fn card_menu(card: &gtk::Box, open: Rc<dyn Fn()>, contents: &Rc<FolderContents>, own: Option<String>) {
    let actions = gio::SimpleActionGroup::new();
    let opening = gio::SimpleAction::new("open", None);
    opening.connect_activate(move |_, _| open());
    actions.add_action(&opening);
    let automatic = gio::SimpleAction::new("automatic-cover", None);
    let (weak, path) = (Rc::downgrade(contents), own.clone());
    automatic.connect_activate(move |_, _| {
        if let (Some(contents), Some(path)) = (weak.upgrade(), path.as_deref()) {
            contents.set_cover(path, None);
        }
    });
    actions.add_action(&automatic);
    card.insert_action_group("folder", Some(&actions));
    let menu = gio::Menu::new();
    let popover = gtk::PopoverMenu::from_model(Some(&menu));
    popover.set_parent(card);
    popover.set_has_arrow(false);
    // Beside the pointer, as the photo menu opens (`pages::popup_menu`).
    popover.set_position(gtk::PositionType::Right);
    popover.set_valign(gtk::Align::Start);
    let click = gtk::GestureClick::builder().button(gtk::gdk::BUTTON_SECONDARY).build();
    let (weak_popover, weak_contents) = (popover.downgrade(), Rc::downgrade(contents));
    click.connect_pressed(move |_, _, x, y| {
        let Some(popover) = weak_popover.upgrade() else { return };
        menu.remove_all();
        let opening = gio::Menu::new();
        // Translators: The item in the right-click menu of a photo, an album's card or a folder's card that opens it.
        // A verb.
        opening.append(Some(tr("Open")), Some("folder.open"));
        menu.append_section(None, &opening);
        let chosen = own.as_deref().zip(weak_contents.upgrade()).is_some_and(|(path, contents)| contents.cover(path).is_some());
        if chosen {
            let covering = gio::Menu::new();
            // Translators: An item in the right-click menu of a folder's card whose cover photo was chosen by hand,
            // which goes back to the newest photos as its cover.
            covering.append(Some(tr("Use Automatic Cover")), Some("folder.automatic-cover"));
            menu.append_section(None, &covering);
        }
        popover.set_pointing_to(Some(&gtk::gdk::Rectangle::new(x as i32, y as i32, 1, 1)));
        popover.popup();
    });
    card.add_controller(click);
}

/// A row of folders' cards that scrolls sideways, each reading its photos as it comes into view: Search's folders.
pub struct CardRow {
    scrolled: gtk::ScrolledWindow,
    flow: gtk::FlowBox,
    in_view: Rc<InView>,
}

impl CardRow {
    pub fn new() -> CardRow {
        let flow = crate::cards::flow();
        flow.set_halign(gtk::Align::Start);
        // In line with the results' photos below.
        flow.set_margin_start(12);
        flow.set_margin_end(12);
        flow.set_margin_bottom(6);
        let scrolled = gtk::ScrolledWindow::builder().child(&flow).vscrollbar_policy(gtk::PolicyType::Never).propagate_natural_height(true).build();
        let in_view = InView::watch(&scrolled);
        CardRow { scrolled, flow, in_view }
    }

    pub fn widget(&self) -> &gtk::ScrolledWindow {
        &self.scrolled
    }

    /// Show `found`'s cards, each opening its folder as the Folders page does.
    pub fn show(&self, window: &Window, tree: &Rc<FolderTree>, found: &[&Folder]) {
        self.in_view.clear();
        self.flow.remove_all();
        self.scrolled.hadjustment().set_value(0.0);
        // One line, as long as the folders found.
        let line = found.len().max(1) as u32;
        self.flow.set_min_children_per_line(line);
        self.flow.set_max_children_per_line(line);
        for folder in found {
            let (weak_window, tree, shown) = (window.downgrade(), tree.clone(), (*folder).clone());
            let open: Rc<dyn Fn()> = Rc::new(move || {
                if let Some(window) = weak_window.upgrade() {
                    open_folder(&window, &tree, &shown);
                }
            });
            let card = folder_card(window, &self.in_view, &folder.name, folder, false, open.clone());
            add_card(&self.flow, &card, &folder.name, move || open());
        }
        self.in_view.check_soon();
    }
}

/// How many folders Search shows as cards above its results, and among the suggestions while typing.
pub const SEARCH_CARDS: usize = 12;
pub const SEARCH_SUGGESTIONS: usize = 5;

/// What a folder's card says it holds: "3 folders · 120 items", either alone, or nothing for an item count not read
/// yet.
fn facts(subfolders: usize, items: Option<usize>) -> String {
    let folders = match subfolders {
        0 => String::new(),
        // Translators: How many folders a folder holds, on its card, beside how many items it holds ("3 folders ·
        // 120 items"). {count} is the number.
        count => tr_n("{count} folder", "{count} folders", count as u64).replace("{count}", &count.to_string()),
    };
    let items = items.filter(|count| *count > 0).map(|count| text::items(count as u64)).unwrap_or_default();
    crate::cards::joined(&[folders, items])
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_folder_says_what_it_holds() {
        assert_eq!(facts(3, Some(120)), "3 folders · 120 items");
        assert_eq!(facts(1, None), "1 folder");
        assert_eq!(facts(0, Some(1)), "1 item");
        assert_eq!(facts(2, Some(0)), "2 folders");
        assert_eq!(facts(0, None), "");
    }
}
