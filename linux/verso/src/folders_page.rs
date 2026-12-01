//! The Folders page: the server's folders that hold the originals, as Immich's folder view has them, as cards (`cards`)
//! as the Albums page shows albums. A card shows a folder's newest photos, or its first subfolders' covers, its name,
//! and how many folders and items it holds (`verso_core::folders`, which works them out for the Mac and the iPhone
//! too). A folder with folders in it opens a page of their cards, its own photos first as a card of their own; one
//! without opens its photos. A card reads its folders' photos once it comes into view, a few folders at a time, and the
//! session keeps what each holds (`FolderContents`), so a folder is read once however many cards show it.

use std::cell::RefCell;
use std::collections::HashMap;
use std::rc::Rc;
use std::sync::Arc;

use adw::prelude::*;
use gtk::glib;
use immich_api::Client;
use verso_core::folders::{self, Folder, FolderPhoto, FolderSummary, FolderTree};
use verso_core::names::caseless;
use verso_desktop::library::Source;
use verso_desktop::text;
use verso_linux::i18n::tr;

use crate::cards::{Card, Shown};
use crate::collections::{add_card, card_page, CardPage};
use crate::pages::{self, Kind, Spec};
use crate::window::Window;

/// The most cards a page of folders shows; a server can have tens of thousands of folders.
const FOLDER_CARDS: usize = 400;
/// How many folders are read at once: a folder's answer is every photo in it, which may be thousands.
const READS_AT_ONCE: usize = 4;
/// How far below the view a card starts reading, so the next line of cards is ready as it scrolls in.
const READ_AHEAD: f32 = 400.0;

/// What runs once a folder is read.
type Then = Box<dyn FnOnce()>;
/// What a card does to read its folders.
type Read = Box<dyn Fn()>;

/// What the session's folders hold, read as their cards come into view and kept for the session.
pub struct FolderContents {
    read: RefCell<HashMap<String, Rc<FolderSummary>>>,
    /// What waits for a folder being read, by its path.
    waiting: RefCell<HashMap<String, Vec<Then>>>,
    turns: Arc<tokio::sync::Semaphore>,
}

impl FolderContents {
    pub fn new() -> Rc<FolderContents> {
        Rc::new(FolderContents { read: RefCell::default(), waiting: RefCell::default(), turns: Arc::new(tokio::sync::Semaphore::new(READS_AT_ONCE)) })
    }

    /// What the folder at `path` holds, once read.
    fn summary(&self, path: &str) -> Option<Rc<FolderSummary>> {
        self.read.borrow().get(path).cloned()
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
                Some(folders::summary(assets.iter().map(FolderPhoto::from), None))
            },
            move |summary| {
                let Some(contents) = weak.upgrade() else { return };
                if let Some(summary) = summary {
                    contents.read.borrow_mut().insert(path.clone(), Rc::new(summary));
                }
                let waiting = contents.waiting.borrow_mut().remove(&path).unwrap_or_default();
                for then in waiting {
                    then();
                }
            },
        );
    }
}

/// The cards of one page that have not read their folders yet: each reads once it is in view, or nearly.
struct InView {
    scrolled: gtk::ScrolledWindow,
    waiting: RefCell<Vec<(glib::WeakRef<gtk::Widget>, Read)>>,
}

impl InView {
    /// Watch `scrolled`: its scrolling, and its cards laid out anew (a new size, a search, the window's).
    fn watch(scrolled: &gtk::ScrolledWindow) -> Rc<InView> {
        let in_view = Rc::new(InView { scrolled: scrolled.clone(), waiting: RefCell::default() });
        let adjustment = scrolled.vadjustment();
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
        in_view
    }

    fn add(&self, card: &impl IsA<gtk::Widget>, read: impl Fn() + 'static) {
        self.waiting.borrow_mut().push((card.upcast_ref::<gtk::Widget>().downgrade(), Box::new(read)));
    }

    /// Start the reads of the cards in view, or within `READ_AHEAD` below it.
    fn check(&self) {
        let height = self.scrolled.height() as f32;
        if height <= 0.0 {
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
            if bounds.y() + bounds.height() < 0.0 || bounds.y() > height + READ_AHEAD {
                return true;
            }
            due.push(std::mem::replace(read, Box::new(|| {})));
            false
        });
        for read in due {
            read();
        }
    }
}

