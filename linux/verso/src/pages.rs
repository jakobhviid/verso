//! A page of photos: the grid under a header with its title and count, a view menu (thumbnail size, squares), a
//! selection mode with its action bar, and a right-click menu. What can be done depends on the page: an album's
//! photos can be removed from it, the trash's restored or deleted for good, the archive's unarchived.
//!
//! The pages that open at their newest photos, as Photos' library, have them at the end `grid.newestEnd` chooses
//! (`opens_at_newest`); the others read down from the top in their Order. While the months run on without headings,
//! the subtitle says the days of the photos in view, and the count at the end the page opens at.

use std::cell::{Cell, RefCell};
use std::rc::Rc;

use adw::prelude::*;
use gtk::{gio, glib};
use verso_desktop::actions;
use verso_desktop::library::{Source, Tile};
use verso_desktop::photo_menu::Offers;
use verso_core::links::ImmichItem;
use verso_linux::i18n::{to_translate, tr, tr_in, tr_n};
use verso_linux::to_translate_in;

use crate::dialogs::{self, AlbumChoice};
use crate::grid::{Grid, Move};
use verso_core::grid_options::{Arrangement, GridPage, MediaType, Order, Show, SortBy};
use verso_core::welcome::NewestEnd;
use verso_desktop::arrangement as page_options;
use verso_desktop::settings;
use crate::overview::{Mode, Overview};
use crate::window::Window;

/// What kind of page it is, which decides what its photos offer.
#[derive(Clone, Debug, PartialEq)]
pub enum Kind {
    Library,
    Favorites,
    Album { id: String },
    Person { id: String },
    Archive,
    Trash,
    Locked,
    /// Search results, a place, a memory: photos from elsewhere, nothing page-specific.
    Plain,
    /// A folder's own photos on the server (`folders_page`), each of which can be its cover.
    Folder { path: String },
    /// A partner's library: theirs to change, so only looked at and downloaded.
    Partner,
    /// A link to chosen photos (`links_page::link_page`): its photos, which can be taken out of it.
    Link { id: String },
}

impl Kind {
    /// What the page's photos are inside, for links that open a photo where it was seen.
    pub fn within(&self) -> Option<ImmichItem> {
        match self {
            Kind::Album { id } => Some(ImmichItem::Album(id.clone())),
            Kind::Person { id } => Some(ImmichItem::Person(id.clone())),
            _ => None,
        }
    }

    pub fn album_id(&self) -> Option<&str> {
        match self {
            Kind::Album { id } => Some(id),
            _ => None,
        }
    }

    /// The folder whose own photos the page shows.
    pub fn folder_path(&self) -> Option<&str> {
        match self {
            Kind::Folder { path } => Some(path),
            _ => None,
        }
    }

    pub fn link_id(&self) -> Option<&str> {
        match self {
            Kind::Link { id } => Some(id),
            _ => None,
        }
    }
}

/// A page to make: its title, where its photos come from, its kind, and what it says when empty.
pub struct Spec {
    pub title: String,
    pub source: Source,
    pub kind: Kind,
    pub empty_title: String,
    pub empty_icon: &'static str,
    /// The page's own menu items, above the view options (an album's Rename, say).
    pub menu: Option<gio::Menu>,
    /// Actions for that menu, in the `page` group.
    pub actions: Vec<gio::SimpleAction>,
    /// The page's view options (favorites only, media type, sort, order), remembered as this page's.
    pub page: Option<GridPage>,
    /// Buttons of the page's own in the header (Assign Location's button, say).
    pub buttons: Vec<gtk::Widget>,
    /// What shows above the photos (an album's header, say).
    pub above: Option<gtk::Widget>,
    /// What the empty page offers (an empty album's Add Photos, say).
    pub empty_child: Option<gtk::Widget>,
}

impl Spec {
    pub fn new(title: &str, source: Source, kind: Kind) -> Spec {
        Spec {
            title: title.to_owned(),
            source,
            kind,
            // Translators: The heading a page of photos (a photo grid) shows when it has no photos at all.
            empty_title: tr("No Photos").to_owned(),
            empty_icon: "image-x-generic-symbolic",
            menu: None,
            actions: Vec::new(),
            page: None,
            buttons: Vec::new(),
            above: None,
            empty_child: None,
        }
    }

    /// The page offers view options, remembered as `page`'s.
    pub fn arranged(mut self, page: GridPage) -> Spec {
        self.page = Some(page);
        self
    }

    pub fn empty(mut self, title: &str, icon: &'static str) -> Spec {
        self.empty_title = title.to_owned();
        self.empty_icon = icon;
        self
    }
}

/// An empty album's or link's Add Photos: a pill under the empty page's title (`page.add-photos`).
pub fn add_photos_button() -> gtk::Button {
    gtk::Button::builder()
        .child(
            &adw::ButtonContent::builder()
                .icon_name("verso-add-photos-symbolic")
                // Translators: The button on an empty album's or shared link's page, and the item in its menu and the
                // tooltip of its header button, that opens a picker to add photos to it.
                .label(tr("Add Photos…"))
                .build(),
        )
        .action_name("page.add-photos")
        .halign(gtk::Align::Center)
        .css_classes(["pill", "suggested-action"])
        .build()
}

/// The selection's actions for a kind of page: (action, label, icon), in the action bar's order.
/// The labels are the buttons' tooltips, translated where they show.
fn selection_actions(kind: &Kind) -> Vec<(&'static str, &'static str, &'static str)> {
    match kind {
        Kind::Trash => vec![
            // Translators: The tooltip of a button in the bar at the foot of Recently Deleted while photos are
            // selected, and the item in their right-click menu, that brings them back out of the trash.
            ("restore", to_translate("Restore"), "edit-undo-symbolic"),
            // Translators: The tooltip of a button in the bar at the foot of Recently Deleted while photos are
            // selected, and the button of the dialog that asks before deleting photos from Immich for good.
            ("delete-forever", to_translate("Delete Forever"), "user-trash-full-symbolic"),
        ],
        // Translators: The tooltip of a button in the bar at the foot of a photo grid while photos are selected, which
        // downloads their originals; also the button of the dialog where one picks the folder to download them to.
        Kind::Partner => vec![("download", to_translate("Download"), "folder-download-symbolic")],
        Kind::Locked => vec![
            // Translators: The tooltip of a button in the bar at the foot of the Locked Folder while photos are
            // selected, and the item in their right-click menu, that puts them back in the library.
            ("unlock", to_translate("Move Out of the Locked Folder"), "changes-allow-symbolic"),
            ("download", to_translate("Download"), "folder-download-symbolic"),
            // Translators: The tooltip of a button in the bar at the foot of a photo grid while photos are selected,
            // and the button of the dialog that asks before moving photos to Recently Deleted.
            ("trash", to_translate("Move to Trash"), "user-trash-symbolic"),
        ],
        Kind::Archive => vec![
            // Translators: The tooltip of the heart button in the bar at the foot of a photo grid while photos are
            // selected, and the item in their right-click menu, which makes them favorites (or not, when ticked).
            ("favorite", to_translate("Favorite"), "verso-heart-symbolic"),
            // Translators: The tooltip of a button in the bar at the foot of a photo grid while photos are selected,
            // which asks for an album and adds the photos to it.
            ("add-to-album", to_translate("Add to Album"), "list-add-symbolic"),
            // Translators: The tooltip of a button in the bar at the foot of the Archive while photos are selected,
            // and the item in their right-click menu, that bring them back from the Archive to the library. A verb.
            ("unarchive", to_translate("Unarchive"), "mail-send-receive-symbolic"),
            ("download", to_translate("Download"), "folder-download-symbolic"),
            ("trash", to_translate("Move to Trash"), "user-trash-symbolic"),
        ],
        Kind::Album { .. } => vec![
            ("favorite", to_translate("Favorite"), "verso-heart-symbolic"),
            ("add-to-album", to_translate("Add to Album"), "list-add-symbolic"),
            // Translators: The tooltip of a button in the bar at the foot of an album's page while photos are
            // selected, and the item in their right-click menu, that take them out of the album (not the library).
            ("remove-from-album", to_translate("Remove from Album"), "list-remove-symbolic"),
            ("download", to_translate("Download"), "folder-download-symbolic"),
            ("trash", to_translate("Move to Trash"), "user-trash-symbolic"),
        ],
        // A link's photos are the library's: taken out of the link, never trashed from it.
        Kind::Link { .. } => vec![
            ("favorite", to_translate("Favorite"), "verso-heart-symbolic"),
            ("add-to-album", to_translate("Add to Album"), "list-add-symbolic"),
            // Translators: The tooltip of a button in the bar at the foot of a shared link's page while photos are
            // selected, and the item in their right-click menu, that take them out of the public link.
            ("remove-from-link", to_translate("Remove from Link"), "list-remove-symbolic"),
            ("download", to_translate("Download"), "folder-download-symbolic"),
        ],
        _ => vec![
            ("favorite", to_translate("Favorite"), "verso-heart-symbolic"),
            ("add-to-album", to_translate("Add to Album"), "list-add-symbolic"),
            // Translators: The tooltip of a button in the bar at the foot of a photo grid while photos are selected: it
            // moves them to Immich's Archive, out of the library's view. A verb.
            ("archive", to_translate_in!("verb", "Archive"), "folder-symbolic"),
            ("download", to_translate("Download"), "folder-download-symbolic"),
            ("trash", to_translate("Move to Trash"), "user-trash-symbolic"),
        ],
    }
}

/// The photo menu: a right click on photos in a grid (`prefix` "selection", the selection's actions), or on the photo
/// open in the viewer ("viewer", `in_viewer`, which leaves out Open and the stacks' items), built as it opens with what
/// `offers` says applies to those photos there (`verso_desktop::photo_menu`): the account's own photos are changed,
/// a partner's or another album member's are looked at, Archive or Unarchive go by the photos, Show in All Photos or
/// Show in Archive by where the one photo lives, and an album's items by the account's part in it. The Mac gallery's
/// items in its order, short enough for GNOME's guidelines (twelve items on the Library, the edits in one submenu):
/// open and look; the links; what keeps photos (favorite, albums, sharing, stacks); edits, tags and export; then what
/// takes them out of view, Move to Trash… last. It opens beside the pointer (`popup_menu`), so it shows whole.
pub fn photo_menu(kind: &Kind, prefix: &str, in_viewer: bool, offers: &Offers) -> gio::Menu {
    let menu = gio::Menu::new();
    let part_of = |items: &[(&str, &str)]| {
        let part = gio::Menu::new();
        for (label, action) in items {
            part.append(Some(label), Some(&format!("{prefix}.{action}")));
        }
        part
    };
    let section = |items: &[(&str, &str)]| {
        if !items.is_empty() {
            menu.append_section(None, &part_of(items));
        }
    };
    let submenu = |label: &str, items: &[(&str, &str)]| gio::MenuItem::new_submenu(Some(label), &part_of(items));
    // A stack's items, shown only while their action is enabled: a stack's cover alone selected.
    let shown_when_enabled = |part: &gio::Menu, label: &str, action: &str| {
        let item = gio::MenuItem::new(Some(label), Some(&format!("{prefix}.{action}")));
        item.set_attribute_value("hidden-when", Some(&"action-disabled".to_variant()));
        part.append_item(&item);
    };
    // No Info here, as on the Mac: the viewer's Info button and Ctrl+I open it.
    let mut looking = Vec::new();
    if !in_viewer {
        looking.push((tr("Open"), "open"));
    }
    if offers.show_in_library {
        // Translators: An item in the right-click menu of a photo on a page other than the Library (an album, a
        // search), and in the viewer's menu and the slideshow's buttons, that shows the photo where it is among all
        // the library's photos (the All Photos view).
        looking.push((tr("Show in All Photos"), "show-in-library"));
    }
    if offers.show_in_archive {
        // Translators: An item in the right-click menu of an archived photo on a page other than the Archive (an
        // album, a search), and in the viewer's menu, that shows the photo where it is in the Archive.
        looking.push((tr("Show in Archive"), "show-in-archive"));
    }
    section(&looking);
    let download_items = [
        // Translators: An item in the right-click menu of photos (and of the Export submenu in it) that downloads their
        // original files to a folder the user picks.
        (tr("Download Originals…"), "download"),
        // Translators: An item in the right-click menu of photos (and of the Export submenu in it) that downloads them
        // to a folder the user picks, the HEIC, HEIF and AVIF photos among them made into JPEG files and the rest as
        // their originals. JPEG is a name.
        (tr("Download as JPEG…"), "download-jpeg"),
        // Translators: An item in the right-click menu of photos (and of the Export submenu in it) that downloads them
        // as one ZIP archive.
        (tr("Download as ZIP…"), "zip"),
    ];
    if *kind == Kind::Trash {
        let mut leaving = Vec::new();
        if offers.restore {
            leaving.push((tr("Restore"), "restore"));
        }
        if offers.delete_forever {
            // Translators: An item in the right-click menu of photos in Recently Deleted, and in the viewer's menu
            // there, that asks before deleting them from Immich for good.
            leaving.push((tr("Delete Forever…"), "delete-forever"));
        }
        section(&leaving);
        return menu;
    }
    let links = gio::Menu::new();
    if offers.one_photo_links {
        if *kind == Kind::Partner {
            links.append_item(&submenu(tr("Show In"), &[(tr("Immich"), "open-in-immich")]));
            links.append(Some(tr("Copy Immich Link")), Some(&format!("{prefix}.copy-link")));
        } else {
            crate::crosslink::append(&links, "asset", prefix);
        }
    }
    if links.n_items() > 0 {
        menu.append_section(None, &links);
    }
    let keeping = gio::Menu::new();
    if offers.favorite {
        // One item, ticked when every photo selected is a favorite, as the bar's heart (`favorited`).
        keeping.append(Some(tr("Favorite")), Some(&format!("{prefix}.favorited")));
    }
    if offers.add_to_album {
        // Translators: An item in the right-click menu of photos, and in the viewer's menu, that asks for an album and
        // adds the photos to it.
        keeping.append(Some(tr("Add to Album…")), Some(&format!("{prefix}.add-to-album")));
    }
    // The Locked Folder beside the albums, as a place photos are put (Immich's own Add to offers both), and away from
    // Archive and Move to Trash, which take photos out of sight.
    if offers.lock {
        // Translators: An item in the right-click menu of photos that asks before moving them to the Locked Folder,
        // which hides them behind a PIN code.
        keeping.append(Some(tr("Move to the Locked Folder…")), Some(&format!("{prefix}.lock")));
    }
    if offers.unlock {
        keeping.append(Some(tr("Move Out of the Locked Folder")), Some(&format!("{prefix}.unlock")));
    }
    let mut own = Vec::new();
    if offers.remove_from_album {
        own.push((tr("Remove from Album"), "remove-from-album"));
    }
    if offers.album_cover {
        // Translators: An item in the right-click menu of a photo on an album's page that makes it the photo on the
        // album's card.
        own.push((tr("Use as Album Cover"), "cover"));
    }
    if offers.remove_from_link {
        own.push((tr("Remove from Link"), "remove-from-link"));
    }
    if offers.folder_cover {
        // Translators: An item in the right-click menu of a photo on a folder's page that makes it the photo on the
        // folder's card.
        own.push((tr("Use as Folder Cover"), "folder-cover"));
    }
    for (label, action) in own {
        keeping.append(Some(label), Some(&format!("{prefix}.{action}")));
    }
    if offers.share_link {
        let share_items = [
            // Translators: An item in the Share submenu of photos' right-click menu that makes a new public link to
            // the photos, which anyone with the link can open.
            (tr("Create Public Link…"), "share-link"),
            // Translators: An item in the Share submenu of photos' right-click menu that adds the photos to a public
            // link made before, after asking which.
            (tr("Add to Public Link…"), "add-to-link"),
        ];
        keeping.append_item(&submenu(
            // Translators: A submenu in the right-click menu of photos, holding ways to share them by public link.
            // A verb.
            tr("Share"),
            &share_items,
        ));
    }
    if offers.stack && !in_viewer {
        // Translators: An item in the right-click menu of two or more photos that stacks them: they show as one photo,
        // the first on top, as in Immich.
        keeping.append(Some(tr("Stack Together")), Some(&format!("{prefix}.stack")));
    }
    if !in_viewer && offers.favorite {
        // A stack's cover, alone selected: its photos, or each photo on its own again, as the Mac's Browse Stack.
        // Translators: An item in the right-click menu of a stack's photo (the one that shows for the stack) that
        // shows every photo in the stack.
        shown_when_enabled(&keeping, tr("Open Stack"), "open-stack");
        // Translators: An item in the right-click menu of a stack's photo, and in a stack's page's menu, that ends the
        // stack, so each of its photos shows on its own again.
        shown_when_enabled(&keeping, tr("Unstack"), "unstack");
    }
    if keeping.n_items() > 0 {
        menu.append_section(None, &keeping);
    }
    let changing = gio::Menu::new();
    if offers.date_and_place {
        let edits = gio::Menu::new();
        edits.append_section(
            None,
            &part_of(&[
                // Translators: An item in the Edit submenu of photos' right-click menu that opens a dialog to change or
                // shift when they were taken.
                (tr("Adjust Date and Time…"), "date"),
                // Translators: An item in the Edit submenu of photos' right-click menu that opens a map to set where
                // they were taken.
                (tr("Set the Place…"), "place"),
            ]),
        );
        if offers.rotate_and_crop {
            edits.append_section(
                None,
                &part_of(&[
                    // Translators: An item in the Edit submenu of photos' right-click menu, and in the viewer's menu,
                    // that turns them a quarter turn to the left (counterclockwise).
                    (tr("Rotate Left"), "rotate-left"),
                    // Translators: An item in the Edit submenu of photos' right-click menu, and in the viewer's menu,
                    // that turns them a quarter turn to the right (clockwise).
                    (tr("Rotate Right"), "rotate-right"),
                    // Translators: An item in the Edit submenu of a photo's right-click menu, and in the viewer's menu,
                    // that opens the photo to cut it to a smaller frame.
                    (tr("Crop…"), "crop"),
                ]),
            );
        }
        // Translators: A submenu in the right-click menu of photos, holding what changes them: their date and place,
        // turning and cropping. A verb, as a button that starts editing.
        changing.append_submenu(Some(tr("Edit")), &edits);
    }
    if offers.tags {
        let tag_items = [
            // Translators: An item in the Tags submenu of photos' right-click menu that asks for a tag and puts it on
            // the photos.
            (tr("Add Tag…"), "add-tag"),
            // Translators: An item in the Tags submenu of photos' right-click menu that asks for a tag and takes it
            // off the photos.
            (tr("Remove Tag…"), "remove-tag"),
        ];
        changing.append_item(&submenu(tr("Tags"), &tag_items));
    }
    // Translators: A submenu in the right-click menu of photos, holding the ways to download them. A verb.
    changing.append_item(&submenu(tr("Export"), &download_items));
    menu.append_section(None, &changing);
    let mut leaving = Vec::new();
    if offers.archive {
        // Translators: An item in the right-click menu of photos: it moves them to Immich's Archive. A verb.
        leaving.push((tr_in("verb", "Archive"), "archive"));
    }
    if offers.unarchive {
        leaving.push((tr("Unarchive"), "unarchive"));
    }
    if offers.trash {
        // Translators: The last item in the right-click menu of photos, which asks before
        // moving them to Recently Deleted.
        leaving.push((tr("Move to Trash…"), "trash"));
    }
    section(&leaving);
    menu
}