pub fn folders_page(window: &Window) -> adw::NavigationPage {
    let cards = folder_cards_page(tr("Folders"));
    cards.empty.set_description(Some(tr("The folders on the server that hold your originals, as Immich's folder view shows them.")));
    let Some(session) = window.session() else { return cards.page };
    let client = session.connection.client.clone();
    let weak_window = window.downgrade();
    let page = Rc::new(cards);
    let shown = page.clone();
    crate::tasks::run(async move { client.folder_paths().await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| {
        let Some(window) = weak_window.upgrade() else { return };
        match outcome {
            Ok(paths) => {
                let tree = Rc::new(FolderTree::new(&paths, caseless));
                let start = tree.start().to_owned();
                shown.stack.set_visible_child_name(if paths.is_empty() { "empty" } else { "cards" });
                fill(&window, &shown, &tree, &start, tr("Folders"));
            }
            Err(message) => {
                shown.stack.set_visible_child_name("empty");
                window.load_failed(&message);
            }
        }
    });
    page.page.clone()
}

/// A card page of folders, its size the zoom's, as the other card pages are.
fn folder_cards_page(title: &str) -> CardPage {
    let cards = card_page(title, tr("No Folders"), "folder-symbolic");
    cards.page.add_css_class("verso-card-page");
    cards.header.pack_start(&crate::cards::zoom_buttons());
    cards.flow.set_max_children_per_line(5);
    cards.flow.add_css_class("verso-cards");
    cards
}

/// The cards of the folder at `path` (`""` for the top): its own photos first where it has any, then the folders in
/// it. The header names it, with its path under the name.
fn fill(window: &Window, cards: &CardPage, tree: &Rc<FolderTree>, path: &str, title: &str) {
    let inside = tree.folders_in(path);
    let subtitle = if inside.len() > FOLDER_CARDS {
        tr("The first {count} of {total} folders").replace("{count}", &FOLDER_CARDS.to_string()).replace("{total}", &inside.len().to_string())
    } else {
        path.to_owned()
    };
    cards.header.set_title_widget(Some(&adw::WindowTitle::new(title, &subtitle)));
    let in_view = InView::watch(&cards.scrolled);
    if let Some(folder) = tree.folder(path).filter(|folder| folder.has_photos) {
        let photos_title = tr("Photos in This Folder");
        let card = folder_card(window, &in_view, photos_title, folder, true);
        let (weak_window, folder_path, name) = (window.downgrade(), folder.path.clone(), folder.name.clone());
        add_card(&cards.flow, &card, photos_title, move || {
            if let Some(window) = weak_window.upgrade() {
                window.push_page(&pages::grid_page(&window, Spec::new(&name, Source::Folder(folder_path.clone()), Kind::Plain)).0);
            }
        });
    }
    for folder in inside.into_iter().take(FOLDER_CARDS) {
        let card = folder_card(window, &in_view, &folder.name, folder, false);
        let (weak_window, tree, folder_path, name, opens_photos) = (window.downgrade(), tree.clone(), folder.path.clone(), folder.name.clone(), folder.subfolders.is_empty());
        add_card(&cards.flow, &card, &folder.name, move || {
            let Some(window) = weak_window.upgrade() else { return };
            if opens_photos {
                // Only photos inside: open them at once.
                window.push_page(&pages::grid_page(&window, Spec::new(&name, Source::Folder(folder_path.clone()), Kind::Plain)).0);
                return;
            }
            let page = folder_cards_page(&name);
            page.stack.set_visible_child_name("cards");
            fill(&window, &page, &tree, &folder_path, &name);
            window.push_page(&page.page);
        });
    }
    // The cards read what they show once laid out in view; the session's folders read before show at once.
    let weak = Rc::downgrade(&in_view);
    glib::idle_add_local_once(move || {
        if let Some(in_view) = weak.upgrade() {
            in_view.check();
        }
    });
    // The page keeps its watcher for as long as it lives.
    let kept = RefCell::new(Some(in_view));
    cards.page.connect_destroy(move |_| {
        kept.borrow_mut().take();
    });
}

/// A folder as a card: its newest photos, or its first subfolders' covers (`Folder::cover_from`), a folder's symbol
/// until they are read; its name, and how many folders and items it holds. `own_photos` makes it the card of the
/// folder's own photos, which shows those alone.
fn folder_card(window: &Window, in_view: &Rc<InView>, title: &str, folder: &Folder, own_photos: bool) -> gtk::Box {
    let card = Card::new(title, true);
    card.root.set_tooltip_text(Some(&folder.path));
    let line = card.line("");
    let Some(session) = window.session() else { return card.root };
    let cover_from: Vec<String> = if own_photos { vec![folder.path.clone()] } else { folder.cover_from.clone() };
    let subfolders = if own_photos { 0 } else { folder.subfolders.len() };
    let (own, contents, textures) = (folder.has_photos.then(|| folder.path.clone()), session.folders.clone(), session.textures.clone());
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
    let (client, contents) = (session.connection.client.clone(), session.folders.clone());
    in_view.add(&card.root, move || {
        for path in &cover_from {
            let show = show.clone();
            contents.read(&client, path, move || show());
        }
    });
    card.root.clone()
}

/// What a folder's card says it holds: "3 folders · 120 items", either alone, or nothing for an item count not read
/// yet.
fn facts(subfolders: usize, items: Option<usize>) -> String {
    let folders = match subfolders {
        0 => String::new(),
        1 => tr("1 folder").to_owned(),
        count => tr("{count} folders").replace("{count}", &count.to_string()),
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