/// Whether photos archived or unarchived on a page of `kind` leave it: the Library, the Archive and a person's page
/// show one visibility; an album, Favorites and searches show both.
pub fn archived_leave(kind: &Kind) -> bool {
    matches!(kind, Kind::Library | Kind::Archive | Kind::Person { .. })
}

/// What the photo menu offers for the grid's selection on its page (`verso_desktop::photo_menu`).
fn offered(window: &Window, grid: &Grid, kind: &Kind) -> Offers {
    verso_desktop::photo_menu::offers(&grid.selected_tiles(), &window.menu_context(kind))
}

/// The selection's actions enabled where the rule offers them, so the bar's buttons dim and the keys act alike. A
/// stack's items take a stack's cover alone selected (`stack_cover`).
fn enable_offered(actions: &gio::SimpleActionGroup, offers: &Offers, stack_cover: bool) {
    let rule = [
        ("favorite", offers.favorite),
        ("unfavorite", offers.favorite),
        ("favorited", offers.favorite),
        ("add-to-album", offers.add_to_album),
        ("share-link", offers.share_link),
        ("add-to-link", offers.share_link),
        ("stack", offers.stack),
        ("open-stack", stack_cover),
        ("unstack", stack_cover && offers.favorite),
        ("date", offers.date_and_place),
        ("place", offers.date_and_place),
        ("rotate-left", offers.rotate_and_crop),
        ("rotate-right", offers.rotate_and_crop),
        ("crop", offers.rotate_and_crop),
        ("add-tag", offers.tags),
        ("remove-tag", offers.tags),
        ("archive", offers.archive),
        ("unarchive", offers.unarchive),
        ("lock", offers.lock),
        ("unlock", offers.unlock),
        ("trash", offers.trash),
        ("restore", offers.restore),
        ("delete-forever", offers.delete_forever),
        ("show-in-library", offers.show_in_library),
        ("show-in-archive", offers.show_in_archive),
        ("cover", offers.album_cover),
        ("remove-from-album", offers.remove_from_album),
        ("folder-cover", offers.folder_cover),
        ("remove-from-link", offers.remove_from_link),
        ("copy-link", offers.one_photo_links),
        ("open-in-immich", offers.one_photo_links),
        ("show-in", offers.one_photo_links),
    ];
    for (name, enabled) in rule {
        if let Some(action) = actions.lookup_action(name).and_downcast::<gio::SimpleAction>() {
            action.set_enabled(enabled);
        }
    }
}

/// Open `menu` at a right click at `x`, `y` in `widget`: beside the pointer, its top at the pointer, as menus open on
/// the Mac. Placed so, GTK slides it up or down to show it whole where it would not fit below the pointer; placed
/// under it, GTK only flips it above or shrinks it to scroll, and a long menu hid its last items, Move to Trash among
/// them. It hangs from the page, which holds the menu's actions and lays its popovers out: hung from a grid's row, a
/// widget of Verso's own that does not, GTK kept it shorter than its items and scrolled them, by as much as a third.
pub fn popup_menu(widget: &impl IsA<gtk::Widget>, menu: &gio::MenuModel, x: f64, y: f64) {
    let widget = widget.as_ref();
    let page = widget.ancestor(adw::NavigationPage::static_type());
    let point = page.as_ref().and_then(|page| widget.compute_point(page, &gtk::graphene::Point::new(x as f32, y as f32)));
    let (host, x, y): (gtk::Widget, f64, f64) = match (page, point) {
        (Some(page), Some(point)) => (page, f64::from(point.x()), f64::from(point.y())),
        _ => (widget.clone(), x, y),
    };
    let popover = gtk::PopoverMenu::from_model(Some(menu));
    popover.set_parent(&host);
    popover.set_has_arrow(false);
    popover.set_position(gtk::PositionType::Right);
    popover.set_valign(gtk::Align::Start);
    popover.set_pointing_to(Some(&gtk::gdk::Rectangle::new(x as i32, y as i32, 1, 1)));
    unparent_when_closed(&popover);
    popover.popup();
}

/// Let `popover` go once closed: after its item's action has run, which needs it in place to find its action, and with
/// the widget it hangs from kept until then. An item that leaves the page (Show in Archive, in the viewer) frees the
/// page before that, and unparenting from a freed widget crashed Verso.
pub fn unparent_when_closed(popover: &gtk::PopoverMenu) {
    popover.connect_closed(|popover| {
        let popover = popover.clone();
        let host = popover.parent();
        glib::idle_add_local_once(move || {
            popover.unparent();
            drop(host);
        });
    });
}

/// Whether the page opens at its newest photos, at the end `grid.newestEnd` chooses, as Photos' library: the Library,
/// Favorites, Videos, the Archive, Recently Deleted, the Locked Folder, a partner's photos and Assign Location; and
/// then whether its source reads them oldest first. A page with something above its photos (an album's header) and the
/// pages of results read down from the top in their Order.
fn opens_at_newest(spec: &Spec, arrangement: &Arrangement) -> Option<bool> {
    if spec.above.is_some() {
        return None;
    }
    let follows = matches!(spec.kind, Kind::Library | Kind::Favorites | Kind::Archive | Kind::Trash | Kind::Locked | Kind::Partner)
        || spec.page == Some(GridPage::Videos)
        || matches!(spec.source, Source::WithoutLocation { .. });
    follows.then(|| spec.page.is_some_and(GridPage::offers_order) && arrangement.order == Order::OldestFirst)
}

/// A page's View Options: what it shows, and in which order, or where its newest photos are on a page that opens at
/// them; the sort only while the timeline API reads the page; and the months' headings, on every page.
fn view_options_menu(page: Option<GridPage>, arrangement: &Arrangement, newest_end: bool) -> gio::Menu {
    let menu = gio::Menu::new();
    let section = |title: &str, action: &str, items: &[(&str, &str)]| {
        let part = gio::Menu::new();
        for (label, target) in items {
            part.append(Some(label), Some(&format!("page.{action}::{target}")));
        }
        menu.append_section(Some(title), &part);
    };
    if let Some(page) = page {
        if page.offers_favorites() {
            section(
                // Translators: A heading in a page's View Options menu (a photo grid, Shared Links) and in the menu of
                // an album section's heading in the sidebar, over the choice of what shows: everything, or only some
                // (favorites, say; or how many albums). A verb.
                tr("Show"),
                "show",
                &[
                    // Translators: An item under Show in a photo grid's View Options menu: every photo and video, not
                    // only the favorites.
                    (tr("All Items"), Show::All.code()),
                    // Translators: An item under Show in a photo grid's View Options menu: only the photos marked as
                    // favorites.
                    (tr_in("filter", "Favorites"), Show::Favorites.code()),
                ],
            );
        }
        if page.offers_media_type() {
            section(
                // Translators: A heading in a photo grid's View Options menu, and a search filter's title, over the
                // choice of photos, videos or both.
                tr("Media Type"),
                "media",
                &[
                    // Translators: An item under Media Type in a photo grid's View Options menu: both kinds shown.
                    (tr("Photos and Videos"), MediaType::All.code()),
                    // Translators: An item under Media Type in a photo grid's View Options menu: only photos, no videos.
                    (tr_in("filter", "Photos"), MediaType::Photos.code()),
                    // Translators: Videos: an item under Media Type in a photo grid's View Options menu and a search
                    // filter, and the title of the sidebar's page of the library's videos.
                    (tr("Videos"), MediaType::Videos.code()),
                ],
            );
        }
        if page.offers_sort_by() && arrangement.media_type == MediaType::All {
            section(
                // Translators: A heading in a page's View Options menu (a photo grid, Albums, Duplicates) and in the
                // menu of an album section's heading in the sidebar, over the choice of what the items are sorted by.
                tr("Sort By"),
                "sort-by",
                &[
                    // Translators: An item under Sort By in a photo grid's View Options menu: photos sorted by when
                    // they were taken; also the title of a search's group of filters by that date.
                    (tr("Date Taken"), SortBy::DateTaken.code()),
                    // Translators: An item under Sort By in a photo grid's View Options menu: photos sorted by when
                    // they were added to Immich.
                    (tr("Date Added"), SortBy::DateAdded.code()),
                ],
            );
        }
        if page.offers_order() && !newest_end {
            section(
                tr("Order"),
                "order",
                &[
                    // Translators: An item under Order in a page's View Options menu (a photo grid, an album, a
                    // search): the newest photos first.
                    (tr("Newest First"), Order::NewestFirst.code()),
                    // Translators: An item under Order in a page's View Options menu (a photo grid, an album, a
                    // search): the oldest photos first.
                    (tr("Oldest First"), Order::OldestFirst.code()),
                ],
            );
        }
    }
    // Every page that opens at its newest photos alike, as one setting of the window's (`win.newest-end`).
    if newest_end {
        let part = gio::Menu::new();
        part.append(
            // Translators: An item under Newest Photos in a photo grid's View Options menu: the grid opens at the
            // bottom, with the newest photos last, as in Photos.
            Some(tr("Newest at the Bottom")),
            Some(&format!("win.newest-end::{}", NewestEnd::Bottom.code())),
        );
        part.append(
            // Translators: An item under Newest Photos in a photo grid's View Options menu: the grid opens at the
            // top, with the newest photos first.
            Some(tr("Newest at the Top")),
            Some(&format!("win.newest-end::{}", NewestEnd::Top.code())),
        );
        // Translators: A heading in a photo grid's View Options menu, over where the newest photos are: at the top or
        // at the bottom.
        menu.append_section(Some(tr("Newest Photos")), &part);
    }
    let headings = gio::Menu::new();
    // Translators: A check item in a photo grid's View Options menu that shows a heading over each month's photos.
    headings.append(Some(tr("Month Headings")), Some("win.month-headings"));
    menu.append_section(None, &headings);
    menu
}

/// Make the page.
pub fn grid_page(window: &Window, spec: Spec) -> (adw::NavigationPage, Option<Grid>) {
    let Some(session) = window.session() else {
        return (adw::NavigationPage::builder().title(&spec.title).build(), None);
    };
    // The page's view options turn the source it reads into the one shown (immich's API is v3.2 or later here, so
    // Date Added is always there).
    let arrangement = Rc::new(Cell::new(spec.page.map(|page| page_options::load(page, settings::shared())).unwrap_or_default()));
    let shown_source = if spec.page.is_some() { page_options::source(&arrangement.get(), &spec.source, true) } else { spec.source.clone() };
    let grid = Grid::new(session.connection.client.clone(), session.textures.clone(), session.tag_marks.clone(), shown_source, &spec.empty_title, spec.empty_icon);
    let newest = opens_at_newest(&spec, &arrangement.get());
    if let Some(source_oldest_first) = newest {
        grid.follow_newest_end(source_oldest_first);
    }
    if arrangement.get().is_filtered() {
        // Translators: The heading a photo grid shows in place of its photos when none match its View Options (only
        // favorites, only videos).
        grid.set_empty_title(tr("No Matching Photos"));
    }
    if let Some(child) = &spec.empty_child {
        grid.set_empty_child(child);
    }
    let title = adw::WindowTitle::new(&spec.title, "");
    let header = adw::HeaderBar::builder().title_widget(&title).build();
    // The Library's subtitle, where its header's middle holds Years, Months and All Photos: after the thumbnails' sizes.
    let library_line = gtk::Label::builder().ellipsize(gtk::pango::EllipsizeMode::End).margin_start(6).css_classes(["dim-label", "numeric"]).visible(false).build();

    let select_button = gtk::ToggleButton::builder()
        .icon_name("selection-mode-symbolic")
        // Translators: The tooltip of the button in a photo grid's header that starts (or ends) selecting photos. A
        // verb.
        .tooltip_text(tr("Select"))
        .build();
    let view_menu = gio::Menu::new();
    // The photos shown: selecting them all and reading them again, the same on every page; the view (size, squares,
    // the Date Scroller, Info) is the toolbar's buttons. Then what is the page's own.
    let photos = gio::Menu::new();
    // Translators: An item in the More menu of a photo grid's header that selects every photo on the page.
    photos.append(Some(tr("Select All")), Some("win.select-all"));
    // Translators: An item in the More menu of a photo grid's header, and the tooltip of a page's reload button
    // (Shared Links), that reads the page's photos from the server again.
    photos.append(Some(tr("Refresh")), Some("win.refresh"));
    view_menu.append_section(None, &photos);
    if let Some(menu) = &spec.menu {
        view_menu.append_section(None, menu);
    }
    // As the Mac gallery's: on the pages of the user's own photos. A period always covers the whole library.
    let offers_similar = matches!(spec.page, Some(GridPage::Library | GridPage::Favorites | GridPage::Archive | GridPage::Person | GridPage::LargeFiles));
    if offers_similar {
        let utilities = gio::Menu::new();
        // Translators: An item in the More menu of a photo grid's header that finds photos that look alike (by
        // Immich's machine learning) among the page's photos.
        utilities.append(Some(tr("Find Similar Photos…")), Some("page.similar"));
        view_menu.append_section(None, &utilities);
    }
    let menu_button = gtk::MenuButton::builder()
        .icon_name("view-more-symbolic")
        // Translators: The tooltip of the three-dot button in a photo grid's header, and in the viewer's, that opens
        // a menu of more actions.
        .tooltip_text(tr("More"))
        .menu_model(&view_menu)
        .visible(view_menu.n_items() > 0)
        .build();
    header.pack_end(&menu_button);
    for button in &spec.buttons {
        header.pack_end(button);
    }
    let view_options = {
        let button = gtk::MenuButton::builder().icon_name("view-sort-descending-symbolic").tooltip_text(tr("View Options")).menu_model(&view_options_menu(spec.page, &arrangement.get(), newest.is_some())).build();
        if arrangement.get().is_filtered() {
            button.add_css_class("accent");
        }
        header.pack_end(&button);
        button
    };
    header.pack_end(&select_button);
    // The Date Scroller and square thumbnails, shown or not on every grid, as the Mac gallery's toolbar toggles: the
    // window's switches (`win.date-scroller`, `win.squares`), so the main menu's checks follow.
    let scroller = gtk::ToggleButton::builder()
        .icon_name("verso-date-scroller-symbolic")
        // Translators: The tooltip of a toggle button in a photo grid's header that shows or hides the date scroller,
        // the strip of years along the grid's edge to drag through the photos by date.
        .tooltip_text(tr("Date Scroller"))
        .action_name("win.date-scroller")
        .visible(false)
        .build();
    header.pack_end(&scroller);
    let squares = gtk::ToggleButton::builder()
        .icon_name("verso-aspect-ratio-symbolic")
        // Translators: The tooltip of a toggle button in a photo grid's header that shows the thumbnails cut to
        // squares, rather than in their own shape.
        .tooltip_text(tr("Square Photos"))
        .action_name("win.squares")
        .build();
    header.pack_end(&squares);
    // Smaller and bigger thumbnails, every grid alike, as one pair as on the Mac, at the start of the toolbar.
    let zoom_out = gtk::Button::builder()
        .icon_name("list-remove-symbolic")
        // Translators: The tooltip of the minus button in a photo grid's header, which makes the thumbnails smaller.
        .tooltip_text(tr("Smaller Thumbnails"))
        .action_name("win.zoom-out")
        .build();
    let zoom_in = gtk::Button::builder()
        .icon_name("list-add-symbolic")
        // Translators: The tooltip of the plus button in a photo grid's header, which makes the thumbnails bigger.
        .tooltip_text(tr("Bigger Thumbnails"))
        .action_name("win.zoom-in")
        .build();
    let zoom = gtk::Box::builder().css_classes(["linked"]).valign(gtk::Align::Center).build();
    zoom.append(&zoom_out);
    zoom.append(&zoom_in);
    header.pack_start(&zoom);

    // The selection's bar, shown in selection mode.
    let count_label = gtk::Label::builder().css_classes(["dim-label"]).build();
    let bar = gtk::ActionBar::new();
    bar.pack_start(&count_label);
    for (action, label, icon) in selection_actions(&spec.kind).into_iter().rev() {
        // The heart is a switch for the photos selected (`favorited`): filled while every one of them is a favorite.
        if action == "favorite" {
            // Flat as the bar's other buttons, its pressed look on while on, as the toolbar's Square Photos.
            let star = gtk::ToggleButton::builder().icon_name("verso-heart-outline-symbolic").tooltip_text(tr(label)).action_name("selection.favorited").css_classes(["flat"]).build();
            star.update_property(&[gtk::accessible::Property::Label(tr(label))]);
            star.connect_active_notify(|star| star.set_icon_name(if star.is_active() { "verso-heart-symbolic" } else { "verso-heart-outline-symbolic" }));
            bar.pack_end(&star);
            continue;
        }
        let button = gtk::Button::builder().icon_name(icon).tooltip_text(tr(label)).action_name(format!("selection.{action}")).build();
        button.update_property(&[gtk::accessible::Property::Label(tr(label))]);
        bar.pack_end(&button);
    }
    bar.set_revealed(false);

    let toolbar = adw::ToolbarView::new();
    toolbar.add_top_bar(&header);
    toolbar.add_bottom_bar(&bar);
    // The Info panel beside the grid, for the photo selected (Ctrl+I), as the Mac gallery's inspector; shown or not
    // on every page alike.
    let info = crate::info::InfoPanel::new(window);
    let split = adw::OverlaySplitView::builder().sidebar_position(gtk::PackType::End).sidebar(info.widget()).min_sidebar_width(260.0).max_sidebar_width(420.0).build();
    split.set_show_sidebar(settings::shared().get("grid.showInfo").as_deref() == Some("true"));
    let info_button = gtk::ToggleButton::builder()
        .icon_name("help-about-symbolic")
        // Translators: The tooltip of the button in a photo grid's header, and in the viewer's, that shows or hides
        // the panel of the photo's details (date, place, camera). Short for information.
        .tooltip_text(tr("Info"))
        .build();
    split.bind_property("show-sidebar", &info_button, "active").bidirectional().sync_create().build();
    let (weak_grid, shown_info) = (grid.downgrade(), info.clone());
    split.connect_show_sidebar_notify(move |split| {
        let shown = split.shows_sidebar();
        settings::shared().set("grid.showInfo", shown.then_some("true"));
        if let (true, Some(grid)) = (shown, weak_grid.upgrade()) {
            shown_info.show(&grid.selected_ids());
        }
    });
    header.pack_end(&info_button);
    toolbar.set_content(Some(&split));
    let shown_overview_holder: Rc<RefCell<Option<std::rc::Weak<Overview>>>> = Rc::default();
    // The Library's Years, Months and All Photos, as in Photos and the Mac gallery: a switch in the header's middle.
    match (&spec.kind, &spec.source) {
        (Kind::Library, Source::Timeline(scope)) => {
            let overview = Overview::new(session.connection.client.clone(), scope.clone(), session.textures.cache().clone(), grid.downgrade());
            shown_overview_holder.replace(Some(Rc::downgrade(&overview)));
            let content = gtk::Stack::new();
            content.add_named(grid.widget(), Some("all"));
            content.add_named(overview.widget(), Some("overview"));
            content.set_visible_child_name("all");
            split.set_content(Some(&content));
            let toggles = adw::ToggleGroup::new();
            let views = [
                // Translators: A part of the switch in the middle of the Library's header: the photos summed up by
                // year. Also the title of a row in the Adjust Date and Time dialog, of how many years to shift by.
                ("years", tr("Years")),
                // Translators: A part of the switch in the middle of the Library's header: the photos summed up by
                // month. Also the title of a row in the Adjust Date and Time dialog, of how many months to shift by.
                ("months", tr("Months")),
                // Translators: A part of the switch in the middle of the Library's header: every photo in a grid,
                // beside Years and Months. The switch has little room: a short word for it where the language has one
                // (iOS's French "Tout"), even where sentences name the view in full.
                ("all", tr_in("library switch", "All Photos")),
            ];
            for (name, label) in views {
                toggles.add(adw::Toggle::builder().name(name).label(label).build());
            }
            toggles.set_active_name(Some("all"));
            header.set_title_widget(Some(&toggles));
            library_line.set_visible(true);
            header.pack_start(&library_line);
            let (shown_overview, weak_content, weak_select) = (overview.clone(), content.downgrade(), select_button.downgrade());
            let (weak_scroller, weak_line) = (scroller.downgrade(), library_line.downgrade());
            let (weak_zoom_out, weak_zoom_in, weak_squares): (glib::WeakRef<gtk::Widget>, glib::WeakRef<gtk::Widget>, glib::WeakRef<gtk::Widget>) =
                (zoom_out.upcast_ref::<gtk::Widget>().downgrade(), zoom_in.upcast_ref::<gtk::Widget>().downgrade(), squares.upcast_ref::<gtk::Widget>().downgrade());
            toggles.connect_active_name_notify(move |toggles| {
                let Some(content) = weak_content.upgrade() else { return };
                let name = toggles.active_name();
                match name.as_deref() {
                    Some("years") => shown_overview.show(Mode::Years),
                    Some("months") => shown_overview.show(Mode::Months),
                    _ => {}
                }
                let all = name.as_deref() == Some("all");
                content.set_visible_child_name(if all { "all" } else { "overview" });
                // Years and Months show the library, not photos to act on: selecting waits for All Photos.
                if let Some(button) = weak_select.upgrade() {
                    if !all {
                        button.set_active(false);
                    }
                    button.set_sensitive(all);
                }
                for button in [&weak_zoom_out, &weak_zoom_in, &weak_squares].into_iter().filter_map(|weak| weak.upgrade()) {
                    button.set_sensitive(all);
                }
                if let Some(button) = weak_scroller.upgrade() {
                    button.set_sensitive(all);
                }
                if let Some(line) = weak_line.upgrade() {
                    line.set_visible(all);
                }
            });
            let (weak_overview, weak_toggles) = (Rc::downgrade(&overview), toggles.downgrade());
            overview.on_year.replace(Some(Box::new(move |month| {
                if let (Some(overview), Some(toggles)) = (weak_overview.upgrade(), weak_toggles.upgrade()) {
                    overview.start_at(month);
                    toggles.set_active_name(Some("months"));
                }
            })));
            let (weak_toggles, shown) = (toggles.downgrade(), grid.downgrade());
            overview.on_photo.replace(Some(Box::new(move |month, id| {
                if let Some(toggles) = weak_toggles.upgrade() {
                    toggles.set_active_name(Some("all"));
                }
                if let Some(grid) = shown.upgrade() {
                    grid.reveal(month, &id);
                }
            })));
        }
        _ => split.set_content(Some(grid.widget())),
    }
    if let Some(above) = &spec.above {
        if let Some(content) = split.content() {
            split.set_content(gtk::Widget::NONE);
            let column = gtk::Box::builder().orientation(gtk::Orientation::Vertical).build();
            column.append(above);
            content.set_vexpand(true);
            column.append(&content);
            split.set_content(Some(&column));
        }
    }
    let page = adw::NavigationPage::builder().title(&spec.title).child(&toolbar).build();

    // Page actions: squares, select all, and the spec's own.
    let page_actions = gio::SimpleActionGroup::new();
    let toggle_info = gio::SimpleAction::new("toggle-info", None);
    let weak_split = split.downgrade();
    toggle_info.connect_activate(move |_, _| {
        if let Some(split) = weak_split.upgrade() {
            split.set_show_sidebar(!split.shows_sidebar());
        }
    });
    page_actions.add_action(&toggle_info);
    if let (Some(page), button) = (spec.page, view_options.clone()) {
        let current = arrangement.get();
        let initial = [
            ("show", current.show.code()),
            ("media", current.media_type.code()),
            ("sort-by", current.sort_by.code()),
            ("order", current.order.code()),
        ];
        for (name, value) in initial {
            let action = gio::SimpleAction::new_stateful(name, Some(glib::VariantTy::STRING), &value.to_variant());
            let (arrangement, shown, base, weak_button, overview, empty_title) = (arrangement.clone(), grid.clone(), spec.source.clone(), button.downgrade(), shown_overview_holder.clone(), spec.empty_title.clone());
            action.connect_change_state(move |action, value| {
                let Some(value) = value else { return };
                action.set_state(value);
                let chosen = value.get::<String>().unwrap_or_default();
                let mut changed = arrangement.get();
                match action.name().as_str() {
                    "show" => changed.show = Show::from_code(&chosen).unwrap_or_default(),
                    "media" => changed.media_type = MediaType::from_code(&chosen).unwrap_or_default(),
                    "sort-by" => changed.sort_by = SortBy::from_code(&chosen).unwrap_or_default(),
                    _ => changed.order = Order::from_code(&chosen).unwrap_or_default(),
                }
                page_options::save(&changed, page, settings::shared());
                arrangement.set(changed);
                shown.set_empty_title(if changed.is_filtered() { tr("No Matching Photos") } else { &empty_title });
                if let Some(overview) = overview.borrow().as_ref().and_then(std::rc::Weak::upgrade) {
                    overview.forget();
                }
                shown.set_source_and_land(page_options::source(&changed, &base, true));
                if let Some(button) = weak_button.upgrade() {
                    button.set_menu_model(Some(&view_options_menu(Some(page), &changed, newest.is_some())));
                    if changed.is_filtered() { button.add_css_class("accent") } else { button.remove_css_class("accent") }
                }
            });
            page_actions.add_action(&action);
        }
    }
    let select_all = gio::SimpleAction::new("select-all", None);
    let shown = grid.clone();
    select_all.connect_activate(move |_, _| shown.select_all());
    page_actions.add_action(&select_all);
    if offers_similar {
        let similar = gio::SimpleAction::new("similar", None);
        let (shown, weak_window) = (grid.clone(), window.downgrade());
        similar.connect_activate(move |_, _| {
            if let Some(window) = weak_window.upgrade() {
                crate::similar::find_similar(&window, shown.selected_ids());
            }
        });
        page_actions.add_action(&similar);
    }
    for action in &spec.actions {
        page_actions.add_action(action);
    }
    page.insert_action_group("page", Some(&page_actions));

    // The selection's actions.
    let selection_group = gio::SimpleActionGroup::new();
    let names = [
        "favorite", "unfavorite", "add-to-album", "archive", "unarchive", "download", "trash", "restore", "delete-forever", "remove-from-album", "remove-from-link", "lock",
        "unlock", "cover", "open-in-immich", "place", "stack", "open", "info", "show-in-library", "copy-link",
        "share-link", "add-to-link", "date", "rotate-left", "rotate-right", "crop", "add-tag", "remove-tag", "zip", "open-stack",
        "unstack", "folder-cover", "download-jpeg", "show-in-archive",
    ];
    let kind = Rc::new(spec.kind.clone());
    for name in names {
        let action = gio::SimpleAction::new(name, None);
        let (weak_window, shown, kind) = (window.downgrade(), grid.clone(), kind.clone());
        action.connect_activate(move |_, _| {
            if let Some(window) = weak_window.upgrade() {
                act(&window, &shown, &kind, name);
            }
        });
        // Only for a stack's cover alone selected, and for two photos or more (the selection's handler below).
        if matches!(name, "open-stack" | "unstack" | "stack") {
            action.set_enabled(false);
        }
        selection_group.add_action(&action);
    }
    // Download as JPEG… shows dimmed where this computer cannot decode HEIC; Preferences says what to install.
    if let Some(action) = selection_group.lookup_action("download-jpeg").and_downcast::<gio::SimpleAction>() {
        action.set_enabled(false);
        crate::jpeg::when_known(move |decoder| action.set_enabled(matches!(decoder, crate::jpeg::Decoder::Present { .. })));
    }
    // Favorite, as one switch for the photos selected, as the viewer's heart: on while every one of them is a favorite;
    // pressed, they all become favorites, or, when they all are, none is. It shows the change at once; the selection's
    // handler sets it from the photos again once the server has answered.
    let favorited = gio::SimpleAction::new_stateful("favorited", None, &false.to_variant());
    favorited.set_enabled(false);
    let (weak_window, shown, kind_favorited) = (window.downgrade(), grid.clone(), kind.clone());
    favorited.connect_activate(move |action, _| {
        let all = action.state().and_then(|state| state.get::<bool>()).unwrap_or(false);
        action.set_state(&(!all).to_variant());
        if let Some(window) = weak_window.upgrade() {
            act(&window, &shown, &kind_favorited, if all { "unfavorite" } else { "favorite" });
        }
    });
    selection_group.add_action(&favorited);
    // Show in *app*, the participant's id as the target, for the first photo selected.
    let show_in = gio::SimpleAction::new("show-in", Some(glib::VariantTy::STRING));
    let (weak_window, shown, kind_shown) = (window.downgrade(), grid.clone(), kind.clone());
    show_in.connect_activate(move |_, target| {
        let (Some(window), Some(app)) = (weak_window.upgrade(), target.and_then(|target| target.get::<String>())) else { return };
        if let Some(id) = shown.selected_ids().into_iter().next() {
            window.show_in(&app, &id, kind_shown.within());
        }
    });
    selection_group.add_action(&show_in);
    page.insert_action_group("selection", Some(&selection_group));

    // Selection mode follows the toggle, and the bar the selection.
    let shown = grid.clone();
    select_button.connect_toggled(move |button| {
        if button.is_active() != shown.selecting() {
            shown.set_selecting(button.is_active());
        }
    });
    // Weakly: the grid keeps this handler, and a strong grid in it would keep the page alive for good.
    let (weak_grid, weak_bar, weak_label, weak_button, weak_title) = (grid.downgrade(), bar.downgrade(), count_label.downgrade(), select_button.downgrade(), title.downgrade());
    let (selected_info, weak_split, weak_actions) = (info.clone(), split.downgrade(), selection_group.downgrade());
    let total_title = spec.title.clone();
    let (weak_page_window, page_kind) = (window.downgrade(), spec.kind.clone());
    grid.on_selection_changed(move || {
        let Some(shown) = weak_grid.upgrade() else { return };
        let count = shown.selected_ids().len();
        if let (Some(actions), Some(window)) = (weak_actions.upgrade(), weak_page_window.upgrade()) {
            let selected = shown.selected_tiles();
            let offers = verso_desktop::photo_menu::offers(&selected, &window.menu_context(&page_kind));
            let stack_cover = count == 1 && selected.first().is_some_and(|tile| tile.stack.is_some());
            enable_offered(&actions, &offers, stack_cover);
            if let Some(action) = actions.lookup_action("favorited").and_downcast::<gio::SimpleAction>() {
                action.set_state(&(!selected.is_empty() && selected.iter().all(|tile| tile.is_favorite)).to_variant());
            }
        }
        if weak_split.upgrade().is_some_and(|split| split.shows_sidebar()) {
            selected_info.show(&shown.selected_ids());
        }
        if let Some(bar) = weak_bar.upgrade() {
            // The selection's actions show whenever something is selected, as the Mac gallery's toolbar acts on it.
            bar.set_revealed(shown.selecting() || count > 0);
        }
        if let Some(label) = weak_label.upgrade() {
            label.set_label(&match count {
                // Translators: The label at the start of the bar at the foot of a photo grid in selection mode, while
                // nothing is selected yet.
                0 => tr("Select Items").to_owned(),
                count => selected_count(count),
            });
        }
        if let Some(button) = weak_button.upgrade() {
            if button.is_active() != shown.selecting() {
                button.set_active(shown.selecting());
            }
        }
        if let Some(title) = weak_title.upgrade() {
            if shown.selecting() {
                title.set_title(&selected_count(count));
            } else {
                title.set_title(&total_title);
            }
        }
    });
    // The subtitle: the number of items; or, while the months run on without headings and the grid is away from the
    // end it opens at, the days of the photos in view, where the eye looks for the date.
    let subtitle = {
        let (weak_title, weak_grid, weak_line) = (title.downgrade(), grid.downgrade(), library_line.downgrade());
        Rc::new(move || {
            let Some(grid) = weak_grid.upgrade() else { return };
            let days = grid.visible_days().filter(|_| grid.flows() && !grid.at_opening_end());
            let said = match days {
                Some((first, last)) => verso_desktop::text::days(first, last),
                None => verso_desktop::text::items(grid.total()),
            };
            // The title, where the Library's header has Years, Months and All Photos in its place, is gone.
            if let Some(title) = weak_title.upgrade().filter(|title| title.subtitle() != said) {
                title.set_subtitle(&said);
            }
            if let Some(line) = weak_line.upgrade().filter(|line| line.label() != said) {
                line.set_label(&said);
            }
        })
    };
    let (weak_grid, weak_scroller, said) = (grid.downgrade(), scroller.downgrade(), subtitle.clone());
    grid.on_loaded(move |_| {
        said();
        // The Date Scroller shows from two months, on a grid of months alone.
        if let (Some(scroller), Some(grid)) = (weak_scroller.upgrade(), weak_grid.upgrade()) {
            scroller.set_visible(grid.month_counts().len() >= 2);
        }
    });
    grid.on_scrolled(move || subtitle());
    let weak_window = window.downgrade();
    grid.on_failed(move |message| {
        if let Some(window) = weak_window.upgrade() {
            window.load_failed(message);
        }
    });
    let (weak_window, within) = (window.downgrade(), spec.kind.clone());
    grid.on_open(move |tiles: Vec<Tile>, index| {
        if let Some(window) = weak_window.upgrade() {
            window.open_viewer(tiles, index, within.clone());
        }
    });
    let (weak_window, within) = (window.downgrade(), spec.kind.within());
    // Shift held as the drag starts makes HEIC, HEIF and AVIF photos JPEG files (`jpeg`).
    grid.on_drag(move |ids, shift| {
        let window = weak_window.upgrade()?;
        let resolver = window.resolver(within.clone())?;
        Some(crate::drag::PhotoFiles::new(ids, resolver, shift, &window).upcast())
    });
    // Built as it opens, for the photos selected (a right click selects the photo first, `grid.context`).
    let (weak_window, weak_grid, kind) = (window.downgrade(), grid.downgrade(), spec.kind.clone());
    grid.on_context_menu(move |widget, x, y| {
        let (Some(window), Some(grid)) = (weak_window.upgrade(), weak_grid.upgrade()) else { return };
        let offers = verso_desktop::photo_menu::offers(&grid.selected_tiles(), &window.menu_context(&kind));
        popup_menu(widget, photo_menu(&kind, "selection", false, &offers).upcast_ref(), x, y);
    });

    // Keys while the grid has the focus: Delete, Ctrl+A, Escape, the period for favorites and Ctrl+L for the Archive, as
    // in the viewer.
    let keys = gtk::EventControllerKey::new();
    let (weak_window, shown, kind) = (window.downgrade(), grid.clone(), spec.kind.clone());
    let offers_favorite = selection_actions(&spec.kind).iter().any(|(action, _, _)| *action == "favorite");
    keys.connect_key_pressed(move |_, key, _, modifiers| {
        let Some(window) = weak_window.upgrade() else { return glib::Propagation::Proceed };
        // Years and Months shown, the grid's keys wait.
        if !shown.widget().is_mapped() {
            return glib::Propagation::Proceed;
        }
        if gtk::prelude::RootExt::focus(&window).is_some_and(|focus| focus.is::<gtk::Text>() || focus.ancestor(gtk::Editable::static_type()).is_some()) {
            return glib::Propagation::Proceed;
        }
        let control = modifiers.contains(gtk::gdk::ModifierType::CONTROL_MASK);
        let shift = modifiers.contains(gtk::gdk::ModifierType::SHIFT_MASK);
        let step = match key {
            gtk::gdk::Key::Left => Some(Move::Left),
            gtk::gdk::Key::Right => Some(Move::Right),
            gtk::gdk::Key::Up => Some(Move::Up),
            gtk::gdk::Key::Down => Some(Move::Down),
            gtk::gdk::Key::Home => Some(Move::First),
            gtk::gdk::Key::End => Some(Move::Last),
            _ => None,
        };
        if let Some(step) = step {
            shown.move_cursor(step, shift);
            return glib::Propagation::Stop;
        }
        match key {
            gtk::gdk::Key::Return | gtk::gdk::Key::KP_Enter if shown.open_cursor() => {}
            // Space adds the ringed photo to the selection in selection mode, and otherwise opens it, as a quick look.
            gtk::gdk::Key::space if shown.toggle_cursor() || shown.open_cursor() => {}
            gtk::gdk::Key::a if control => shown.select_all(),
            gtk::gdk::Key::Escape if shown.selecting() || !shown.selected_ids().is_empty() => shown.set_selecting(false),
            gtk::gdk::Key::Delete | gtk::gdk::Key::KP_Delete if kind == Kind::Trash && offered(&window, &shown, &kind).delete_forever => {
                act(&window, &shown, &kind, "delete-forever")
            }
            gtk::gdk::Key::Delete | gtk::gdk::Key::KP_Delete if offered(&window, &shown, &kind).trash => act(&window, &shown, &kind, "trash"),
            // The selection becomes favorites, or stops being ones when every photo in it is one, as the viewer's key
            // does for its photo, where the selection may be made favorites (the account's own photos).
            gtk::gdk::Key::period if offers_favorite && offered(&window, &shown, &kind).favorite => {
                let all_favorites = shown.selected_tiles().iter().all(|tile| tile.is_favorite);
                act(&window, &shown, &kind, if all_favorites { "unfavorite" } else { "favorite" })
            }
            // Ctrl+L archives the selection, or takes it out of the Archive when every photo in it is archived: the
            // Mac's ⌘L (Photos' Hide), where no Linux photo app has a key of its own for it. Verso has no location bar,
            // GNOME's other use of the key.
            gtk::gdk::Key::l | gtk::gdk::Key::L if control => {
                let offers = offered(&window, &shown, &kind);
                let all_archived = shown.selected_tiles().iter().all(|tile| tile.is_archived);
                match (all_archived, offers.unarchive, offers.archive) {
                    (true, true, _) => act(&window, &shown, &kind, "unarchive"),
                    (_, _, true) => act(&window, &shown, &kind, "archive"),
                    _ => return glib::Propagation::Proceed,
                }
            }
            _ => return glib::Propagation::Proceed,
        }
        glib::Propagation::Stop
    });
    page.add_controller(keys);
    let focused = grid.clone();
    page.connect_shown(move |_| {
        focused.widget().grab_focus();
    });
    window.register_grid(&page, &grid);
    (page, Some(grid))
}

/// How many photos are selected, as the selection's bar and the page's title say it.
fn selected_count(count: usize) -> String {
    // Translators: How many photos are selected, at the start of the bar at the foot of a photo grid in selection
    // mode and as the page's title. {count} is the number (3).
    tr_n("{count} Selected", "{count} Selected", count as u64).replace("{count}", &count.to_string())
}

/// Do a selection action on the grid's selected photos.
pub fn act(window: &Window, grid: &Grid, kind: &Kind, action: &str) {
    let ids = grid.selected_ids();
    if ids.is_empty() {
        return;
    }
    let Some(session) = window.session() else { return };
    let client = session.connection.client.clone();
    let count = ids.len();
    let done = {
        let (weak_window, shown) = (window.downgrade(), grid.clone());
        move |outcome: Result<String, verso_desktop::errors::Failure>, removed: Vec<String>| {
            let Some(window) = weak_window.upgrade() else { return };
            match outcome {
                Ok(message) => {
                    shown.remove(&removed);
                    shown.set_selecting(false);
                    if !message.is_empty() {
                        window.toast(&message);
                    }
                }
                Err(message) => window.toast(&message),
            }
        }
    };
    if action == "info" {
        let _ = WidgetExt::activate_action(grid.widget(), "page.toggle-info", None);
        return;
    }
    if crate::menu_actions::act(window, grid, kind, action, &ids) {
        return;
    }
    match action {
        "favorite" | "unfavorite" => {
            let favorite = action == "favorite";
            let (shown, changed, weak_window) = (grid.clone(), ids.clone(), window.downgrade());
            crate::tasks::run(async move { actions::set_favorite(&client, ids, favorite).await }, move |outcome| {
                match outcome {
                    Ok(()) => shown.update(&changed, |tile| tile.is_favorite = favorite),
                    Err(message) => {
                        if let Some(window) = weak_window.upgrade() {
                            window.toast(&message);
                        }
                    }
                }
                // The heart and the menu's tick follow the photos as they now are.
                shown.refresh_selection();
            });
        }
        "archive" | "unarchive" => {
            let archived = action == "archive";
            let message = if archived {
                // Translators: A toast after photos were moved to the Archive. {count} is how many.
                tr_n("Archived {count} item", "Archived {count} items", count as u64)
            } else {
                // Translators: A toast after photos were brought back from the Archive. {count} is how many.
                tr_n("Unarchived {count} item", "Unarchived {count} items", count as u64)
            }
            .replace("{count}", &count.to_string());
            // The Library, the Archive and a person's page show one visibility, which the photos leave; an album,
            // Favorites or a search show both, and keep them, marked so (the photo menu then offers the other).
            let leaves = archived_leave(kind);
            let removed = if leaves { ids.clone() } else { Vec::new() };
            let (marked, kept) = (ids.clone(), grid.clone());
            crate::tasks::run(async move { actions::set_archived(&client, ids, archived).await.map(|()| message) }, move |outcome| {
                if outcome.is_ok() && !leaves {
                    kept.update(&marked, |tile| tile.is_archived = archived);
                }
                done(outcome, removed)
            });
        }
        "lock" | "unlock" => {
            let locked = action == "lock";
            if session.connection.with_api_key {
                // Translators: A toast when photos are to be moved in or out of the Locked Folder while Verso is
                // signed in with an API key, which Immich does not let open the Locked Folder.
                return window.toast(tr("The Locked Folder needs a sign-in with a password or single sign-on."));
            }
            let message = if locked {
                // Translators: A toast after photos were moved to the Locked Folder. {count} is how many.
                tr_n("Moved {count} item to the Locked Folder", "Moved {count} items to the Locked Folder", count as u64)
            } else {
                // Translators: A toast after photos were moved out of the Locked Folder, back to the library. {count}
                // is how many.
                tr_n("Moved {count} item out of the Locked Folder", "Moved {count} items out of the Locked Folder", count as u64)
            }
            .replace("{count}", &count.to_string());
            let run = move || {
                let (client, ids, done, message) = (client.clone(), ids.clone(), done.clone(), message.clone());
                let removed = ids.clone();
                crate::tasks::run(async move { actions::set_locked(&client, ids, locked).await.map(|()| message) }, move |outcome| done(outcome, removed));
            };
            if locked {
                let heading = if count == 1 {
                    // Translators: The heading of the dialog that asks before one photo is moved to the Locked Folder
                    // (from a grid, or from the viewer).
                    tr("Move to the Locked Folder?").to_owned()
                } else {
                    // Translators: The heading of the dialog that asks before photos are moved to the Locked Folder.
                    // {count} is how many.
                    tr_n("Move {count} item to the Locked Folder?", "Move {count} items to the Locked Folder?", count as u64)
                        .replace("{count}", &count.to_string())
                };
                // Translators: The text of the dialog that asks before photos are moved to the Locked Folder, under
                // its heading.
                let body = tr("They leave the library, albums and searches, and show only in the Locked Folder, opened with your PIN code.");
                // Translators: The button of the dialog that asks before photos are moved to the Locked Folder, and
                // the tooltip of the menu button on a row of the sidebar while it is edited, which moves the row. A
                // verb.
                dialogs::confirm(window, &heading, body, tr("Move"), false, run);
            } else {
                run();
            }
        }
        "trash" => {
            let (heading, body) = if count == 1 {
                // Name the photo, by when it was taken: the one selected may be off screen.
                let taken = grid.selected_tiles().first().map(|tile| verso_desktop::text::taken(tile.taken)).unwrap_or_default();
                (
                    // Translators: The heading of the dialog that asks before one photo is moved to the trash (from a
                    // grid, or from the viewer).
                    tr("Move to Trash?").to_owned(),
                    // Translators: The text of the dialog that asks before one photo is moved to the trash. {date} is
                    // when it was taken, as "17 November 2018 13:04".
                    tr("The photo taken {date} goes to Recently Deleted, where it can be restored until the trash is emptied.")
                        .replace("{date}", &taken),
                )
            } else {
                (
                    // Translators: The heading of the dialog that asks before photos are moved to the trash. {count}
                    // is how many.
                    tr_n("Move {count} item to Trash?", "Move {count} items to Trash?", count as u64).replace("{count}", &count.to_string()),
                    // Translators: The text of the dialog that asks before several photos are moved to the trash.
                    tr("They go to Recently Deleted, where they can be restored until the trash is emptied.").to_owned(),
                )
            };
            dialogs::confirm(window, &heading, &body, tr("Move to Trash"), true, move || {
                let (client, ids, done) = (client.clone(), ids.clone(), done.clone());
                // Translators: A toast after photos were moved to the trash (Recently Deleted). {count} is how many.
                let message = tr_n("Moved {count} item to the trash", "Moved {count} items to the trash", count as u64)
                    .replace("{count}", &count.to_string());
                let removed = ids.clone();
                crate::tasks::run(async move { actions::trash(&client, ids).await.map(|()| message) }, move |outcome| done(outcome, removed));
            });
        }
        "delete-forever" => {
            let heading = if count == 1 {
                // Translators: The heading of the dialog that asks before one photo in Recently Deleted is deleted
                // from Immich for good (from a grid, or from the viewer).
                tr("Delete Forever?").to_owned()
            } else {
                // Translators: The heading of the dialog that asks before photos in Recently Deleted are deleted from
                // Immich for good. {count} is how many.
                tr_n("Delete {count} item Forever?", "Delete {count} items Forever?", count as u64).replace("{count}", &count.to_string())
            };
            let body = match grid.selected_tiles().first().filter(|_| count == 1) {
                // Translators: The text of the dialog that asks before one photo is deleted for good. {date} is when it
                // was taken, as "17 November 2018 13:04".
                Some(tile) => tr("The photo taken {date} is deleted from Immich for good. This cannot be undone.")
                    .replace("{date}", &verso_desktop::text::taken(tile.taken)),
                // Translators: The text of the dialog that asks before several photos are deleted for good.
                None => tr("This deletes them from Immich for good, and cannot be undone.").to_owned(),
            };
            dialogs::confirm(window, &heading, &body, tr("Delete Forever"), true, move || {
                let (client, ids, done) = (client.clone(), ids.clone(), done.clone());
                let removed = ids.clone();
                crate::tasks::run(async move { actions::delete_forever(&client, ids).await.map(|()| String::new()) }, move |outcome| done(outcome, removed));
            });
        }
        "restore" => {
            let removed = ids.clone();
            crate::tasks::run(
                async move {
                    actions::restore(&client, ids).await.map(|restored| {
                        // Translators: A toast after photos were brought back out of the trash, one by one or all at
                        // once (Restore All). {count} is how many.
                        tr_n("Restored {count} item", "Restored {count} items", restored).replace("{count}", &restored.to_string())
                    })
                },
                move |outcome| done(outcome, removed),
            );
        }
        "remove-from-album" => {
            let Some(album_id) = kind.album_id().map(str::to_owned) else { return };
            let removed = ids.clone();
            // Translators: A toast after photos were taken out of an album. {count} is how many.
            let message = tr_n("Removed {count} item from the album", "Removed {count} items from the album", count as u64)
                .replace("{count}", &count.to_string());
            crate::tasks::run(async move { actions::remove_from_album(&client, album_id, ids).await.map(|()| message) }, move |outcome| done(outcome, removed));
        }
        "remove-from-link" => {
            let Some(link_id) = kind.link_id().map(str::to_owned) else { return };
            let removed = ids.clone();
            // Translators: A toast after photos were taken out of a public shared link. {count} is how many.
            let message = tr_n("Removed {count} item from the link", "Removed {count} items from the link", count as u64)
                .replace("{count}", &count.to_string());
            crate::tasks::run(
                async move { client.remove_assets_from_shared_link(&link_id, &ids).await.map(|_| message).map_err(|error| verso_desktop::errors::said(&error)) },
                move |outcome| done(outcome, removed),
            );
        }
        "cover" => {
            let Some(album_id) = kind.album_id().map(str::to_owned) else { return };
            let asset_id = ids[0].clone();
            let weak_window = window.downgrade();
            crate::tasks::run(async move { actions::set_album_cover(&client, album_id, asset_id).await }, move |outcome| {
                if let Some(window) = weak_window.upgrade() {
                    // Translators: A toast after a photo was made the cover of its album (the photo on its card).
                    window.toast(outcome.map(|()| verso_desktop::errors::Failure::from(tr("Album cover changed"))).unwrap_or_else(|message| message));
                    window.refresh_albums();
                }
            });
        }
        "folder-cover" => {
            let Some(path) = kind.folder_path() else { return };
            session.folders.set_cover(path, Some(&ids[0]));
            // Translators: A toast after a photo was made the cover of its folder (the photo on its card).
            window.toast(tr("Folder cover changed"));
        }
        "add-to-album" => add_to_album(window, ids, Some(grid.clone())),
        "stack" => {
            if count < 2 {
                // Translators: A toast when Stack Together is chosen with only one photo selected.
                return window.toast(tr("Select two or more photos to stack them"));
            }
            // The first in the grid's order heads the stack, as Immich makes the first id given the primary.
            // Only the Library shows a stack as one photo; elsewhere (an album, say) every photo stays where it is.
            let removed: Vec<String> = if *kind == Kind::Library { ids.iter().skip(1).cloned().collect() } else { Vec::new() };
            // Translators: A toast after photos were stacked together. {count} is how many.
            let message = tr_n("Stacked {count} item", "Stacked {count} items", count as u64).replace("{count}", &count.to_string());
            let shown = grid.clone();
            crate::tasks::run(async move { client.create_stack(&ids).await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| {
                // The photo that heads the stack knows it at once: its badge shows, and the viewer offers its photos.
                let outcome = outcome.map(|stack| {
                    let held = u32::try_from(stack.assets.len()).unwrap_or(u32::MAX);
                    shown.update(std::slice::from_ref(&stack.primary_asset_id), |tile| tile.stack = Some((stack.id.clone(), held)));
                    message
                });
                done(outcome, removed)
            });
        }
        "open-stack" => {
            if let Some((stack_id, _)) = grid.selected_tiles().first().and_then(|tile| tile.stack.clone()) {
                crate::stacks::show_stack(window, &stack_id);
            }
        }
        "unstack" => {
            let Some((cover, (stack_id, _))) = grid.selected_tiles().into_iter().next().and_then(|tile| tile.stack.clone().map(|stack| (tile.id, stack))) else { return };
            let (shown, weak_window) = (grid.clone(), window.downgrade());
            crate::tasks::run(async move { client.delete_stack(&stack_id).await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| {
                let Some(window) = weak_window.upgrade() else { return };
                match outcome {
                    Ok(()) => {
                        // Translators: A toast after a stack was ended (Unstack).
                        window.toast(tr("Unstacked: each photo shows on its own again"));
                        shown.update(std::slice::from_ref(&cover), |tile| tile.stack = None);
                        shown.reread_month_of(&cover);
                    }
                    Err(message) => window.toast(&message),
                }
            });
        }
        "place" => {
            let shown = grid.clone();
            crate::edit::edit_place(window, ids, None, move || {
                shown.set_selecting(false);
                // Immich names the place a moment after it answers; then the grid shows it (and Assign Location
                // lets the photo go).
                let weak = shown.downgrade();
                glib::timeout_add_local_once(std::time::Duration::from_millis(2500), move || {
                    if let Some(grid) = weak.upgrade() {
                        grid.reload();
                    }
                });
            });
        }
        "download" => window.download(ids),
        "download-jpeg" => window.download_as_jpeg(ids),
        "open-in-immich" => window.open_in_immich(&ids[0], kind.within()),
        _ => {}
    }
}

/// Ask which album, then add the photos to it (making it first if new).
pub fn add_to_album(window: &Window, ids: Vec<String>, grid: Option<Grid>) {
    let Some(session) = window.session() else { return };
    let albums = window.album_choices();
    let weak_window = window.downgrade();
    dialogs::choose_album(window, albums, move |choice| {
        let Some(window) = weak_window.upgrade() else { return };
        let client = session.connection.client.clone();
        let ids = ids.clone();
        let count = ids.len();
        let (weak_window, grid) = (window.downgrade(), grid.clone());
        crate::tasks::run(
            async move {
                match choice {
                    AlbumChoice::Existing { id, name } => actions::add_to_album(&client, id, ids).await.map(|added| (name, added)),
                    AlbumChoice::New(name) => actions::create_album(&client, name, ids).await.map(|album| (album.name, count)),
                }
            },
            move |outcome| {
                let Some(window) = weak_window.upgrade() else { return };
                match outcome {
                    Ok((name, added)) => {
                        let message = added_to_album(&name, added);
                        window.toast(&message);
                        window.refresh_albums();
                        if let Some(grid) = grid {
                            grid.set_selecting(false);
                        }
                    }
                    Err(message) => window.toast(&message),
                }
            },
        );
    });
}

/// What a toast says after photos were added to album `name`, `added` of them new to it.
pub fn added_to_album(name: &str, added: usize) -> String {
    if added == 0 {
        // Translators: A toast after Add to Album, when every photo chosen was in the album already. {album} is the
        // album's name. Keep the quotation marks your language uses.
        tr("Already in “{album}”").replace("{album}", name)
    } else {
        // Translators: A toast after photos were added to an album. {count} is how many, {album} the album's name.
        // Keep the quotation marks your language uses.
        tr_n("Added {count} item to “{album}”", "Added {count} items to “{album}”", added as u64).replace("{count}", &added.to_string()).replace("{album}", name)
    }
}

/// A page that only says something: a section still to come, or one this account cannot open.
pub fn message_page(title: &str, heading: &str, description: &str, icon: &str) -> adw::NavigationPage {
    let status = adw::StatusPage::builder().title(heading).description(description).icon_name(icon).build();
    let toolbar = adw::ToolbarView::new();
    toolbar.add_top_bar(&adw::HeaderBar::new());
    toolbar.set_content(Some(&status));
    adw::NavigationPage::builder().title(title).child(&toolbar).build()
}
