//! The main window: sign in (or find the drive's sign-in), then the library in a sidebar and its pages, with the
//! viewer over the whole window. It also does what several pages share: downloads, Open With, Show in Files (through
//! the drive), links to Immich, and immich-crosslink links from other apps.

use std::cell::RefCell;
use std::path::PathBuf;
use std::rc::Rc;

use adw::prelude::*;
use adw::subclass::prelude::*;
use gtk::{gdk, gio, glib};
use immich_api::{Album, TimelineScope};
use verso_desktop::connection::{self, Connection};
use verso_desktop::images::Cache;
use verso_desktop::library::{self, Source, Tile};
use verso_core::grid_options::GridPage;
use verso_desktop::{albums, links, text};
use verso_core::albums as album_view;
use verso_core::links::ImmichItem;
use verso_core::sign_in::BrowserSignIn;
use verso_desktop::errors::{Failure, FailureKind};
use verso_desktop::session::{self, ServerOffer, SignInError, SignedIn};
use verso_linux::i18n::{to_translate, tr, tr_in, tr_n};
use verso_linux::to_translate_in;

use crate::grid::Grid;
use verso_core::welcome::NewestEnd;
use crate::pages::{self, Kind, Spec};
use crate::textures::Textures;

/// Cargo rebuilds when the interface changes only if the file is included somewhere it can see.
const _INTERFACE: &str = include_str!("window.blp");

/// A signed-in account and its pictures.
pub struct Session {
    pub connection: Connection,
    pub textures: Rc<Textures>,
    /// What the session's maps draw from (`map_style`).
    pub maps: Rc<crate::map_style::Styles>,
    /// What the server's folders hold, for their cards (`folders_page`).
    pub folders: Rc<crate::folders_page::FolderContents>,
    /// The photos with tags, for the grids' tag mark (`grid.tags`).
    pub tag_marks: Rc<crate::tag_marks::TagMarks>,
}

/// A sidebar page: its id, title and icon. The title is in English, translated where it shows.
type Entry = (&'static str, &'static str, &'static str);

/// The sidebar: headings, each with its pages. A heading in English is also its section's id, kept in the settings,
/// and translated where it shows (`section_title`).
const SIDEBAR: &[(&str, &[Entry])] = &[
    (
        to_translate("Photos"),
        &[
            ("library", to_translate("Library"), "image-x-generic-symbolic"),
            // Translators: A page in the window's sidebar, and its title: the photos marked as favorites.
            ("favorites", to_translate_in!("page", "Favorites"), "verso-heart-symbolic"),
            ("videos", to_translate("Videos"), "video-x-generic-symbolic"),
        ],
    ),
    (
        // Translators: A heading in the window's sidebar, over the pages that explore the library: the Map, Places,
        // Memories, Tags and Folders.
        to_translate("Explore"),
        &[
            // Translators: A page in the window's sidebar, and its title: the photos on a world map.
            ("map", to_translate("Map"), "find-location-symbolic"),
            // Translators: A page in the window's sidebar, and its title: the places photos were taken, by country and
            // city.
            ("places", to_translate_in!("page", "Places"), "mark-location-symbolic"),
            // Translators: A page in the window's sidebar, and its title: the photos of this day in earlier years,
            // as Immich gathers them.
            ("memories", to_translate("Memories"), "document-open-recent-symbolic"),
            ("tags", to_translate("Tags"), "bookmark-new-symbolic"),
            ("folders", to_translate("Folders"), "folder-symbolic"),
        ],
    ),
    (
        // Translators: A heading in the window's sidebar, over the Albums and People pages.
        to_translate("Collections"),
        &[
            // Translators: A page in the window's sidebar, and its title: the library's albums.
            ("albums", to_translate_in!("page", "Albums"), "folder-pictures-symbolic"),
            // Translators: A page in the window's sidebar, and its title: the people and pets Immich recognised in the
            // photos.
            ("people", to_translate_in!("page", "People"), "system-users-symbolic"),
        ],
    ),
    (
        // Translators: A heading in the window's sidebar, over the Shared Links and Partners pages. A noun.
        to_translate("Sharing"),
        &[
            // Translators: A page in the window's sidebar, and its title: the public links to albums and photos made
            // on the server, which anyone with the link can open.
            ("shared-links", to_translate("Shared Links"), "verso-share-symbolic"),
            // Translators: A page in the window's sidebar, and its title: the people who share their whole library
            // with this account, or whom it shares its library with (Immich's partner sharing).
            ("partners", to_translate("Partners"), "avatar-default-symbolic"),
        ],
    ),
    (
        // Translators: A heading in the window's sidebar, over pages of tools for tidying the library: Duplicates,
        // Large Files, Assign Location, the Archive, Recently Deleted and the Locked Folder.
        to_translate("Utilities"),
        &[
            // Translators: A page in the window's sidebar, and its title: groups of photos that look alike, which
            // Immich found, to keep one of each.
            ("duplicates", to_translate("Duplicates"), "edit-copy-symbolic"),
            // Translators: A page in the window's sidebar, and its title: the library's largest photos and videos.
            ("large-files", to_translate("Large Files"), "drive-harddisk-symbolic"),
            // Translators: A page in the window's sidebar, and its title: the photos without a place, to set one.
            // Also the page's button that sets it ("Assign Location…").
            ("assign-location", to_translate("Assign Location"), "mark-location-symbolic"),
            // Translators: A page in the window's sidebar, and its title: the archived photos, which Immich hides from
            // the library (Immich's Archive).
            ("archive", to_translate_in!("page", "Archive"), "package-x-generic-symbolic"),
            // Translators: A page in the window's sidebar, and its title: the trash, where deleted photos stay until
            // it is emptied.
            ("trash", to_translate("Recently Deleted"), "user-trash-symbolic"),
            // Translators: A page in the window's sidebar, and its title: the photos hidden from the library behind
            // a PIN code (Immich's Locked Folder).
            ("locked", to_translate("Locked Folder"), "system-lock-screen-symbolic"),
        ],
    ),
];


mod imp {
    use super::*;

    #[derive(Default, gtk::CompositeTemplate)]
    #[template(file = "src/window.blp")]
    pub struct Window {
        #[template_child]
        pub toasts: TemplateChild<adw::ToastOverlay>,
        /// The import at the sidebar's foot, its list and its queue.
        pub imports: RefCell<Option<Rc<crate::imports::Imports>>>,
        /// The notifications' bell beside the account, while signed in.
        pub bell: RefCell<Option<Rc<crate::notifications::Bell>>>,
        #[template_child]
        pub navigation: TemplateChild<adw::NavigationView>,
        /// The sign-in's first page, with the app icon chosen for the style.
        #[template_child]
        pub welcome: TemplateChild<adw::StatusPage>,
        /// The sign-in's first page following libadwaita's style, once it was shown.
        pub welcome_follows_style: RefCell<Option<glib::SignalHandlerId>>,
        #[template_child]
        pub server_row: TemplateChild<adw::EntryRow>,
        #[template_child]
        pub connect_button: TemplateChild<gtk::Button>,
        /// The offer to take Immich Mount's account over, where it is signed in on this computer.
        #[template_child]
        pub takeover_group: TemplateChild<adw::PreferencesGroup>,
        #[template_child]
        pub browser_group: TemplateChild<adw::PreferencesGroup>,
        #[template_child]
        pub browser_button: TemplateChild<gtk::Button>,
        #[template_child]
        pub passkey_group: TemplateChild<adw::PreferencesGroup>,
        #[template_child]
        pub password_group: TemplateChild<adw::PreferencesGroup>,
        #[template_child]
        pub email_row: TemplateChild<adw::EntryRow>,
        #[template_child]
        pub password_row: TemplateChild<adw::PasswordEntryRow>,
        #[template_child]
        pub api_key_row: TemplateChild<adw::PasswordEntryRow>,
        #[template_child]
        pub split_view: TemplateChild<adw::NavigationSplitView>,
        #[template_child]
        pub sidebar: TemplateChild<gtk::ListBox>,
        #[template_child]
        pub content_page: TemplateChild<adw::NavigationPage>,
        #[template_child]
        pub content_view: TemplateChild<adw::NavigationView>,
        #[template_child]
        pub content_overlay: TemplateChild<gtk::Overlay>,
        /// Where the open photo flies between its square and the viewer (`motion`), made when first needed.
        pub flight: RefCell<Option<crate::motion::FlightLayer>>,
        /// The photo the viewer let go of as it started hiding, until it is known whether it closed onto a grid.
        pub closing: RefCell<Option<crate::viewer::Closing>>,
        pub session: RefCell<Option<Rc<Session>>>,
        /// Whether the session's server can be reached, and the banner that says when it cannot (`connectivity`).
        pub connectivity: RefCell<Option<Rc<crate::connectivity::Connectivity>>>,
        pub offer: RefCell<Option<ServerOffer>>,
        /// The certificate the person trusted as they signed in, with the address it was presented for: every step of
        /// signing in to that address trusts it, and it is kept with the server once signed in.
        pub accepted_certificate: RefCell<Option<(String, immich_api::CertificatePin)>>,
        /// The certificate last asked about while the library showed, so the question comes once, not at every check.
        pub asked_certificate: std::cell::Cell<Option<immich_api::CertificatePin>>,
        /// Immich Mount's server, while its account is offered.
        pub immich_mount_server: RefCell<Option<String>>,
        /// What waits for the window to have its account or its sign-in (`Window::when_ready`).
        pub when_ready: RefCell<Vec<super::Waiting>>,
        /// The window shows its account or its sign-in.
        pub ready: std::cell::Cell<bool>,
        pub attempt: RefCell<Option<BrowserSignIn>>,
        /// Each page of photos and its grid, for Refresh and the zoom.
        pub grids: RefCell<Vec<(glib::WeakRef<adw::NavigationPage>, Grid)>>,
        /// The account's albums, most recently changed first.
        pub albums: RefCell<Vec<Album>>,
        /// The partners who share their photos with the account, by id: theirs may join its albums (`menu_context`).
        pub partners: RefCell<Vec<String>>,
        /// Links that arrived before the library was ready.
        pub pending: RefCell<Vec<String>>,
        /// The sidebar page shown, by id.
        pub shown: RefCell<String>,
        /// The sidebar is being filled again: its selection changes are not the user's.
        pub filling: std::cell::Cell<bool>,
        /// Edit Sidebar is on: each page and section shows with a switch, to hide or show it.
        pub editing_sidebar: std::cell::Cell<bool>,
        /// Edit Sidebar's Reset and Done, above the account at the sidebar's foot.
        pub sidebar_bar: RefCell<Option<gtk::ActionBar>>,
        /// The sidebar's foot (`Window::sidebar_foot`).
        pub sidebar_foot: RefCell<Option<gtk::Box>>,
        /// The account at the bottom of the sidebar.
        pub account_footer: RefCell<Option<gtk::Box>>,
        /// Edit Sidebar's button beside the account, pressed while editing.
        pub edit_button: RefCell<Option<gtk::ToggleButton>>,
        /// The window's Preferences, while open.
        pub preferences: glib::WeakRef<adw::Window>,
        /// Whether the sidebar was folded before Full Screen or the slideshow folded it.
        pub folded_before: std::cell::Cell<Option<bool>>,
    }

    #[glib::object_subclass]
    impl ObjectSubclass for Window {
        const NAME: &'static str = "ImmichGalleryWindow";
        type Type = super::Window;
        type ParentType = adw::ApplicationWindow;

        fn class_init(class: &mut Self::Class) {
            class.bind_template();
            class.bind_template_callbacks();
        }

        fn instance_init(object: &glib::subclass::InitializingObject<Self>) {
            object.init_template();
        }
    }

    #[gtk::template_callbacks]
    impl Window {
        #[template_callback]
        fn on_connect(&self, #[rest] _values: &[glib::Value]) {
            self.obj().connect_to_server();
        }

        #[template_callback]
        fn on_try_demo(&self, #[rest] _values: &[glib::Value]) {
            self.obj().try_demo();
        }

        #[template_callback]
        fn on_browser_sign_in(&self, #[rest] _values: &[glib::Value]) {
            self.obj().begin_browser_sign_in();
        }

        #[template_callback]
        fn on_passkey_sign_in(&self, #[rest] _values: &[glib::Value]) {
            self.obj().begin_passkey_sign_in();
        }

        #[template_callback]
        fn on_password_sign_in(&self, #[rest] _values: &[glib::Value]) {
            self.obj().sign_in_with_password();
        }

        #[template_callback]
        fn on_api_key_sign_in(&self, #[rest] _values: &[glib::Value]) {
            self.obj().sign_in_with_api_key();
        }

        #[template_callback]
        fn on_take_over(&self, #[rest] _values: &[glib::Value]) {
            self.obj().take_over_immich_mount();
        }

        #[template_callback]
        fn on_sidebar_selected(&self, #[rest] _values: &[glib::Value]) {
            // The list empties as the window is taken down, after its template's children were let go: the selection
            // changes then too, and there is nothing to show (reaching the list then panicked, and Verso crashed on
            // closing its window).
            if self.filling.get() || !self.sidebar.is_bound() {
                return;
            }
            let Some(row) = self.sidebar.selected_row() else { return };
            self.obj().show_section(&row.widget_name());
        }
    }

    impl ObjectImpl for Window {}
    impl WidgetImpl for Window {}
    impl WindowImpl for Window {}
    impl ApplicationWindowImpl for Window {}
    impl AdwApplicationWindowImpl for Window {}
}

glib::wrapper! {
    pub struct Window(ObjectSubclass<imp::Window>)
        @extends adw::ApplicationWindow, gtk::ApplicationWindow, gtk::Window, gtk::Widget,
        @implements gio::ActionGroup, gio::ActionMap, gtk::Accessible, gtk::Buildable, gtk::ConstraintTarget,
            gtk::Native, gtk::Root, gtk::ShortcutManager;
}

/// What waits for the window to be ready (`Window::when_ready`).
type Waiting = Box<dyn FnOnce(&Window)>;

impl Window {
    pub fn new(application: &adw::Application) -> Self {
        let window: Window = glib::Object::builder().property("application", application).build();
        window.install_actions();
        window.install_drop_target();
        window.follow_clipboard();
        // Whether this computer decodes HEIC, for Shift-drags and Download as JPEG… (`jpeg`).
        crate::jpeg::probe();
        window.follow_viewer();
        window.restore_size();
        // Every page shown gets the banner that says when the server cannot be reached.
        for view in [&window.imp().content_view, &window.imp().navigation] {
            let weak = window.downgrade();
            view.connect_visible_page_notify(move |_| {
                if let Some(window) = weak.upgrade() {
                    window.attach_banners();
                }
            });
        }
        // The page shown chosen again in the sidebar (the Library, say) goes to its newest photos, or its top.
        let weak = window.downgrade();
        window.imp().sidebar.connect_row_activated(move |_, row| {
            let Some(window) = weak.upgrade() else { return };
            let again = !window.imp().filling.get() && *window.imp().shown.borrow() == row.widget_name().as_str();
            if let (true, Some(grid)) = (again, window.current_grid()) {
                grid.land();
            }
        });
        if let Some(server) = session::configured_server() {
            window.imp().server_row.set_text(&server);
        }
        window.imp().navigation.replace_with_tags(&["loading"]);
        let shown = window.clone();
        crate::tasks::run(connection::connect(), move |outcome| match outcome {
            Ok(Some(connection)) => {
                // The tray comes back with the window, if it was quit.
                crate::tasks::runtime().spawn_blocking(session::wake_service);
                // Signed in from before the welcome: the grid shows what it did until the welcome, before any grid is
                // made.
                if crate::welcome::keep_earlier_look() {
                    shown.sync_view_actions();
                }
                shown.start_session(connection);
            }
            Ok(None) => shown.show_connect(),
            Err(message) => {
                shown.show_connect();
                shown.toast(&message);
            }
        });
        window
    }

    /// Open at the size the window was last closed at, maximised if it was, as GNOME's apps do (Wayland leaves the
    /// place to the compositor). The first time, three quarters of the screen, as a gallery wants room: a fixed size
    /// was small on a large screen.
    fn restore_size(&self) {
        let settings = verso_desktop::settings::shared();
        let read = |key: &str| settings.get(key).and_then(|value| value.parse::<i32>().ok()).filter(|value| *value > 0);
        match (read("window.width"), read("window.height")) {
            (Some(width), Some(height)) => self.set_default_size(width, height),
            _ => {
                let screen = gdk::Display::default().and_then(|display| display.monitors().item(0)).and_downcast::<gdk::Monitor>().map(|monitor| monitor.geometry());
                if let Some(screen) = screen {
                    let fit = |side: i32, least: i32| ((side * 3) / 4).max(least).min((side * 9) / 10);
                    self.set_default_size(fit(screen.width(), 1000), fit(screen.height(), 700));
                }
            }
        }
        if settings.get("window.maximized").as_deref() == Some("true") {
            self.maximize();
        }
        self.connect_close_request(|window| {
            let settings = verso_desktop::settings::shared();
            // The size it has when not maximised, which GTK keeps as the default size.
            let (width, height) = window.default_size();
            if width > 0 && height > 0 {
                settings.set("window.width", Some(&width.to_string()));
                settings.set("window.height", Some(&height.to_string()));
            }
            settings.set("window.maximized", Some(if window.is_maximized() { "true" } else { "false" }));
            // Gone from the screen at once, taken down a moment later: taking down a long session's pages and pictures
            // held the window on screen for seconds, as if it had hung (reported with a library of 30,000 photos).
            if window.is_visible() {
                window.set_visible(false);
                let window = window.clone();
                glib::timeout_add_local_once(std::time::Duration::from_millis(100), move || window.destroy());
                return glib::Propagation::Stop;
            }
            glib::Propagation::Proceed
        });
    }

    /// Run `then` once the window shows its account or its sign-in. The tray's requests wait for it when they start
    /// the app: Preferences opened while the account is still being read showed a page without it, and GNOME placed
    /// the window partly off screen (on GNOME 50).
    pub fn when_ready(&self, then: impl FnOnce(&Window) + 'static) {
        if self.imp().ready.get() {
            then(self);
        } else {
            self.imp().when_ready.borrow_mut().push(Box::new(then));
        }
    }

    fn now_ready(&self) {
        self.imp().ready.set(true);
        let waiting: Vec<_> = self.imp().when_ready.borrow_mut().drain(..).collect();
        for then in waiting {
            then(self);
        }
    }

    /// The first page, asking for the server; with the offer of Immich Mount's account where it is signed in here.
    fn show_connect(&self) {
        self.imp().welcome.set_icon_name(Some(&crate::app_icon_name()));
        // The look chosen for the style, while the page is shown and the style changes.
        if self.imp().welcome_follows_style.borrow().is_none() {
            let welcome = self.imp().welcome.downgrade();
            let following = adw::StyleManager::default().connect_dark_notify(move |_| {
                if let Some(welcome) = welcome.upgrade() {
                    welcome.set_icon_name(Some(&crate::app_icon_name()));
                }
            });
            self.imp().welcome_follows_style.replace(Some(following));
            self.connect_destroy(|window| {
                if let Some(following) = window.imp().welcome_follows_style.take() {
                    adw::StyleManager::default().disconnect(following);
                }
            });
        }
        self.imp().navigation.replace_with_tags(&["connect"]);
        self.now_ready();
        let window = self.clone();
        crate::tasks::run(session::immich_mount_account(), move |server| {
            let group = &window.imp().takeover_group;
            group.set_visible(server.is_some());
            if let Some(server) = &server {
                group.set_description(Some(
                    // Translators: The text under "Immich Mount Is Signed In" on the sign-in page, when Immich Mount
                    // (an older app) is signed in on this computer. {server} is its server's address, as
                    // "https://photos.example.org". Verso Drive is the name of Verso's drive in Files.
                    &tr("Immich Mount is signed in to {server} on this computer. Verso can use that account, with a sign-in of its own, and show your library in Files as Verso Drive.")
                        .replace("{server}", server),
                ));
            }
            window.imp().immich_mount_server.replace(server);
        });
    }

    /// Take Immich Mount's account over (`session::take_over_immich_mount`), then open the library.
    fn take_over_immich_mount(&self) {
        let Some(url) = self.imp().immich_mount_server.borrow().clone() else { return };
        self.set_busy(true);
        let window = self.clone();
        crate::tasks::run(
            async move {
                session::take_over_immich_mount(url).await?;
                let started = session::start_service();
                connection::connect().await.map(|connection| (connection, started))
            },
            move |outcome| {
                window.set_busy(false);
                match outcome {
                    Ok((Some(connection), started)) => {
                        if let Err(message) = started {
                            window.toast(&message);
                        }
                        crate::welcome::signed_in_anew();
                        window.start_session(connection);
                    }
                    // Translators: A toast when signing in worked but the sign-in Verso just kept could not be read
                    // back to open the library.
                    Ok((None, _)) => window.toast(tr("Signed in, but the sign-in could not be read back")),
                    Err(message) => window.toast(&message),
                }
            },
        );
    }

    pub fn session(&self) -> Option<Rc<Session>> {
        self.imp().session.borrow().clone()
    }

    /// A message at the window's foot. A failure because the server could not be reached says so once in a while,
    /// as the banner does, rather than once per failure; it is told by its kind (`Failure::kind`), never its words.
    pub fn toast(&self, message: impl Into<Failure>) {
        let failure = message.into();
        let connectivity = self.imp().connectivity.borrow().clone();
        match (failure.kind(), connectivity) {
            // A refused certificate: the banner says so, and the person is asked about it once.
            (FailureKind::Certificate, Some(connectivity)) => connectivity.failed(),
            (FailureKind::Unreachable, Some(connectivity)) => {
                connectivity.failed();
                if let Some(text) = connectivity.unreachable_toast() {
                    self.show_toast(&text);
                }
            }
            _ => self.show_toast(failure.text()),
        }
    }

    fn show_toast(&self, message: &str) {
        let toast = adw::Toast::new(&glib::markup_escape_text(message));
        toast.set_timeout(4);
        self.imp().toasts.add_toast(toast);
    }

    /// A page could not read what it shows. When the server could not be reached, the banner says so and the page is
    /// read again once it answers; any other failure is a toast.
    pub fn load_failed(&self, message: impl Into<Failure>) {
        let failure = message.into();
        if matches!(failure.kind(), FailureKind::Unreachable | FailureKind::Certificate) {
            let connectivity = self.imp().connectivity.borrow().clone();
            if let Some(connectivity) = connectivity {
                return connectivity.failed();
            }
        }
        self.show_toast(failure.text());
    }

    /// The banner under the header of the pages shown, each page once, that says when the server cannot be reached
    /// (`connectivity`). The library's split view is not one: its content's pages are.
    fn attach_banners(&self) {
        let Some(connectivity) = self.imp().connectivity.borrow().clone() else { return };
        let over = self.imp().navigation.visible_page().filter(|page| page.tag().as_deref() != Some("library"));
        for page in [self.imp().content_view.visible_page(), over].into_iter().flatten() {
            connectivity.attach(&page);
        }
    }

    fn install_actions(&self) {
        let action = |name: &str, run: fn(&Window)| {
            let action = gio::SimpleAction::new(name, None);
            let weak = self.downgrade();
            action.connect_activate(move |_, _| {
                if let Some(window) = weak.upgrade() {
                    run(&window);
                }
            });
            self.add_action(&action);
        };
        // Refresh, as asked: the page reads again, at its newest photos (or its top).
        action("refresh", |window| {
            if let Some(grid) = window.current_grid() {
                grid.land_on_next_read();
            }
            window.refresh();
        });
        // Edit Sidebar's moves and sections (`edit_layout`): `op:arguments`.
        let sidebar_edit = gio::SimpleAction::new("sidebar-edit", Some(glib::VariantTy::STRING));
        let weak = self.downgrade();
        sidebar_edit.connect_activate(move |_, request| {
            if let (Some(window), Some(request)) = (weak.upgrade(), request.and_then(|request| request.get::<String>())) {
                window.edit_layout(&request);
            }
        });
        self.add_action(&sidebar_edit);
        // Ctrl+I: the Info panel of the page shown (application shortcuts reach the window's actions, not a page's).
        action("toggle-info", |window| {
            if let Some(page) = window.imp().content_view.visible_page() {
                let _ = WidgetExt::activate_action(&page, "page.toggle-info", None);
            }
        });
        // The album sections' menus: how many, and in which order.
        for section in [albums::Section::Mine, albums::Section::Shared] {
            let name = if section == albums::Section::Mine { "my-albums" } else { "shared-albums" };
            let (limit, sort_by) = section.load(verso_desktop::settings::shared());
            let show = gio::SimpleAction::new_stateful(&format!("{name}-show"), Some(glib::VariantTy::STRING), &limit.map_or("all".to_owned(), |count| count.to_string()).to_variant());
            let sort = gio::SimpleAction::new_stateful(&format!("{name}-sort"), Some(glib::VariantTy::STRING), &sort_by.code().to_variant());
            for action in [&show, &sort] {
                let weak = self.downgrade();
                action.connect_change_state(move |action, value| {
                    let (Some(window), Some(value)) = (weak.upgrade(), value) else { return };
                    action.set_state(value);
                    let settings = verso_desktop::settings::shared();
                    let (mut limit, mut sort_by) = section.load(settings);
                    let chosen = value.get::<String>().unwrap_or_default();
                    if action.name().ends_with("-show") {
                        limit = chosen.parse().ok();
                    } else if let Some(key) = album_view::SortBy::from_code(&chosen) {
                        sort_by = key;
                    }
                    section.save(settings, limit, sort_by);
                    window.fill_sidebar();
                });
                self.add_action(action);
            }
        }
        action("import", |window| window.choose_imports(false));
        action("paste", |window| window.paste_import());
        action("import-folders", |window| window.choose_imports(true));
        action("edit-sidebar", |window| window.edit_sidebar(true));
        action("account-settings", |window| window.show_preferences(Some("account")));
        action("administration", |window| window.show_preferences(Some("admin")));
        action("sign-out", |window| window.confirm_sign_out());
        self.imp().imports.replace(Some(crate::imports::Imports::new(self)));
        action("search", |window| window.select_section("search"));
        action("zoom-in", |window| window.zoom(1));
        action("zoom-out", |window| window.zoom(-1));
        action("new-album", |window| window.new_album());
        action("select-all", |window| {
            if let Some(grid) = window.current_grid() {
                grid.select_all();
            }
        });
        // The shared view's switches, pressed in each grid's toolbar or checked in its View Options: square thumbnails,
        // the Date Scroller and Month Headings, as the Mac gallery's View menu and toolbar have them.
        for (name, shown, set) in [
            ("squares", crate::grid::squares_shown as fn() -> bool, crate::grid::set_squares_shown as fn(bool)),
            ("date-scroller", crate::grid::date_scroller_shown, crate::grid::set_date_scroller_shown),
            ("month-headings", crate::grid::month_headings_shown, crate::grid::set_month_headings_shown),
        ] {
            let switch = gio::SimpleAction::new_stateful(name, None, &shown().to_variant());
            let weak = self.downgrade();
            switch.connect_change_state(move |switch, value| {
                let (Some(window), Some(value)) = (weak.upgrade(), value) else { return };
                switch.set_state(value);
                set(value.get::<bool>().unwrap_or(false));
                window.relayout_grids();
            });
            self.add_action(&switch);
        }
        // Where the pages that open at their newest photos have them, in each one's View Options: they read again in
        // that order, at their newest.
        let newest_end = gio::SimpleAction::new_stateful("newest-end", Some(glib::VariantTy::STRING), &crate::grid::newest_end().code().to_variant());
        let weak = self.downgrade();
        newest_end.connect_change_state(move |action, value| {
            let (Some(window), Some(value)) = (weak.upgrade(), value) else { return };
            let Some(end) = value.get::<String>().and_then(|code| NewestEnd::from_code(&code)) else { return };
            action.set_state(value);
            if end != crate::grid::newest_end() {
                crate::grid::set_newest_end(end);
                window.newest_end_changed();
            }
        });
        self.add_action(&newest_end);
        action("welcome", |window| crate::welcome::show(window, None));
    }

    /// The shared view's switches as the settings now are, after something other than them changed the settings (an
    /// install from before keeping its look).
    pub fn sync_view_actions(&self) {
        for (name, state) in [
            ("squares", crate::grid::squares_shown().to_variant()),
            ("month-headings", crate::grid::month_headings_shown().to_variant()),
            ("newest-end", crate::grid::newest_end().code().to_variant()),
        ] {
            if let Some(action) = self.lookup_action(name).and_downcast::<gio::SimpleAction>() {
                action.set_state(&state);
            }
        }
    }

    /// Every grid that opens at its newest photos reads them again in the order the newest end now gives, at their
    /// newest, as do Years and Months.
    fn newest_end_changed(&self) {
        let grids: Vec<Grid> = self.imp().grids.borrow().iter().filter(|(page, _)| page.upgrade().is_some()).map(|(_, grid)| grid.clone()).collect();
        for grid in grids {
            grid.newest_end_changed();
        }
    }

    /// Files dropped anywhere on the window are imported: into the library, or into the album on an album's page.
    /// An album's sidebar row, card and list row take drops of their own (`take_imports_into`), of photos dragged in
    /// the window too.
    fn install_drop_target(&self) {
        let weak = self.downgrade();
        self.add_controller(import_drop_target(move |_, paths| weak.upgrade().is_some_and(|window| window.import_here(paths))));
    }

    /// Import `paths` where a drop on the window brings them: into the album whose page shows, else the library.
    fn import_here(&self, paths: Vec<PathBuf>) -> bool {
        if self.session().is_none() {
            return false;
        }
        match self.current_album() {
            Some(album) => self.import_into(paths, &album),
            None => {
                self.import(paths, None);
                true
            }
        }
    }

    /// Paste (Ctrl+V, and the main menu's Paste) is there while the clipboard holds what Paste imports
    /// (`paste_import`); Ctrl+V reaches it outside the fields being typed in, which keep their own.
    fn follow_clipboard(&self) {
        let weak = self.downgrade();
        let update = move |clipboard: &gdk::Clipboard| {
            if let Some(action) = weak.upgrade().and_then(|window| window.lookup_action("paste")).and_downcast::<gio::SimpleAction>() {
                action.set_enabled(!clipboard.is_local() && pasted_kind(&clipboard.formats()).is_some());
            }
        };
        update(&self.clipboard());
        self.clipboard().connect_changed(update);
        // In the bubble phase: a field being typed in takes Ctrl+V first, and it never comes here.
        let keys = gtk::EventControllerKey::new();
        keys.set_propagation_phase(gtk::PropagationPhase::Bubble);
        let weak = self.downgrade();
        keys.connect_key_pressed(move |_, key, _, modifiers| {
            let pasting = matches!(key, gdk::Key::v | gdk::Key::V) && modifiers & (gdk::ModifierType::CONTROL_MASK | gdk::ModifierType::SHIFT_MASK | gdk::ModifierType::ALT_MASK) == gdk::ModifierType::CONTROL_MASK;
            match weak.upgrade() {
                Some(window) if pasting => {
                    let _ = WidgetExt::activate_action(&window, "win.paste", None);
                    glib::Propagation::Stop
                }
                _ => glib::Propagation::Proceed,
            }
        });
        self.add_controller(keys);
    }

    /// Paste: what the clipboard holds imported as a drop of it would be (`import_here`): files copied in Files as
    /// they are; a picture without a file (a screenshot, Copy Image in a browser) saved as a file first, in the format it
    /// came in, named for the moment it was pasted, as it has no date taken of its own. Verso's own copies (Copy Image,
    /// Copy as File) are in Immich already, and are not pasted back.
    fn paste_import(&self) {
        let clipboard = self.clipboard();
        if self.session().is_none() || clipboard.is_local() {
            return;
        }
        let Some(kind) = pasted_kind(&clipboard.formats()) else { return };
        let window = self.clone();
        glib::spawn_future_local(async move {
            let files: Vec<PathBuf> = match kind {
                Pasted::Files => clipboard
                    .read_value_future(gdk::FileList::static_type(), glib::Priority::DEFAULT)
                    .await
                    .ok()
                    .and_then(|value| value.get::<gdk::FileList>().ok())
                    .map(|files| files.files().iter().filter_map(|file| file.path()).collect())
                    .unwrap_or_default(),
                Pasted::Picture => Vec::new(),
            };
            // A browser's Copy Image may offer the picture's web address as a file too, which is no file here: then the
            // picture.
            let pictured = PASTED_PICTURES.iter().any(|(mime_type, _)| clipboard.formats().contain_mime_type(mime_type)) || clipboard.formats().union_deserialize_types().contains_type(gdk::Texture::static_type());
            let outcome: Result<Vec<PathBuf>, String> = if !files.is_empty() || !pictured {
                Ok(files)
            } else {
                pasted_picture(&clipboard, &window).await.map(|path| vec![path])
            };
            match outcome {
                Ok(paths) if !paths.is_empty() => {
                    window.import_here(paths);
                }
                Ok(_) => {}
                Err(message) => window.toast(&message),
            }
        });
    }

    /// Files dropped on `widget` (an album's sidebar row or card) are imported into album `id`, and photos dragged
    /// from the grid or the viewer join it.
    pub fn take_imports_into(&self, widget: &impl IsA<gtk::Widget>, id: &str) {
        let (weak, album) = (self.downgrade(), id.to_owned());
        widget.add_controller(import_drop_target(move |_, paths| weak.upgrade().is_some_and(|window| window.import_into(paths, &album))));
        let (weak, album) = (self.downgrade(), id.to_owned());
        widget.add_controller(photos_drop_target(move |_, ids| weak.upgrade().is_some_and(|window| window.add_into(ids, &album))));
    }

    /// Files dropped on `widget` are imported into the album its name holds when they are dropped, and photos dragged
    /// from the grid or the viewer join it: a list's cell, bound to one album after another.
    pub fn take_imports_into_named(&self, widget: &impl IsA<gtk::Widget>) {
        let weak = self.downgrade();
        widget.add_controller(import_drop_target(move |target, paths| match (weak.upgrade(), named_album(target)) {
            (Some(window), Some(id)) => window.import_into(paths, &id),
            _ => false,
        }));
        let weak = self.downgrade();
        widget.add_controller(photos_drop_target(move |target, ids| match (weak.upgrade(), named_album(target)) {
            (Some(window), Some(id)) => window.add_into(ids, &id),
            _ => false,
        }));
    }

    /// Import `paths` into album `id`, unless the account may only view it (`may_drop_into`, as an import).
    fn import_into(&self, paths: Vec<PathBuf>, id: &str) -> bool {
        if self.session().is_none() || !self.may_drop_into(id, true) {
            return false;
        }
        self.import(paths, Some(id.to_owned()));
        true
    }

    /// Add photos dragged from the grid or the viewer to album `id`, unless the account may only view it
    /// (`may_drop_into`), as Add to Album adds them; the selection stays, so it can go to another album too.
    fn add_into(&self, ids: Vec<String>, id: &str) -> bool {
        let Some(session) = self.session() else { return false };
        if !self.may_drop_into(id, false) {
            return false;
        }
        let name = self.imp().albums.borrow().iter().find(|album| album.id == id).map(|album| album.name.clone()).unwrap_or_default();
        let (client, weak, id) = (session.connection.client.clone(), self.downgrade(), id.to_owned());
        let album = id.clone();
        crate::tasks::run(async move { verso_desktop::actions::add_to_album(&client, album, ids).await }, move |outcome| {
            let Some(window) = weak.upgrade() else { return };
            match outcome {
                Ok(added) => {
                    window.toast(pages::added_to_album(&name, added));
                    // Where the album shows, the page reads again: the Albums page for its cards' counts, the album's
                    // own page for its photos. Elsewhere only the sidebar changes.
                    let on_albums = window.current_grid().is_none() && window.imp().shown.borrow().as_str() == "albums";
                    if added > 0 && (on_albums || window.current_album().as_deref() == Some(id.as_str())) {
                        window.refresh();
                    } else {
                        window.refresh_albums();
                    }
                }
                Err(failure) => window.toast(failure),
            }
        });
        true
    }

    /// Whether what is dropped on album `id` may go into it: not while the account may only view it, which a toast
    /// then says; for files (`importing`), the import at the sidebar's foot says it, with a toast only while that
    /// cannot be seen (another import runs, or the sidebar is folded away).
    fn may_drop_into(&self, id: &str, importing: bool) -> bool {
        if !self.may_add_to(id) {
            let name = self.imp().albums.borrow().iter().find(|album| album.id == id).map(|album| album.name.clone()).unwrap_or_default();
            // Translators: Said at the import in the sidebar's foot, or in a toast, when photos are dropped on an album
            // shared with this account only to view. {album} is the album's name. Keep the quotation marks your
            // language uses.
            let message = tr("You can view “{album}” but not add to it").replace("{album}", &name);
            let imports = self.imp().imports.borrow().clone().filter(|_| importing);
            let said = imports.is_some_and(|imports| imports.stopped(&message));
            let split_view = &self.imp().split_view;
            if !said || (split_view.is_collapsed() && split_view.shows_content()) {
                self.toast(&message);
            }
            return false;
        }
        true
    }

    // --- Signing in ---

    fn connect_to_server(&self) {
        let imp = self.imp();
        let address = session::normalised_address(&imp.server_row.text());
        imp.connect_button.set_sensitive(false);
        let window = self.clone();
        let trusted = self.trusted_for(&address);
        crate::tasks::run(session::probe(address.clone(), trusted), move |outcome| {
            let imp = window.imp();
            imp.connect_button.set_sensitive(true);
            match outcome {
                Ok(offer) => {
                    if let Some(label) = &offer.browser_button {
                        imp.browser_button.set_label(label);
                    }
                    imp.browser_group.set_visible(offer.browser_button.is_some());
                    imp.passkey_group.set_visible(offer.passkey);
                    imp.password_group.set_visible(offer.password);
                    imp.offer.replace(Some(offer));
                    imp.navigation.push_by_tag("sign-in");
                }
                // Asked, and on Trust checked again with that certificate trusted for this address alone.
                Err(SignInError::Certificate(refusal)) => window.ask_about_certificate(&refusal, &host_of(&address), move |window, certificate| {
                    window.imp().accepted_certificate.replace(Some((address.clone(), certificate)));
                    window.connect_to_server();
                }),
                Err(error) => window.toast(verso_desktop::errors::signing_in(&error)),
            }
        });
    }

    /// Signs in to Immich's public demo straight away, with the sign-in Immich publishes for it on its own sign-in page:
    /// its server found and its account signed in as Continue and a password do.
    fn try_demo(&self) {
        const DEMO: (&str, &str, &str) = ("https://demo.immich.app", "demo@immich.app", "demo");
        let (address, email, password) = DEMO;
        self.imp().server_row.set_text(address);
        self.set_busy(true);
        let window = self.clone();
        crate::tasks::run(session::probe(address.to_owned(), None), move |outcome| match outcome {
            Ok(offer) => {
                let url = offer.url.clone();
                window.imp().offer.replace(Some(offer));
                let signing_in = window.clone();
                crate::tasks::run(session::sign_in_with_password(url, None, email.to_owned(), password.to_owned()), move |outcome| match outcome {
                    // The demo is Immich's, and so is turning its password sign-in off: no fault of the person's.
                    Err(SignInError::NoPasswords) => {
                        signing_in.set_busy(false);
                        // Translators: A toast when Try the Demo on the sign-in page found that Immich's public demo
                        // server takes no sign-ins at the moment (Immich has switched its password sign-in off).
                        signing_in.toast(tr("Immich's demo is not taking sign-ins at the moment. Try again later"));
                    }
                    outcome => signing_in.finish_sign_in(outcome),
                });
            }
            Err(error) if !matches!(error, SignInError::Certificate(_)) => {
                window.set_busy(false);
                window.toast(verso_desktop::errors::signing_in(&error));
            }
            Err(_) => {
                window.set_busy(false);
                // Translators: A toast when Try the Demo on the sign-in page found that Immich's public demo server's
                // certificate could not be trusted.
                window.toast(tr("Immich's demo could not be reached securely"));
            }
        });
    }

    /// The certificate trusted for `url` as one signs in to it: the one the person trusted just now for this address,
    /// else the one kept for it, where it is the server signed in to.
    fn trusted_for(&self, url: &str) -> Option<immich_api::CertificatePin> {
        let accepted = self.imp().accepted_certificate.borrow().as_ref().filter(|(address, _)| address == url).map(|(_, certificate)| *certificate);
        accepted.or_else(|| session::trusted_certificate_for(url))
    }

    /// Ask whether to trust a certificate the system refused, in Adwaita's own question: what it is, why that matters,
    /// and how to check it; Cancel is the default, and Trust This Certificate runs `on_trust` with its fingerprint.
    pub fn ask_about_certificate(&self, refusal: &immich_api::CertificateRefusal, host: &str, on_trust: impl Fn(&Window, immich_api::CertificatePin) + 'static) {
        let question = session::certificate_question(refusal, host, chrono::Utc::now());
        let dialog = adw::AlertDialog::new(Some(&question.heading), Some(&question.body));
        dialog.set_prefer_wide_layout(true);
        let list = gtk::ListBox::builder().selection_mode(gtk::SelectionMode::None).css_classes(["boxed-list"]).build();
        for detail in &question.details {
            let row = adw::ActionRow::builder()
                .title(glib::markup_escape_text(&detail.title))
                .subtitle(glib::markup_escape_text(&detail.value))
                .subtitle_selectable(true)
                .css_classes(["property"])
                .build();
            // The fingerprints, to compare pair by pair.
            if detail.fingerprint {
                row.add_css_class("monospace");
            }
            list.append(&row);
        }
        dialog.set_extra_child(Some(&list));
        dialog.add_responses(&[("cancel", &question.cancel), ("trust", &question.trust)]);
        dialog.set_response_appearance("trust", adw::ResponseAppearance::Destructive);
        dialog.set_default_response(Some("cancel"));
        dialog.set_close_response("cancel");
        let (weak, certificate) = (self.downgrade(), refusal.certificate.sha256);
        dialog.connect_response(Some("trust"), move |_, _| {
            if let Some(window) = weak.upgrade() {
                on_trust(&window, certificate);
            }
        });
        // Over Preferences where it is open, else it would sit hidden under it.
        match self.preferences_window() {
            Some(preferences) => dialog.present(Some(&preferences)),
            None => dialog.present(Some(self)),
        }
    }

    /// The server's certificate was refused while the library showed: ask about it the first time this certificate
    /// is presented (`asked` is the person's own request, from the banner, which asks again). Trusting it keeps it for
    /// the server, restarts the service with it, and connects again.
    fn certificate_refused(&self, refusal: &immich_api::CertificateRefusal, asked: bool) {
        let presented = refusal.certificate.sha256;
        if !asked && self.imp().asked_certificate.replace(Some(presented)) == Some(presented) {
            return;
        }
        let host = self.session().map(|session| host_of(&session.connection.server)).unwrap_or_default();
        self.ask_about_certificate(refusal, &host, |window, certificate| window.trust_and_reconnect(certificate));
    }

    /// Trust `certificate` for the server signed in to, restart the service with it, and open the library again.
    fn trust_and_reconnect(&self, certificate: immich_api::CertificatePin) {
        self.reconnect(move || session::trust_certificate(certificate));
    }

    /// Forget the certificate trusted for the server (Preferences, Account), and connect again: the person is asked
    /// at once, unless the system trusts the server's certificate by now.
    pub fn forget_certificate(&self) {
        self.imp().asked_certificate.set(None);
        self.reconnect(session::forget_certificate);
    }

    /// Change what is trusted for the server with `change`, restart the service with it, and open the library again.
    fn reconnect(&self, change: impl FnOnce() -> Result<(), String> + Send + 'static) {
        self.set_busy(true);
        let window = self.clone();
        crate::tasks::run(
            async move {
                change()?;
                let started = session::start_service();
                connection::connect().await.map(|connection| (connection, started))
            },
            move |outcome| {
                window.set_busy(false);
                match outcome {
                    Ok((Some(connection), started)) => {
                        if let Err(message) = started {
                            window.toast(&message);
                        }
                        window.start_session(connection);
                    }
                    Ok((None, _)) => window.signed_out(),
                    Err(message) => window.toast(&message),
                }
            },
        );
    }

    fn server_url(&self) -> Option<String> {
        self.imp().offer.borrow().as_ref().map(|offer| offer.url.clone())
    }

    fn begin_browser_sign_in(&self) {
        let Some(url) = self.server_url() else { return };
        let attempt = match BrowserSignIn::new() {
            Ok(attempt) => attempt,
            Err(error) => return self.toast(error.to_string()),
        };
        let (state, challenge) = (attempt.state.clone(), attempt.code_challenge.clone());
        self.imp().attempt.replace(Some(attempt));
        let window = self.clone();
        let trusted = self.trusted_for(&url);
        crate::tasks::run(session::begin_browser_sign_in(url, trusted, state, challenge), move |outcome| match outcome {
            Ok(address) => {
                claim_redirect();
                gtk::UriLauncher::new(&address).launch(Some(&window), gio::Cancellable::NONE, |_| {});
                // Translators: A toast after the sign-in page opened the server's sign-in in the web browser.
                window.toast(tr("Continue in your browser"));
            }
            Err(error) => window.toast(verso_desktop::errors::signing_in(&error)),
        });
    }

    /// A passkey signs in on the server's own page (Immich v4), which sends the browser back with a code for this
    /// attempt, as single sign-on does.
    fn begin_passkey_sign_in(&self) {
        let Some(url) = self.server_url() else { return };
        let attempt = match BrowserSignIn::passkey() {
            Ok(attempt) => attempt,
            Err(error) => return self.toast(error.to_string()),
        };
        let page = verso_core::sign_in::passkey_page(&url, &attempt);
        self.imp().attempt.replace(Some(attempt));
        claim_redirect();
        gtk::UriLauncher::new(&page).launch(Some(self), gio::Cancellable::NONE, |_| {});
        // Translators: A toast after the sign-in page opened the server's sign-in in the web browser.
        self.toast(tr("Continue in your browser"));
    }

    fn handle_redirect(&self, address: &str) {
        // The identity provider turned this attempt down, or it was cancelled there: the attempt is over, and its
        // refusal is what the person reads.
        let refusal = self.imp().attempt.borrow().as_ref().and_then(|attempt| verso_core::sign_in::provider_error(address, &attempt.state));
        if let Some(refusal) = refusal {
            self.imp().attempt.take();
            return self.toast(verso_desktop::errors::signing_in(&SignInError::ProviderRefused(refusal)));
        }
        let belongs = self.imp().attempt.borrow().as_ref().is_some_and(|attempt| verso_core::sign_in::is_redirect_for(address, &attempt.state));
        let (Some(url), true, Some(attempt)) = (self.server_url(), belongs, if belongs { self.imp().attempt.take() } else { None }) else {
            // Translators: A toast when the web browser comes back with a sign-in that is not the one Verso is waiting
            // for (one started before the latest).
            return self.toast(tr("This sign-in belongs to an earlier attempt. Finish the latest one, or sign in again."));
        };
        let window = self.clone();
        self.set_busy(true);
        let trusted = self.trusted_for(&url);
        crate::tasks::run(session::finish_browser_sign_in(url, trusted, address.to_owned(), attempt), move |outcome| window.finish_sign_in(outcome));
    }

    fn sign_in_with_password(&self) {
        let Some(url) = self.server_url() else { return };
        let imp = self.imp();
        let (email, password) = (imp.email_row.text().to_string(), imp.password_row.text().to_string());
        if email.trim().is_empty() || password.is_empty() {
            // Translators: A toast when Sign In on the sign-in page is pressed with the email or password left empty.
            return self.toast(tr("Enter your email and password"));
        }
        self.set_busy(true);
        let window = self.clone();
        let trusted = self.trusted_for(&url);
        crate::tasks::run(session::sign_in_with_password(url, trusted, email, password), move |outcome| window.finish_sign_in(outcome));
    }

    fn sign_in_with_api_key(&self) {
        let Some(url) = self.server_url() else { return };
        let key = self.imp().api_key_row.text().to_string();
        if key.trim().is_empty() {
            // Translators: A toast when Sign In With Key on the sign-in page is pressed with the API key left empty.
            return self.toast(tr("Enter an API key"));
        }
        self.set_busy(true);
        let window = self.clone();
        let trusted = self.trusted_for(&url);
        crate::tasks::run(session::sign_in_with_api_key(url, trusted, key), move |outcome| window.finish_sign_in(outcome));
    }

    fn set_busy(&self, busy: bool) {
        self.imp().navigation.set_sensitive(!busy);
    }

    /// Keep the credential where the service looks for it, start the service (the tray, and the drive once it is on),
    /// then open the library.
    fn finish_sign_in(&self, outcome: Result<SignedIn, SignInError>) {
        let signed_in = match outcome {
            Ok(signed_in) => signed_in,
            Err(error) => {
                self.set_busy(false);
                return self.toast(verso_desktop::errors::signing_in(&error));
            }
        };
        let Some(url) = self.server_url() else { return self.set_busy(false) };
        self.imp().password_row.set_text("");
        self.imp().api_key_row.set_text("");
        let trusted = self.trusted_for(&url);
        self.imp().accepted_certificate.replace(None);
        let window = self.clone();
        crate::tasks::run(
            async move {
                session::store_credential(url, signed_in.credential, trusted).await?;
                let started = session::start_service();
                connection::connect().await.map(|connection| (connection, started))
            },
            move |outcome| {
                window.set_busy(false);
                match outcome {
                    Ok((Some(connection), started)) => {
                        if let Err(message) = started {
                            window.toast(&message);
                        }
                        crate::welcome::signed_in_anew();
                        window.start_session(connection);
                    }
                    Ok((None, _)) => window.toast(tr("Signed in, but the sign-in could not be read back")),
                    Err(message) => window.toast(&message),
                }
            },
        );
    }

    fn start_session(&self, connection: Connection) {
        let (client, answered) = (connection.client.clone(), connection.account.is_some());
        let (weak, refused) = (self.downgrade(), self.downgrade());
        let connectivity = crate::connectivity::Connectivity::new(
            client,
            move || {
                if let Some(window) = weak.upgrade() {
                    window.refresh();
                }
            },
            move |refusal, asked| {
                if let Some(window) = refused.upgrade() {
                    window.certificate_refused(refusal, asked);
                }
            },
        );
        // Started without an answer from the server: find out at once whether it can be reached.
        if !answered {
            connectivity.ask();
        }
        self.imp().connectivity.replace(Some(connectivity));
        let cache = Cache::new(connection.cache_directory(), connection.client.clone());
        let trimmed = cache.clone();
        crate::tasks::runtime().spawn_blocking(move || trimmed.trim());
        let host = host_of(&connection.server);
        let bell = crate::notifications::Bell::new(self, connection.client.clone(), connection.account_key(), host);
        self.imp().bell.replace(Some(bell));
        let maps = crate::map_style::Styles::new(connection.client.clone());
        let tag_marks = crate::tag_marks::TagMarks::new(connection.client.clone());
        let folders = crate::folders_page::FolderContents::new(connection.account_key());
        let session = Rc::new(Session {
            textures: Textures::new(cache),
            connection,
            maps,
            folders,
            tag_marks,
        });
        self.imp().session.replace(Some(session));
        self.gather_tag_marks();
        self.imp().grids.borrow_mut().clear();
        self.sidebar_foot();
        self.fill_sidebar();
        self.fill_account_footer();
        self.imp().navigation.replace_with_tags(&["library"]);
        // A new session's pages, over its client: a session started again (a certificate trusted) shows none of the
        // earlier one's.
        self.imp().shown.replace(String::new());
        self.select_section("library");
        self.now_ready();
        self.refresh_albums();
        // The welcome's pages this device has not seen, once the library shows.
        let weak = self.downgrade();
        glib::idle_add_local_once(move || {
            if let Some(window) = weak.upgrade() {
                crate::welcome::offer(&window);
            }
        });
        // Keep the picture cache to its budgets while the app runs, not only at its start.
        let weak = self.downgrade();
        glib::timeout_add_seconds_local(30 * 60, move || {
            let Some(window) = weak.upgrade() else { return glib::ControlFlow::Break };
            if let Some(session) = window.session() {
                let cache = session.textures.cache().clone();
                crate::tasks::runtime().spawn_blocking(move || cache.trim());
            }
            glib::ControlFlow::Continue
        });
        for address in self.imp().pending.take() {
            self.handle_address(&address);
        }
    }

    /// Sign out of the gallery and the drive (one sign-in serves both), after asking.
    pub fn confirm_sign_out(&self) {
        let window = self.clone();
        // Over Preferences where it is open (the tray's Sign Out… opens it on the account), else it would sit hidden
        // under it, in this window.
        let parent: gtk::Widget = self.preferences_window().map_or_else(|| self.clone().upcast(), |preferences| preferences.upcast());
        crate::dialogs::confirm(
            &parent,
            // Translators: The heading of the dialog that asks before signing out (from the account menu, Preferences
            // or the top bar's menu).
            tr("Sign Out?"),
            // Translators: The text of the dialog that asks before signing out. Verso's drive is Verso Drive, its
            // folder in Files.
            tr("Verso and its drive sign out together, and what Verso keeps on this computer (thumbnails, and the photos and videos it downloaded) is removed. Files you downloaded to a folder of your own stay. Your library on the server stays as it is."),
            // Translators: The button of the dialog that asks before signing out, which signs out. A verb.
            tr("Sign Out"),
            true,
            move || {
                let shown = window.clone();
                crate::tasks::run(async { session::disconnect() }, move |outcome| match outcome {
                    Ok(()) => {
                        if let Some(preferences) = shown.preferences_window() {
                            preferences.close();
                        }
                        // Every window of the app shows the account: all of them sign out.
                        let windows: Vec<Window> = shown.application().map(|application| application.windows().into_iter().filter_map(|window| window.downcast::<Window>().ok()).collect()).unwrap_or_default();
                        for window in windows {
                            window.signed_out();
                        }
                        // Translators: A toast after Verso signed out.
                        shown.toast(tr("Signed out"));
                    }
                    Err(message) => shown.toast(&message),
                });
            },
        );
    }

    /// Leave the account: the session, its cache, the albums and pages go, and the sign-in shows.
    fn signed_out(&self) {
        self.close_viewer();
        self.imp().connectivity.take();
        self.imp().bell.take();
        if let Some(session) = self.imp().session.take() {
            let _ = std::fs::remove_dir_all(session.connection.cache_directory());
        }
        crate::video_server::forget();
        self.imp().albums.borrow_mut().clear();
        self.imp().grids.borrow_mut().clear();
        self.imp().shown.replace(String::new());
        self.show_connect();
    }

    // --- The sidebar and its pages ---

    fn fill_sidebar(&self) {
        // Refilling selects the page shown again, which must not open it again (it would pop an album's page).
        self.imp().filling.set(true);
        self.fill_sidebar_rows();
        self.imp().filling.set(false);
    }

    fn fill_sidebar_rows(&self) {
        let sidebar = &self.imp().sidebar;
        sidebar.remove_all();
        let with_api_key = self.session().is_some_and(|session| session.connection.with_api_key);
        let editing = self.imp().editing_sidebar.get();
        // The sections in the order Edit Sidebar arranged, each with its pages, and what is hidden (`sidebar::Layout`).
        let layout = sidebar_layout();
        let albums = self.imp().albums.borrow().clone();
        for section in layout.sections() {
            let title = section_title(section);
            let pages: Vec<&Entry> = layout.pages_in(&section.id).into_iter().filter_map(page_entry).filter(|(id, _, _)| !(*id == "locked" && with_api_key)).collect();
            if editing {
                sidebar.append(&self.editing_section_row(&layout, section, &title, !section.hidden));
                for (id, title, icon) in pages {
                    // The Library always shows, so the sidebar never empties.
                    let shown = (*id != "library").then(|| !layout.is_hidden(id));
                    sidebar.append(&self.editing_page_row(&layout, id, tr(title), icon, shown));
                }
                continue;
            }
            if section.hidden {
                continue;
            }
            if let Some((album_section, filter)) = album_section_of(&section.id) {
                self.append_album_section(&albums, album_section, filter, &title);
                continue;
            }
            let pages: Vec<&Entry> = pages.into_iter().filter(|(id, _, _)| *id == "library" || !layout.is_hidden(id)).collect();
            if pages.is_empty() {
                continue;
            }
            sidebar.append(&heading_row(&title));
            for (id, title, icon) in pages {
                sidebar.append(&entry_row(id, tr(title), icon));
            }
        }
        if !editing && !self.imp().shown.borrow().is_empty() {
            let shown = self.imp().shown.borrow().clone();
            self.mark_selected(&shown);
        }
    }

    /// An album section: its heading with its Show and Sort menu, as many albums as chosen there, in its order, and Show
    /// All when there are more, as the Mac gallery lists them.
    fn append_album_section(&self, albums: &[Album], section: albums::Section, filter: album_view::Filter, title: &str) {
        let sidebar = &self.imp().sidebar;
        let (limit, sort_by) = section.load(verso_desktop::settings::shared());
        let (listed, cut) = section.albums(albums, sort_by, limit);
        if listed.is_empty() {
            return;
        }
        sidebar.append(&album_heading_row(title, section));
        for album in &listed {
            sidebar.append(&self.album_row(album));
        }
        if cut {
            let row = entry_row(
                &format!("albums-filter:{}", filter.code()),
                // Translators: The last row of an album section in the window's sidebar (My Albums, Shared Albums),
                // when it lists only some of them, which opens the Albums page with them all.
                tr("Show All"),
                "view-more-horizontal-symbolic",
            );
            row.add_css_class("dim-label");
            sidebar.append(&row);
        }
    }

    /// A section in Edit Sidebar: its switch, its menu (Rename and Delete for the user's own, Move Up and Down for
    /// every one), and a place to drop a page, at the section's start.
    fn editing_section_row(&self, layout: &verso_desktop::sidebar::Layout, section: &verso_desktop::sidebar::Section, title: &str, shown: bool) -> gtk::ListBoxRow {
        let menu = gio::Menu::new();
        let target = |op: &str| format!("win.sidebar-edit::{op}:{}", section.id);
        if section.is_custom() {
            // Translators: An item in a menu that renames something, after asking for the new name: a section of
            // the sidebar the user made (while the sidebar is edited), a person on the People page.
            menu.append(Some(tr("Rename…")), Some(&target("section-rename")));
        }
        let moving = gio::Menu::new();
        // Translators: An item in the menu of a row while the window's sidebar is edited, which moves the page or
        // section one place up.
        moving.append(Some(tr("Move Up")), Some(&target("section-up")));
        // Translators: An item in the menu of a row while the window's sidebar is edited, which moves the page or
        // section one place down.
        moving.append(Some(tr("Move Down")), Some(&target("section-down")));
        menu.append_section(None, &moving);
        if section.is_custom() {
            let leaving = gio::Menu::new();
            // Translators: An item in the menu of a section the user made, while the window's sidebar is edited, that
            // deletes the section (its pages move to another).
            leaving.append(Some(tr("Delete Section")), Some(&target("section-delete")));
            menu.append_section(None, &leaving);
        }
        let row = editing_row(&format!("section:{}", section.id), title, None, Some(shown), Some(&menu));
        if layout.takes_pages(&section.id) {
            let (first, id) = (layout.pages_in(&section.id).first().map(|page| (*page).to_owned()), section.id.clone());
            self.accept_page_drops(&row, move |page, _| match &first {
                Some(first) => format!("page-before:{page}:{first}"),
                None => format!("page-to:{page}:{id}"),
            });
        }
        row
    }

    /// A page in Edit Sidebar: a handle to drag it by, its switch, and its menu: Move Up, Move Down, and Move To each
    /// other section that takes pages.
    fn editing_page_row(&self, layout: &verso_desktop::sidebar::Layout, id: &str, title: &str, icon: &str, shown: Option<bool>) -> gtk::ListBoxRow {
        let menu = gio::Menu::new();
        let moving = gio::Menu::new();
        moving.append(Some(tr("Move Up")), Some(&format!("win.sidebar-edit::page-up:{id}")));
        moving.append(Some(tr("Move Down")), Some(&format!("win.sidebar-edit::page-down:{id}")));
        menu.append_section(None, &moving);
        let here = layout.section_of(id).unwrap_or_default().to_owned();
        let to = gio::Menu::new();
        for section in layout.sections().iter().filter(|section| section.id != here && layout.takes_pages(&section.id)) {
            to.append(Some(&section_title(section)), Some(&format!("win.sidebar-edit::page-to:{id}:{}", section.id)));
        }
        if to.n_items() > 0 {
            // Translators: A submenu in the menu of a page's row while the window's sidebar is edited, listing the
            // sections the page can be moved to.
            menu.append_submenu(Some(tr("Move To")), &to);
        }
        let row = editing_row(id, title, Some(icon), shown, Some(&menu));
        // Dragged by the row, onto another page (before it, or after it past its middle) or a section's heading.
        let source = gtk::DragSource::builder().actions(gdk::DragAction::MOVE).build();
        let dragged = format!("{SIDEBAR_DRAG}{id}");
        source.connect_prepare(move |_, _, _| Some(gdk::ContentProvider::for_value(&dragged.to_value())));
        let weak_row = row.downgrade();
        source.connect_drag_begin(move |source, _| {
            if let Some(row) = weak_row.upgrade() {
                source.set_icon(Some(&gtk::WidgetPaintable::new(Some(&row))), 0, 0);
            }
        });
        row.add_controller(source);
        let pages: Vec<String> = layout.pages_in(&here).into_iter().map(str::to_owned).collect();
        let (target, section) = (id.to_owned(), here);
        self.accept_page_drops(&row, move |page, after| {
            let next = if after { pages.iter().position(|known| *known == target).and_then(|index| pages.get(index + 1)).cloned() } else { Some(target.clone()) };
            match next {
                Some(before) => format!("page-before:{page}:{before}"),
                None => format!("page-to:{page}:{section}"),
            }
        });
        row
    }

    /// Let pages be dropped on `row`: `request` makes the layout's change from the page and whether it fell past the
    /// row's middle. A line shows where it would land.
    fn accept_page_drops(&self, row: &gtk::ListBoxRow, request: impl Fn(&str, bool) -> String + 'static) {
        let drop = gtk::DropTarget::new(String::static_type(), gdk::DragAction::MOVE);
        let below = |row: &gtk::ListBoxRow, y: f64| row.css_classes().iter().any(|class| class == "verso-sidebar-section") || y > f64::from(row.height()) / 2.0;
        drop.connect_motion(move |target, _, y| {
            if let Some(row) = target.widget().and_downcast::<gtk::ListBoxRow>() {
                let after = below(&row, y);
                row.remove_css_class(if after { "verso-drop-before" } else { "verso-drop-after" });
                row.add_css_class(if after { "verso-drop-after" } else { "verso-drop-before" });
            }
            gdk::DragAction::MOVE
        });
        drop.connect_leave(|target| {
            if let Some(row) = target.widget() {
                row.remove_css_class("verso-drop-before");
                row.remove_css_class("verso-drop-after");
            }
        });
        let weak = self.downgrade();
        drop.connect_drop(move |target, value, _, y| {
            let (Some(window), Ok(text)) = (weak.upgrade(), value.get::<String>()) else { return false };
            let Some(page) = text.strip_prefix(SIDEBAR_DRAG) else { return false };
            let Some(row) = target.widget().and_downcast::<gtk::ListBoxRow>() else { return false };
            let after = below(&row, y);
            let request = request(page, after);
            // After the drop has finished: the change fills the sidebar again, taking this row away.
            glib::idle_add_local_once(move || window.edit_layout(&request));
            true
        });
        row.add_controller(drop);
    }

    /// Change the sidebar's layout, as Edit Sidebar's menus, drags and New Section ask (`op:arguments`), remember it,
    /// and fill the sidebar again.
    fn edit_layout(&self, request: &str) {
        let settings = verso_desktop::settings::shared();
        let mut layout = sidebar_layout();
        let (op, rest) = request.split_once(':').unwrap_or((request, ""));
        let two = || rest.split_once(':').unwrap_or((rest, ""));
        let changed = match op {
            "page-up" => layout.step_page(rest, -1),
            "page-down" => layout.step_page(rest, 1),
            "page-to" => {
                let (page, section) = two();
                layout.move_page(page, section, None)
            }
            "page-before" => {
                let (page, before) = two();
                let section = layout.section_of(before).unwrap_or_default().to_owned();
                layout.move_page(page, &section, Some(before))
            }
            "section-up" => layout.shift_section(rest, -1),
            "section-down" => layout.shift_section(rest, 1),
            // Its hiding goes with it.
            "section-delete" => layout.remove_section(rest),
            "section-rename" | "section-new" => {
                let current = layout.section(rest).and_then(|section| section.name.clone()).unwrap_or_default();
                let (heading, yes) = if op == "section-new" {
                    (
                        // Translators: The heading of the dialog that asks for the name of a new section of the
                        // window's sidebar.
                        tr("New Section"),
                        // Translators: The button of a dialog that adds what it names or picks: a new section of the
                        // sidebar, the photos picked for an album or a shared link, a person to share with. A verb.
                        tr("Add"),
                    )
                } else {
                    (
                        // Translators: The heading of the dialog that asks for a new name for a section of the
                        // window's sidebar the user made.
                        tr("Rename Section"),
                        // Translators: The button of a dialog that renames something (a section of the sidebar, a
                        // person), and the heading of the dialog that renames a person. A verb.
                        tr("Rename"),
                    )
                };
                let (weak, id, new) = (self.downgrade(), rest.to_owned(), op == "section-new");
                crate::dialogs::ask_text(self, heading, tr("Name"), &current, yes, move |name| {
                    let Some(window) = weak.upgrade() else { return };
                    let mut layout = sidebar_layout();
                    let changed = if new { layout.add_section(&name).is_some() } else { layout.rename_section(&id, &name) };
                    if changed {
                        verso_desktop::sidebar::save(verso_desktop::settings::shared(), &layout);
                        window.fill_sidebar();
                    }
                });
                false
            }
            _ => false,
        };
        if changed {
            verso_desktop::sidebar::save(settings, &layout);
            self.fill_sidebar();
        }
    }

    /// The sidebar's foot, made once: Edit Sidebar's Reset and Done while it is on, the import while there is one
    /// (`imports`), and the account with the notifications' bell (`notifications`) and Edit Sidebar's button.
    fn sidebar_foot(&self) -> gtk::Box {
        if let Some(foot) = self.imp().sidebar_foot.borrow().clone() {
            return foot;
        }
        let foot = gtk::Box::builder().orientation(gtk::Orientation::Vertical).build();
        if let Some(imports) = self.imp().imports.borrow().as_ref() {
            foot.append(imports.widget());
        }
        if let Some(toolbar) = self.imp().sidebar.ancestor(adw::ToolbarView::static_type()).and_downcast::<adw::ToolbarView>() {
            toolbar.add_bottom_bar(&foot);
        }
        self.imp().sidebar_foot.replace(Some(foot.clone()));
        foot
    }

    /// Keep one of Verso's notifications, in the bell beside the account.
    pub fn keep_notification(&self, notification: verso_desktop::notifications::Notification) {
        let bell = self.imp().bell.borrow().clone();
        if let Some(bell) = bell {
            bell.add(notification);
        }
    }

    /// The account at the bottom of the sidebar, as the Mac gallery's: a button with its picture, its name and server
    /// and an arrow, lighting up under the pointer, opening a menu with the name, email and storage used, Account
    /// Settings, Preferences, Administration for an admin, and Sign Out; and beside it the notifications' bell and Edit
    /// Sidebar's button.
    pub fn fill_account_footer(&self) {
        let Some(session) = self.session() else { return };
        if let Some(account) = session.connection.account.clone() {
            self.build_account_footer(&account);
        }
        // Read again, so a new name, picture or storage shows.
        let (client, weak) = (session.connection.client.clone(), self.downgrade());
        crate::tasks::run(async move { client.me().await.ok() }, move |account| {
            if let (Some(window), Some(account)) = (weak.upgrade(), account) {
                window.build_account_footer(&account);
            }
        });
    }

    fn build_account_footer(&self, account: &immich_api::UserDetails) {
        let Some(session) = self.session() else { return };
        let existing = self.imp().account_footer.borrow().clone();
        let footer = match existing {
            Some(footer) => footer,
            None => {
                let footer = gtk::Box::builder().spacing(6).margin_top(6).margin_bottom(6).margin_start(6).margin_end(6).build();
                self.sidebar_foot().append(&footer);
                self.imp().account_footer.replace(Some(footer.clone()));
                footer
            }
        };
        while let Some(child) = footer.first_child() {
            footer.remove(&child);
        }
        let name = if account.name.trim().is_empty() { account.email.clone() } else { account.name.clone() };
        let avatar = adw::Avatar::new(28, Some(&name), true);
        let host = host_of(&session.connection.server);
        let used = account.quota_usage_in_bytes.map(|used| match account.quota_size_in_bytes.filter(|quota| *quota > 0) {
            // Translators: The storage the account uses on the server, under its name at the foot of the window's
            // sidebar and in the account's menu. {used} and {quota} are sizes, as "12.3 GB" and "100 GB".
            Some(quota) => tr("{used} of {quota} used").replace("{used}", &text::size(used)).replace("{quota}", &text::size(quota)),
            None => tr("{used} used").replace("{used}", &text::size(used)),
        });
        // Under the name, the storage used, as on the Mac: it says more at a glance than the server's address, which
        // the menu has (the address where the storage is not known).
        let labels = gtk::Box::builder().orientation(gtk::Orientation::Vertical).valign(gtk::Align::Center).build();
        labels.append(&gtk::Label::builder().label(&name).xalign(0.0).ellipsize(gtk::pango::EllipsizeMode::End).build());
        labels.append(&gtk::Label::builder().label(used.as_deref().unwrap_or(&host)).xalign(0.0).ellipsize(gtk::pango::EllipsizeMode::End).css_classes(["caption", "dim-label"]).build());
        let content = gtk::Box::builder().spacing(8).build();
        content.append(&avatar);
        labels.set_hexpand(true);
        content.append(&labels);
        // The menu opens upward: the arrow says the row is a menu.
        content.append(&gtk::Image::builder().icon_name("pan-up-symbolic").css_classes(["dim-label"]).valign(gtk::Align::Center).build());
        // Who is signed in, at the menu's top: the name, then the email, the storage used, the server's address and its
        // Immich version, as information.
        let menu = gio::Menu::new();
        let who = gio::Menu::new();
        let card = gio::MenuItem::new(None, None);
        card.set_attribute_value("custom", Some(&"account".to_variant()));
        who.append_item(&card);
        menu.append_section(None, &who);
        let settings = gio::Menu::new();
        // Translators: An item in the account's menu at the foot of the window's sidebar that opens the account's
        // settings on the server (name, password, its features).
        settings.append(Some(tr("Account Settings…")), Some("win.account-settings"));
        settings.append(Some(tr("Preferences…")), Some("app.preferences"));
        if session.connection.is_admin() {
            // Translators: An item in the account's menu at the foot of the window's sidebar, for the server's
            // administrators, that opens the server's administration.
            settings.append(Some(tr("Administration…")), Some("win.administration"));
        }
        menu.append_section(None, &settings);
        let leaving = gio::Menu::new();
        leaving.append(Some(tr("Sign Out…")), Some("win.sign-out"));
        menu.append_section(None, &leaving);
        let button = gtk::MenuButton::builder().child(&content).menu_model(&menu).hexpand(true).css_classes(["verso-account"]).tooltip_text(tr("Account")).build();
        if let Some(popover) = button.popover().and_downcast::<gtk::PopoverMenu>() {
            let details = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(2).margin_start(12).margin_end(12).margin_top(6).margin_bottom(6).build();
            details.append(&gtk::Label::builder().label(&name).xalign(0.0).css_classes(["heading"]).build());
            for line in std::iter::once(account.email.clone()).chain(used).chain(std::iter::once(session.connection.server.clone())) {
                details.append(&gtk::Label::builder().label(&line).xalign(0.0).css_classes(["caption", "dim-label"]).build());
            }
            let client = session.connection.client.clone();
            let weak_details = details.downgrade();
            crate::tasks::run(async move { client.server_about().await.ok() }, move |about| {
                if let (Some(details), Some(about)) = (weak_details.upgrade(), about) {
                    // Translators: A line in the account's menu at the foot of the window's sidebar: the version of
                    // Immich the server runs. {version} is the version, as "v2.3.1".
                    let version = tr("Immich {version}").replace("{version}", &about.version);
                    details.append(&gtk::Label::builder().label(&version).xalign(0.0).css_classes(["caption", "dim-label"]).build());
                }
            });
            popover.add_child(&details, "account");
        }
        footer.append(&button);
        if let Some(bell) = self.imp().bell.borrow().as_ref() {
            footer.append(&bell.button);
        }
        let edit = gtk::ToggleButton::builder()
            .icon_name("document-edit-symbolic")
            // Translators: The tooltip of the pencil button at the foot of the window's sidebar, which turns editing
            // the sidebar on or off: which pages and sections show, and in which order.
            .tooltip_text(tr("Edit Sidebar"))
            .active(self.imp().editing_sidebar.get())
            .valign(gtk::Align::Center)
            .css_classes(["flat"])
            .build();
        let weak = self.downgrade();
        edit.connect_toggled(move |edit| {
            if let Some(window) = weak.upgrade().filter(|window| window.imp().editing_sidebar.get() != edit.is_active()) {
                window.edit_sidebar(edit.is_active());
            }
        });
        footer.append(&edit);
        self.imp().edit_button.replace(Some(edit));
        let (client, user_id, weak_avatar) = (session.connection.client.clone(), account.id.clone(), avatar.downgrade());
        crate::tasks::run(async move { client.profile_image(&user_id).await.ok().map(|media| media.bytes.to_vec()) }, move |picture| {
            if let (Some(avatar), Some(bytes)) = (weak_avatar.upgrade(), picture) {
                if let Ok(texture) = gtk::gdk::Texture::from_bytes(&glib::Bytes::from_owned(bytes)) {
                    avatar.set_custom_image(Some(&texture));
                }
            }
        });
    }

    /// Edit Sidebar on or off: on, each page and section shows with a switch, and Reset and Done show under the list,
    /// above the account. Shown and hidden, not revealed: the revealer kept its room after Done.
    pub fn edit_sidebar(&self, on: bool) {
        self.imp().editing_sidebar.set(on);
        if let Some(edit) = self.imp().edit_button.borrow().as_ref().filter(|edit| edit.is_active() != on) {
            edit.set_active(on);
        }
        if self.imp().sidebar_bar.borrow().is_none() {
            // Translators: A button at the foot of the window's sidebar while it is edited, which asks before
            // putting the sidebar back as it first was.
            let reset = gtk::Button::builder().label(tr("Reset Sidebar…")).build();
            let done = gtk::Button::builder().label(tr("Done")).css_classes(["suggested-action"]).build();
            let add = gtk::Button::builder()
                .icon_name("list-add-symbolic")
                // Translators: The tooltip of the plus button at the foot of the window's sidebar while it is edited,
                // which asks for the name of a new section.
                .tooltip_text(tr("New Section…"))
                .action_name("win.sidebar-edit")
                .action_target(&"section-new:".to_variant())
                .build();
            let bar = gtk::ActionBar::new();
            bar.pack_start(&reset);
            bar.pack_end(&done);
            bar.pack_end(&add);
            self.sidebar_foot().prepend(&bar);
            let weak = self.downgrade();
            done.connect_clicked(move |_| {
                if let Some(window) = weak.upgrade() {
                    window.edit_sidebar(false);
                }
            });
            let weak = self.downgrade();
            reset.connect_clicked(move |_| {
                let Some(window) = weak.upgrade() else { return };
                let again = window.downgrade();
                crate::dialogs::confirm(
                    &window,
                    // Translators: The heading of the dialog that asks before the window's sidebar is put back as it
                    // first was.
                    tr("Reset the Sidebar?"),
                    // Translators: The text of the dialog that asks before the window's sidebar is put back as it
                    // first was. "Your own sections" are those the user made.
                    tr("Every page and section shows again, where it first was, and your own sections go."),
                    // Translators: The button of the dialog that asks before the window's sidebar is put back as it
                    // first was. A verb.
                    tr("Reset"),
                    false,
                    move || {
                        if let Some(window) = again.upgrade() {
                            verso_desktop::sidebar::reset(verso_desktop::settings::shared());
                            window.fill_sidebar();
                        }
                    },
                );
            });
            self.imp().sidebar_bar.replace(Some(bar));
        }
        if let Some(bar) = self.imp().sidebar_bar.borrow().as_ref() {
            bar.set_visible(on);
        }
        self.fill_sidebar();
    }

    /// A sidebar row for an album: its cover, small, and its name. Files dropped on it are imported into the album.
    fn album_row(&self, album: &Album) -> gtk::ListBoxRow {
        let picture = gtk::Picture::builder().content_fit(gtk::ContentFit::Cover).can_shrink(true).build();
        let cover = crate::collections::SquareFrame::new(20, &picture);
        cover.add_css_class("gallery-sidebar-cover");
        cover.set_valign(gtk::Align::Center);
        if let (Some(session), Some(id)) = (self.session(), album.thumbnail_asset_id.clone()) {
            let weak = picture.downgrade();
            session.textures.get(verso_desktop::images::Kind::Thumbnail, &id, None, move |texture| {
                if let (Some(picture), Some(texture)) = (weak.upgrade(), texture) {
                    picture.set_paintable(Some(&texture));
                }
            });
        }
        let content = gtk::Box::builder().spacing(12).build();
        content.append(&cover);
        content.append(&gtk::Label::builder().label(&album.name).xalign(0.0).ellipsize(gtk::pango::EllipsizeMode::End).build());
        let row = gtk::ListBoxRow::builder().child(&content).name(format!("album:{}", album.id)).build();
        self.take_imports_into(&row, &album.id);
        row
    }

    /// Mark the sidebar's row for `id`; a page with none (Search, from the header) leaves no row marked.
    fn mark_selected(&self, id: &str) {
        let sidebar = &self.imp().sidebar;
        let mut index = 0;
        while let Some(row) = sidebar.row_at_index(index) {
            if row.widget_name() == id {
                if sidebar.selected_row().as_ref() != Some(&row) {
                    sidebar.select_row(Some(&row));
                }
                return;
            }
            index += 1;
        }
        sidebar.unselect_all();
    }

    /// The sidebar page shown, by id.
    pub fn shown_section(&self) -> String {
        self.imp().shown.borrow().clone()
    }

    /// Show a section from its start, read again, even when it is the one shown.
    pub fn reopen_section(&self, id: &str) {
        self.mark_selected(id);
        self.show_section(id);
    }

    /// Photos are being found or imported.
    pub fn importing(&self) -> bool {
        self.imp().imports.borrow().as_ref().is_some_and(|imports| imports.busy())
    }

    pub fn select_section(&self, id: &str) {
        self.mark_selected(id);
        if *self.imp().shown.borrow() != id {
            self.show_section(id);
        }
    }

    fn show_section(&self, id: &str) {
        if self.session().is_none() {
            return;
        }
        self.imp().shown.replace(id.to_owned());
        let page = self.section_page(id);
        self.imp().content_page.set_title(&page.title());
        self.imp().content_view.replace(&[page]);
        self.imp().split_view.set_show_content(true);
    }

    fn section_page(&self, id: &str) -> adw::NavigationPage {
        let grid_page = |spec: Spec| pages::grid_page(self, spec).0;
        match id {
            "library" => grid_page(
                Spec::new(tr("Library"), Source::Timeline(TimelineScope::LibraryStacked), Kind::Library)
                    .arranged(GridPage::Library)
                    // Translators: The heading the Library shows when the account has no photos or videos at all.
                    .empty(tr("No Photos Yet"), "image-x-generic-symbolic"),
            ),
            "favorites" => grid_page(
                Spec::new(tr_in("page", "Favorites"), Source::Timeline(TimelineScope::Favorites), Kind::Favorites)
                    .arranged(GridPage::Favorites)
                    // Translators: The heading the Favorites page shows when no photo is a favorite.
                    .empty(tr("No Favorites"), "verso-heart-symbolic"),
            ),
            "videos" => grid_page(
                Spec::new(tr("Videos"), Source::Search(Box::new(library::videos_query())), Kind::Plain)
                    .arranged(GridPage::Videos)
                    // Translators: The heading the Videos page shows when the library has no videos.
                    .empty(tr("No Videos"), "video-x-generic-symbolic"),
            ),
            "archive" => grid_page(
                Spec::new(tr_in("page", "Archive"), Source::Timeline(TimelineScope::Archive), Kind::Archive)
                    .arranged(GridPage::Archive)
                    // Translators: The heading the Archive page shows when no photo is archived.
                    .empty(tr("Nothing Archived"), "package-x-generic-symbolic"),
            ),
            "trash" => grid_page(self.trash_spec()),
            "locked" => crate::collections::locked_page(self),
            "albums" => crate::albums_page::albums_page(self),
            "people" => crate::people_page::people_page(self),
            "map" => crate::map::map_page(self),
            "places" => crate::explore::places_page(self),
            "search" => crate::search_page::search_page(self),
            "memories" => crate::memories::memories_page(self),
            "tags" => crate::utility_pages::tags_page(self),
            "folders" => crate::folders_page::folders_page(self),
            "shared-links" => crate::links_page::shared_links_page(self),
            "partners" => crate::utility_pages::partners_page(self),
            "duplicates" => crate::utility_pages::duplicates_page(self),
            "large-files" => crate::explore::large_files_page(self),
            "assign-location" => crate::explore::assign_location_page(self),
            other if other.starts_with("albums-filter:") => {
                // A section's Show All: the Albums page, showing that section's albums.
                if let Some(filter) = album_view::Filter::from_code(&other["albums-filter:".len()..]) {
                    let settings = verso_desktop::settings::shared();
                    let arrangement = album_view::Arrangement { filter, ..albums::load(settings) };
                    albums::save(&arrangement, settings);
                }
                crate::albums_page::albums_page(self)
            }
            other => match other.strip_prefix("album:") {
                Some(album_id) => {
                    let name = self.imp().albums.borrow().iter().find(|album| album.id == album_id).map(|album| album.name.clone()).unwrap_or_default();
                    crate::album_page::album_page(self, album_id, &name)
                }
                // Translators: The heading of a page the window cannot show yet (a page a newer Verso added to the
                // sidebar).
                None => pages::message_page(other, tr("Not Here Yet"), "", "dialog-question-symbolic"),
            },
        }
    }

    fn trash_spec(&self) -> Spec {
        let mut spec = Spec::new(tr("Recently Deleted"), Source::Timeline(TimelineScope::Trash), Kind::Trash)
            // Translators: The heading Recently Deleted shows when nothing is in the trash.
            .empty(tr("The Trash Is Empty"), "user-trash-symbolic");
        let menu = gio::Menu::new();
        // Translators: An item in the More menu of Recently Deleted that brings everything in the trash back.
        menu.append(Some(tr("Restore All")), Some("page.restore-all"));
        // Translators: An item in the More menu of Recently Deleted that asks before deleting everything in the
        // trash for good.
        menu.append(Some(tr("Empty Trash…")), Some("page.empty-trash"));
        spec.menu = Some(menu);
        let restore = gio::SimpleAction::new("restore-all", None);
        let weak = self.downgrade();
        restore.connect_activate(move |_, _| {
            let Some(window) = weak.upgrade() else { return };
            let Some(session) = window.session() else { return };
            let client = session.connection.client.clone();
            let shown = window.clone();
            crate::tasks::run(async move { client.restore_trash().await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| {
                match outcome {
                    Ok(count) => shown.toast(tr_n("Restored {count} item", "Restored {count} items", count).replace("{count}", &count.to_string())),
                    Err(message) => shown.toast(&message),
                }
                shown.refresh();
            });
        });
        let empty = gio::SimpleAction::new("empty-trash", None);
        let weak = self.downgrade();
        empty.connect_activate(move |_, _| {
            let Some(window) = weak.upgrade() else { return };
            let shown = window.clone();
            crate::dialogs::confirm(
                &window,
                // Translators: The heading of the dialog that asks before everything in Recently Deleted is deleted
                // for good.
                tr("Empty the Trash?"),
                // Translators: The text of the dialog that asks before everything in Recently Deleted is deleted for
                // good.
                tr("Everything in Recently Deleted is deleted from Immich for good. This cannot be undone."),
                // Translators: The button of the dialog that asks before everything in Recently Deleted is deleted
                // for good. A verb.
                tr("Empty Trash"),
                true,
                move || {
                    let Some(session) = shown.session() else { return };
                    let client = session.connection.client.clone();
                    let done = shown.clone();
                    crate::tasks::run(async move { verso_desktop::actions::empty_trash(&client).await }, move |outcome| {
                        match outcome {
                            Ok(count) => done.toast(
                                // Translators: A toast after the trash was emptied. {count} is how many photos and
                                // videos were deleted for good.
                                tr_n("Deleted {count} item for good", "Deleted {count} items for good", count)
                                    .replace("{count}", &count.to_string()),
                            ),
                            Err(message) => done.toast(&message),
                        }
                        done.refresh();
                    });
                },
            );
        });
        spec.actions = vec![restore, empty];
        spec
    }

    /// Open a page on top of the section shown (an album from the albums page, say).
    pub fn push_page(&self, page: &adw::NavigationPage) {
        self.imp().content_view.push(page);
        self.imp().split_view.set_show_content(true);
    }

    /// Show `page` as the section's own (the Locked Folder's photos once unlocked).
    pub fn replace_section_page(&self, page: &adw::NavigationPage) {
        self.imp().content_view.replace(std::slice::from_ref(page));
    }

    pub fn open_album(&self, id: &str, name: &str) {
        let page = crate::album_page::album_page(self, id, name);
        self.push_page(&page);
    }

    /// Show an album's page again, read anew, in place of the one shown (after the album changed).
    pub fn open_album_again(&self, id: &str, name: &str) {
        let shown = self.imp().content_view.visible_page();
        if shown.as_ref().and_then(|page| page.tag()).as_deref() == Some(&format!("album:{id}")) {
            let page = crate::album_page::album_page(self, id, name);
            let mut stack: Vec<adw::NavigationPage> = Vec::new();
            let pages = self.imp().content_view.navigation_stack();
            for position in 0..pages.n_items() {
                if let Some(known) = pages.item(position).and_downcast::<adw::NavigationPage>() {
                    stack.push(if Some(&known) == shown.as_ref() { page.clone() } else { known });
                }
            }
            self.imp().content_view.replace(&stack);
        }
    }

    /// A smart album's page: its search, run as it opens (`albums_page::smart_album_page`).
    pub fn open_smart_album(&self, album: &verso_core::smart_albums::SmartAlbum) {
        let page = crate::albums_page::smart_album_page(self, album);
        self.push_page(&page);
    }

    /// Show `page` in place of the page shown (a smart album's, after its rules changed).
    pub fn replace_shown_page(&self, page: &adw::NavigationPage) {
        let shown = self.imp().content_view.visible_page();
        let pages = self.imp().content_view.navigation_stack();
        let stack: Vec<adw::NavigationPage> = (0..pages.n_items())
            .filter_map(|position| pages.item(position).and_downcast::<adw::NavigationPage>())
            .map(|known| if Some(&known) == shown.as_ref() { page.clone() } else { known })
            .collect();
        self.imp().content_view.replace(&stack);
    }

    /// Back from the page shown (a smart album's, once deleted).
    pub fn pop_page(&self) {
        self.imp().content_view.pop();
    }

    pub fn open_person(&self, id: &str, name: &str) {
        let page = crate::people_page::person_page(self, id, name);
        self.push_page(&page);
    }

    /// Show a photo in the Library, selected, at its month (Show in All Photos).
    pub fn show_in_library(&self, tile: &Tile) {
        self.show_on_page("library", tile);
    }

    /// Show in Archive: an archived photo met elsewhere (an album, a search), in its place in the Archive.
    pub fn show_in_archive(&self, tile: &Tile) {
        self.show_on_page("archive", tile);
    }

    /// The sidebar's page `section`, at the photo `tile` in its month.
    fn show_on_page(&self, section: &str, tile: &Tile) {
        self.select_section(section);
        let Some(month) = immich_api::YearMonth::new(chrono::Datelike::year(&tile.taken), chrono::Datelike::month(&tile.taken)) else { return };
        if let Some(grid) = self.current_grid() {
            grid.reveal(month, &tile.id);
        }
    }

    /// Whether the page is still among the content's pages: shown, or under one pushed over it.
    pub fn holds_page(&self, page: &adw::NavigationPage) -> bool {
        let stack = self.imp().content_view.navigation_stack();
        (0..stack.n_items()).any(|position| stack.item(position).is_some_and(|item| item == *page.upcast_ref::<glib::Object>()))
    }

    /// Read every grid of the window again, after a change that shows in more than one (a stack's primary, say).
    /// While photos are imported: the grids show those come in so far, reading again only the months that changed, and
    /// an album's page its header.
    pub fn show_imports_so_far(&self) {
        let grids: Vec<Grid> = self.imp().grids.borrow().iter().filter(|(page, _)| page.upgrade().is_some()).map(|(_, grid)| grid.clone()).collect();
        for grid in grids {
            grid.reread_changed();
        }
        if let Some(page) = self.imp().content_view.visible_page() {
            let _ = page.activate_action("page.reread", None);
        }
    }

    pub fn reload_grids(&self) {
        let grids: Vec<Grid> = self.imp().grids.borrow().iter().filter(|(page, _)| page.upgrade().is_some()).map(|(_, grid)| grid.clone()).collect();
        for grid in grids {
            grid.reload();
        }
    }

    /// Draw the tiles of every grid of the window again as they are: the tag mark changed.
    pub fn redraw_grids(&self) {
        let grids: Vec<Grid> = self.imp().grids.borrow().iter().filter(|(page, _)| page.upgrade().is_some()).map(|(_, grid)| grid.clone()).collect();
        for grid in grids {
            grid.redraw();
        }
    }

    /// Gather the photos with tags again for the tag mark (`grid.tags`; nothing is asked while it is off), and draw the
    /// grids with it once they are here.
    pub fn gather_tag_marks(&self) {
        let Some(session) = self.session() else { return };
        let weak = self.downgrade();
        session.tag_marks.gather(move || {
            if let Some(window) = weak.upgrade() {
                window.redraw_grids();
            }
        });
    }

    /// Lay every grid of the window out again: the Date Scroller was shown or hidden.
    pub fn relayout_grids(&self) {
        let grids: Vec<Grid> = self.imp().grids.borrow().iter().filter(|(page, _)| page.upgrade().is_some()).map(|(_, grid)| grid.clone()).collect();
        for grid in grids {
            grid.relayout();
        }
    }

    pub fn register_grid(&self, page: &adw::NavigationPage, grid: &Grid) {
        let mut grids = self.imp().grids.borrow_mut();
        grids.retain(|(page, _)| page.upgrade().is_some());
        grids.push((page.downgrade(), grid.clone()));
    }

    /// The page shown over the section, the viewer's included.
    pub(crate) fn shown_page(&self) -> Option<adw::NavigationPage> {
        self.imp().content_view.visible_page()
    }

    /// The grid of the page shown, if it has one.
    pub(crate) fn current_grid(&self) -> Option<Grid> {
        let page = self.imp().content_view.visible_page()?;
        self.imp().grids.borrow().iter().find(|(shown, _)| shown.upgrade().as_ref() == Some(&page)).map(|(_, grid)| grid.clone())
    }

    /// The album whose page is shown, for drops.
    fn current_album(&self) -> Option<String> {
        let page = self.imp().content_view.visible_page()?;
        page.tag().and_then(|tag| tag.strip_prefix("album:").map(str::to_owned))
    }

    pub fn refresh(&self) {
        // The page's id is taken out first: showing it again sets it, which a borrow held here would refuse.
        let shown = self.imp().shown.borrow().clone();
        if let Some(grid) = self.current_grid() {
            grid.reload();
        } else if !shown.is_empty() {
            self.show_section(&shown);
        }
        // A page with a header of its own (an album's) reads it again; others have no such action.
        if let Some(page) = self.imp().content_view.visible_page() {
            let _ = page.activate_action("page.reread", None);
        }
        self.refresh_albums();
        self.gather_tag_marks();
    }

    /// Bigger or smaller thumbnails, on every grid, as the Mac gallery's one size; on a page of cards or faces, bigger
    /// or smaller cards (`cards`).
    fn zoom(&self, steps: i32) {
        let on_cards = self.imp().content_view.visible_page().is_some_and(|page| page.has_css_class("verso-card-page"));
        if on_cards {
            crate::cards::zoom(steps);
        } else if crate::grid::zoom(steps) {
            self.relayout_grids();
        }
    }

    // --- Albums ---

    /// Read the albums again: the sidebar's list and the choices for Add to Album.
    pub fn refresh_albums(&self) {
        let Some(session) = self.session() else { return };
        let client = session.connection.client.clone();
        let window = self.clone();
        crate::tasks::run(
            async move {
                // The partners with them: the photo menu offers a partner's photos to the account's albums.
                let partners = client.partners(&immich_api::PartnerDirection::SharedWith).await.unwrap_or_default();
                (client.albums().await.map_err(|error| verso_desktop::errors::said(&error)), partners)
            },
            move |(outcome, partners)| {
                window.imp().partners.replace(partners.into_iter().map(|partner| partner.id).collect());
                if let Ok(mut albums) = outcome {
                    albums.sort_by_key(|album| std::cmp::Reverse(album.updated_at));
                    window.imp().albums.replace(albums);
                    window.fill_sidebar();
                }
            },
        );
    }

    /// Where photos on a page of `kind` are, and who is looking, for what the photo menu offers
    /// (`verso_desktop::photo_menu`): the account's part in an album, its partners, and whether this sign-in may open
    /// the Locked Folder (not an API key).
    pub fn menu_context(&self, kind: &crate::pages::Kind) -> verso_desktop::photo_menu::Context {
        use crate::pages::Kind;
        use verso_desktop::photo_menu::{AlbumRole as Role, Context, Page};
        let session = self.session();
        let user_id = session.as_ref().and_then(|session| session.connection.user_id().map(str::to_owned));
        let page = match kind {
            Kind::Library => Page::Library,
            Kind::Album { .. } => Page::Album,
            Kind::Archive => Page::Archive,
            Kind::Trash => Page::Trash,
            Kind::Locked => Page::Locked,
            Kind::Partner => Page::Partner,
            Kind::Link { .. } => Page::Link,
            Kind::Folder { .. } => Page::Folder,
            Kind::Favorites | Kind::Person { .. } | Kind::Plain => Page::Other,
        };
        let album_role = kind.album_id().and_then(|id| {
            let albums = self.imp().albums.borrow();
            let album = albums.iter().find(|album| album.id == id)?;
            let user = user_id.as_deref()?;
            if album.owner().is_none_or(|owner| owner.id == user) {
                return Some(Role::Owner);
            }
            let member = album.members.iter().find(|member| member.user.id == user)?;
            Some(if member.role == immich_api::AlbumRole::Editor { Role::Editor } else { Role::Viewer })
        });
        Context {
            page,
            album_role,
            user_id,
            partners: self.imp().partners.borrow().clone(),
            locked_folder: session.is_some_and(|session| !session.connection.with_api_key),
        }
    }

    pub fn albums(&self) -> Vec<Album> {
        self.imp().albums.borrow().clone()
    }

    /// The albums photos can be added to: the account's own, and those it may edit.
    pub fn album_choices(&self) -> Vec<(String, String)> {
        let user = self.session().and_then(|session| session.connection.user_id().map(str::to_owned));
        self.imp().albums.borrow().iter().filter(|album| adds_to(album, user.as_deref())).map(|album| (album.id.clone(), album.name.clone())).collect()
    }

    /// Whether the account may add photos to album `id`; one not listed yet is left to the server.
    fn may_add_to(&self, id: &str) -> bool {
        let user = self.session().and_then(|session| session.connection.user_id().map(str::to_owned));
        self.imp().albums.borrow().iter().find(|album| album.id == id).is_none_or(|album| adds_to(album, user.as_deref()))
    }

    fn new_album(&self) {
        let weak = self.downgrade();
        // Translators: The heading of the dialog that asks for a new album's name, and the tooltip of the Albums
        // page's plus button that opens it.
        crate::dialogs::ask_text(self, tr("New Album"), tr("Name"), "", tr("Create"), move |name| {
            let Some(window) = weak.upgrade() else { return };
            let Some(session) = window.session() else { return };
            let client = session.connection.client.clone();
            let shown = window.clone();
            crate::tasks::run(async move { verso_desktop::actions::create_album(&client, name, Vec::new()).await }, move |outcome| match outcome {
                Ok(album) => {
                    shown.refresh_albums();
                    shown.open_album(&album.id, &album.name);
                }
                Err(message) => shown.toast(&message),
            });
        });
    }

    // --- The viewer ---

    /// A photo opens beside the sidebar, as a page over the one it came from: in place, its photo zooming out of its
    /// square while the page it leaves fades (`motion`), as on the Mac. It opens once the frame the click changed (the
    /// photo selected) is drawn: a still of the page taken before its layout came out empty.
    pub fn open_viewer(&self, tiles: Vec<Tile>, index: usize, kind: Kind) {
        let Some(clock) = self.imp().content_view.frame_clock() else { return self.show_viewer(tiles, index, kind) };
        let pending = Rc::new(RefCell::new(Some((tiles, index, kind))));
        let handler: Rc<RefCell<Option<glib::SignalHandlerId>>> = Rc::default();
        let open = {
            let (window, pending, handler, clock) = (self.downgrade(), pending.clone(), handler.clone(), clock.clone());
            move || {
                if let Some(id) = handler.take() {
                    clock.disconnect(id);
                }
                if let (Some(window), Some((tiles, index, kind))) = (window.upgrade(), pending.take()) {
                    window.show_viewer(tiles, index, kind);
                }
            }
        };
        let after_paint = open.clone();
        handler.replace(Some(clock.connect_after_paint(move |_| after_paint())));
        clock.request_phase(gdk::FrameClockPhase::AFTER_PAINT);
        // A window not drawn (minimised) has no next frame: it opens anyway.
        glib::timeout_add_local_once(std::time::Duration::from_millis(150), open);
    }

    fn show_viewer(&self, tiles: Vec<Tile>, index: usize, kind: Kind) {
        let grid = self.current_grid();
        let overlay = self.imp().content_overlay.get();
        let square = grid.as_ref().zip(tiles.get(index)).and_then(|(grid, tile)| grid.tile_picture(&tile.id));
        let opening = square.and_then(|picture| {
            Some(crate::viewer::Opening {
                thumbnail: picture.paintable()?,
                from: picture.compute_bounds(&overlay)?,
                backdrop: self.imp().content_view.visible_page().and_then(|page| crate::motion::still(&page)),
            })
        });
        let page = crate::viewer::viewer_page(self, tiles, index, kind, grid, opening);
        self.imp().content_view.push(&page);
    }

    /// The layer the photo flies on, over the pages, and the overlay its places are measured in.
    pub(crate) fn flight_layer(&self) -> (crate::motion::FlightLayer, gtk::Overlay) {
        let overlay = self.imp().content_overlay.get();
        let layer = self.imp().flight.borrow_mut().get_or_insert_with(|| {
            let layer = crate::motion::FlightLayer::default();
            overlay.add_overlay(&layer);
            layer
        }).clone();
        (layer, overlay)
    }

    /// The viewer, as it starts hiding, lets go of its photo (`viewer::State::leaving`).
    pub(crate) fn viewer_leaving(&self, closing: crate::viewer::Closing) {
        self.imp().closing.replace(Some(closing));
    }

    /// The viewer's photo flies back into its square when the viewer closes onto the grid (pages, the viewer's
    /// included, switch in place). A page pushed over the viewer, or a section chosen, is no closing.
    fn follow_viewer(&self) {
        let content = self.imp().content_view.get();
        let weak = self.downgrade();
        content.connect_popped(move |_, page| {
            let Some(window) = weak.upgrade() else { return };
            let closing = window.imp().closing.take();
            if let Some(closing) = closing.filter(|_| page.tag().is_some_and(|tag| tag == "viewer")) {
                window.fly_back(closing);
            }
        });
        let weak = self.downgrade();
        content.connect_pushed(move |content| {
            if let Some(window) = weak.upgrade() {
                window.page_changed(content);
            }
        });
        let weak = self.downgrade();
        content.connect_replaced(move |content| {
            if let Some(window) = weak.upgrade() {
                window.page_changed(content);
            }
        });
    }

    /// Another page came over the content (the viewer's own included): a zoom flying to the page that was there lands
    /// at once, and a photo the viewer let go of is no closing.
    fn page_changed(&self, content: &adw::NavigationView) {
        self.imp().closing.replace(None);
        let viewer_shown = content.visible_page().and_then(|page| page.tag()).is_some_and(|tag| tag == "viewer");
        if let (Some(layer), false) = (self.imp().flight.borrow().clone(), viewer_shown) {
            layer.land();
        }
    }

    /// The viewer closed onto a page: its photo flies back into its square, brought into view, while the viewer
    /// fades; zoomed in, or a video, the viewer only fades.
    fn fly_back(&self, closing: crate::viewer::Closing) {
        let (layer, overlay) = self.flight_layer();
        let grid = self.current_grid();
        if let Some(grid) = &grid {
            grid.bring_into_view(&closing.id);
        }
        let Some((photo, from)) = closing.lifted else {
            let nowhere = gtk::graphene::Rect::zero();
            layer.fly(crate::motion::Flight { backdrop: closing.backdrop, photo: Box::new(|| None), from: nowhere, to: Box::new(move || Some(nowhere)), done: Box::new(|| {}) });
            return;
        };
        // The square it lands on stays empty until it has.
        let hidden: Rc<RefCell<Option<gtk::Picture>>> = Rc::default();
        let (weak_grid, id, hiding) = (grid.as_ref().map(Grid::downgrade), closing.id.clone(), hidden.clone());
        let to = Box::new(move || {
            let picture = weak_grid.as_ref()?.upgrade()?.tile_picture(&id)?;
            let bounds = picture.compute_bounds(&overlay)?;
            if hiding.borrow().as_ref() != Some(&picture) {
                if let Some(earlier) = hiding.replace(Some(picture.clone())) {
                    earlier.set_opacity(1.0);
                }
                picture.set_opacity(0.0);
            }
            Some(bounds)
        });
        let done = Box::new(move || {
            if let Some(picture) = hidden.take() {
                picture.set_opacity(1.0);
            }
        });
        layer.fly(crate::motion::Flight { backdrop: closing.backdrop, photo: Box::new(move || Some(photo.clone())), from, to, done });
    }

    /// Full Screen and the slideshow show the photo alone: the sidebar folds away while they run.
    pub fn set_presenting(&self, presenting: bool) {
        let split = &self.imp().split_view;
        if presenting {
            if self.imp().folded_before.get().is_none() {
                self.imp().folded_before.set(Some(split.is_collapsed()));
            }
            split.set_collapsed(true);
            split.set_show_content(true);
        } else if let Some(folded) = self.imp().folded_before.take() {
            split.set_collapsed(folded);
        }
    }

    /// A page over the whole window, as the viewer is: a memory's player.
    pub fn present_over(&self, page: &adw::NavigationPage) {
        self.imp().navigation.push(page);
    }

    /// Back from a page over the whole window.
    pub fn close_over(&self) {
        self.imp().navigation.pop();
    }

    pub fn close_viewer(&self) {
        let content = &self.imp().content_view;
        if content.visible_page().and_then(|page| page.tag()).is_some_and(|tag| tag == "viewer") {
            content.pop();
        }
    }

    // --- Files: downloads, Open With, Show in Files ---

    /// Download the originals of `ids`, unchanged, into a folder the user picks.
    pub fn download(&self, ids: Vec<String>) {
        self.download_into_folder(ids, false);
    }

    /// Download as JPEG…: as Download Originals…, with HEIC, HEIF and AVIF photos made JPEG files (`jpeg`).
    pub fn download_as_jpeg(&self, ids: Vec<String>) {
        self.download_into_folder(ids, true);
    }

    fn download_into_folder(&self, ids: Vec<String>, as_jpeg: bool) {
        let Some(session) = self.session() else { return };
        let title = if as_jpeg {
            // Translators: The title of the file chooser that asks which folder to download photos to, after Download
            // as JPEG… (HEIC photos made JPEG files, the rest as their originals).
            tr("Download as JPEG To")
        } else {
            // Translators: The title of the file chooser that asks which folder to download photos' originals to.
            tr("Download Originals To")
        };
        let dialog = gtk::FileDialog::builder().title(title).accept_label(tr("Download")).build();
        let window = self.clone();
        let with_profile = crate::jpeg::keeps_profile();
        dialog.select_folder(Some(self), gio::Cancellable::NONE, move |chosen| {
            let Some(folder) = chosen.ok().and_then(|folder| folder.path()) else { return };
            let client = session.connection.client.clone();
            let count = ids.len();
            // Translators: A toast while photos are downloaded to a folder. {count} is how many.
            window.toast(tr_n("Downloading {count} item…", "Downloading {count} items…", count as u64).replace("{count}", &count.to_string()));
            let shown = window.clone();
            let place = folder.clone();
            crate::tasks::run(
                async move {
                    let mut done = 0;
                    let mut failed = Vec::new();
                    for id in ids {
                        let outcome = async {
                            let details = client.asset_details(&id).await.map_err(|error| verso_desktop::errors::said(&error).to_string())?;
                            // Downloaded beside its place under a name of its own, then given the first free name:
                            // a failed download leaves nothing, and two downloads never write one file.
                            let partial = verso_desktop::images::partial_path(&folder.join(&id));
                            if let Err(error) = client.download_original(&id, &partial).await {
                                let _ = tokio::fs::remove_file(&partial).await;
                                return Err(verso_desktop::errors::said(&error).to_string());
                            }
                            let mut name = details.original_file_name.clone();
                            if as_jpeg && verso_desktop::jpeg::converts(&name) {
                                // The JPEG is made beside the original's download, which then goes.
                                let (original, made) = (partial.clone(), verso_desktop::images::partial_path(&folder.join(format!("{id}.jpg"))));
                                let converted = made.clone();
                                let outcome = tokio::task::spawn_blocking(move || crate::jpeg::convert(&original, &converted, with_profile)).await.map_err(|error| error.to_string()).and_then(|made| made);
                                let _ = tokio::fs::remove_file(&partial).await;
                                if let Err(error) = outcome {
                                    let _ = tokio::fs::remove_file(&made).await;
                                    return Err(error);
                                }
                                let _ = tokio::fs::rename(&made, &partial).await;
                                name = verso_desktop::jpeg::jpeg_name(&name);
                            }
                            for _ in 0..100 {
                                let target = free_name(&folder, &name);
                                match verso_desktop::images::place(&partial, &target) {
                                    Ok(true) => return Ok(()),
                                    Ok(false) => continue,
                                    Err(error) => {
                                        let _ = std::fs::remove_file(&partial);
                                        return Err(error.to_string());
                                    }
                                }
                            }
                            let _ = std::fs::remove_file(&partial);
                            // Translators: Why a photo could not be downloaded, after "{count} failed:" in the toast
                            // after a download: every name tried for its file was taken. Lower case, no full stop.
                            Err(tr("no free name for it in the folder").to_owned())
                        }
                        .await;
                        match outcome {
                            Ok(_) => done += 1,
                            Err(message) => failed.push(message),
                        }
                    }
                    (done, failed)
                },
                move |(done, failed)| {
                    let message = match failed.first() {
                        // Translators: A toast after photos were downloaded. {count} is how many, {folder} the folder
                        // they went to, as "/home/anna/Pictures".
                        None => tr_n("Downloaded {count} item to {folder}", "Downloaded {count} items to {folder}", done),
                        // Translators: A toast after photos were downloaded and some could not be. {count} is how
                        // many were downloaded, {folder} the folder they went to, {failed} how many failed, {error}
                        // why the first failed. Phrase "{failed} failed" so it reads for any number.
                        Some(_) => tr_n(
                            "Downloaded {count} item to {folder}. {failed} failed: {error}",
                            "Downloaded {count} items to {folder}. {failed} failed: {error}",
                            done,
                        ),
                    }
                    .replace("{count}", &done.to_string())
                    .replace("{folder}", &place.display().to_string())
                    .replace("{failed}", &failed.len().to_string())
                    .replace("{error}", failed.first().map_or("", String::as_str));
                    shown.toast(&message);
                },
            );
        });
    }

    /// The item's crosslink, which the drive reads to find its file.
    fn crosslink(&self, id: &str, within: Option<ImmichItem>) -> Option<String> {
        let session = self.session()?;
        Some(links::crosslink(&session.connection.server, session.connection.user_id(), &links::asset(id, within)))
    }

    /// What finding a photo's file takes: the account, and where the photo was seen.
    pub fn resolver(&self, within: Option<ImmichItem>) -> Option<crate::drag::Resolver> {
        let session = self.session()?;
        let connection = &session.connection;
        Some(crate::drag::Resolver {
            client: connection.client.clone(),
            server: connection.server.clone(),
            user_id: connection.user_id().map(str::to_owned),
            cache: connection.cache_directory(),
            within,
        })
    }

    /// Open the original in another program: from the drive when it is mounted (read as the program reads it, with
    /// nothing downloaded first), else downloaded to the cache.
    pub fn open_with(&self, id: &str, within: Option<ImmichItem>) {
        let Some(resolver) = self.resolver(within) else { return };
        let id = id.to_owned();
        let window = self.clone();
        crate::tasks::run(async move { resolver.file(&id).await }, move |outcome| match outcome {
            Ok(path) => {
                let launcher = gtk::FileLauncher::new(Some(&gio::File::for_path(path)));
                launcher.set_always_ask(true);
                let shown = window.clone();
                launcher.launch(Some(&window), gio::Cancellable::NONE, move |outcome| {
                    if let Err(error) = outcome {
                        if !error.matches(gtk::DialogError::Dismissed) && !error.matches(gtk::DialogError::Cancelled) {
                            // Translators: A toast when Open With could not show the list of apps to open a photo
                            // with. {error} is why, as the system says it.
                            shown.toast(tr("No app could be offered to open it: {error}").replace("{error}", error.message()));
                        }
                    }
                });
            }
            Err(message) => window.toast(&message),
        });
    }

    /// Show the photo in another participant of Immich Crosslink, by its desktop entry (`crosslink::send`): Verso
    /// Drive's shows it in Files.
    pub fn show_in(&self, app: &str, id: &str, within: Option<ImmichItem>) {
        if let Some(link) = self.crosslink(id, within) {
            crate::crosslink::send(self, app, &link);
        }
    }

    pub fn open_in_immich(&self, id: &str, within: Option<ImmichItem>) {
        let Some(session) = self.session() else { return };
        let address = links::web_address(&session.connection.server, &links::asset(id, within));
        gtk::UriLauncher::new(&address).launch(Some(self), gio::Cancellable::NONE, |_| {});
    }

    /// Open an album, a person or a place in Immich's web app.
    pub fn open_item_in_immich(&self, item: ImmichItem) {
        let Some(session) = self.session() else { return };
        gtk::UriLauncher::new(&links::web_address(&session.connection.server, &item)).launch(Some(self), gio::Cancellable::NONE, |_| {});
    }

    pub fn copy_item_link(&self, item: ImmichItem) {
        let Some(session) = self.session() else { return };
        self.clipboard().set_text(&links::web_address(&session.connection.server, &item));
        // Translators: A toast after a link (to a photo, an album or a person in Immich, or a public shared link) was
        // copied to the clipboard.
        self.toast(tr("Link copied"));
    }

    pub fn copy_link(&self, id: &str, within: Option<ImmichItem>) {
        let Some(session) = self.session() else { return };
        let address = links::web_address(&session.connection.server, &links::asset(id, within));
        self.clipboard().set_text(&address);
        self.toast(tr("Link copied"));
    }

    // --- Imports ---

    /// Import… and Import Folders…: GTK's file chooser picks files or folders, never both at once. On the page of an
    /// album the account may add to, what is chosen joins the album too, as the chooser's title says.
    fn choose_imports(&self, folders: bool) {
        if self.session().is_none() {
            return;
        }
        let album = self.current_album().filter(|id| self.may_add_to(id));
        let name = album.as_ref().and_then(|id| self.imp().albums.borrow().iter().find(|known| known.id == *id).map(|known| known.name.clone()));
        let title = match name {
            // Translators: The title of the file chooser of Import, on an album's page, whose files go into the album.
            // {album} is the album's name. Keep the quotation marks your language uses.
            Some(name) => tr("Import into “{album}”").replace("{album}", &name),
            // Translators: The title of the file chooser of Import, which uploads files from this computer to Immich.
            None => tr("Import Photos and Videos").to_owned(),
        };
        let dialog = gtk::FileDialog::builder()
            .title(title)
            // Translators: The button of Import's file chooser, which uploads the files chosen to Immich; also the
            // heading of the import's progress at the foot of the window's sidebar. A verb.
            .accept_label(tr("Import"))
            .build();
        let window = self.clone();
        let chosen = move |chosen: Result<gio::ListModel, glib::Error>| {
            let Ok(files) = chosen else { return };
            let paths: Vec<PathBuf> = (0..files.n_items()).filter_map(|index| files.item(index).and_downcast::<gio::File>()).filter_map(|file| file.path()).collect();
            window.import(paths, album.clone());
        };
        if folders {
            dialog.select_multiple_folders(Some(self), gio::Cancellable::NONE, chosen);
        } else {
            dialog.open_multiple(Some(self), gio::Cancellable::NONE, chosen);
        }
    }

    /// Import files and folders, then add them to `album` when one is given: the import panel's queue.
    pub fn import(&self, paths: Vec<PathBuf>, album: Option<String>) {
        let imports = self.imp().imports.borrow().clone();
        if let Some(imports) = imports {
            imports.enqueue(paths, album);
        }
    }

    // --- Links from other apps, and the sign-in redirect ---

    /// An address handed to the app: the browser's sign-in redirect, or a link to show (immich-crosslink, or a
    /// web address on the signed-in server).
    pub fn handle_address(&self, address: &str) {
        if address.starts_with("app.immich:") {
            return self.handle_redirect(address);
        }
        let Some(session) = self.session() else {
            self.imp().pending.borrow_mut().push(address.to_owned());
            return;
        };
        let item = verso_core::links::receive(address, &session.connection.server, session.connection.user_id());
        match item {
            Ok(item) => self.show_item(item),
            Err(refusal) => self.toast(&match refusal {
                verso_core::links::Refusal::OtherServer(host) => {
                    // Translators: A toast when another app (Files, say) asked Verso to show a photo on another
                    // server. {server} is that server's name, as "photos.example.org".
                    tr("A link from another app is for {server}, and Verso is signed in to another server.").replace("{server}", &host)
                }
                // Translators: A toast when another app (Files, say) asked Verso to show a photo of another account.
                verso_core::links::Refusal::OtherUser => tr("A link from another app is for another account on this server.").to_owned(),
                // Translators: A toast when another app (Files, say) asked Verso to show something it has no page for.
                verso_core::links::Refusal::CannotShow => tr("A link from another app names something Verso cannot show.").to_owned(),
                // Translators: A toast when another app asked Verso to show something with a link Verso cannot read.
                verso_core::links::Refusal::Invalid => tr("A link from another app could not be read.").to_owned(),
            }),
        }
    }

    fn show_item(&self, item: ImmichItem) {
        // What a link names shows in front: a photo open in the viewer would hide it.
        self.close_viewer();
        match item {
            ImmichItem::Album(id) => {
                let name = self.imp().albums.borrow().iter().find(|album| album.id == id).map(|album| album.name.clone()).unwrap_or_default();
                self.select_section("albums");
                self.open_album(&id, &name);
            }
            ImmichItem::Person(id) => {
                self.select_section("people");
                self.open_person(&id, "");
            }
            ImmichItem::Country(country) => {
                self.select_section("places");
                self.push_page(&crate::explore::place_page(self, None, Some(country)));
            }
            ImmichItem::City { country, city } => {
                self.select_section("places");
                self.push_page(&crate::explore::place_page(self, Some(city), country));
            }
            ImmichItem::Section(section) => {
                use verso_core::tree::SectionKey;
                let id = match section {
                    SectionKey::Albums => "albums",
                    SectionKey::People => "people",
                    SectionKey::Places => "places",
                    SectionKey::Favorites => "favorites",
                    SectionKey::Archive => "archive",
                    _ => "library",
                };
                self.select_section(id);
            }
            ImmichItem::Asset { within, asset_id } => {
                let within = within.map(|item| *item);
                if let Some(ImmichItem::Album(album)) = &within {
                    let name = self.imp().albums.borrow().iter().find(|candidate| candidate.id == *album).map(|album| album.name.clone()).unwrap_or_default();
                    self.select_section("albums");
                    self.open_album(album, &name);
                }
                let kind = match within {
                    Some(ImmichItem::Album(id)) => Kind::Album { id },
                    Some(ImmichItem::Person(id)) => Kind::Person { id },
                    _ => Kind::Plain,
                };
                let Some(session) = self.session() else { return };
                let client = session.connection.client.clone();
                let window = self.clone();
                crate::tasks::run(async move { client.asset_details(&asset_id).await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| match outcome {
                    Ok(details) => window.open_viewer(vec![Tile::from(&details)], 0, kind),
                    Err(message) => window.toast(&message),
                });
            }
        }
    }

    pub fn show_preferences(&self, page: Option<&str>) {
        crate::preferences::show(self, page);
    }

    pub fn preferences_window(&self) -> Option<adw::Window> {
        self.imp().preferences.upgrade()
    }

    pub fn set_preferences_window(&self, preferences: &adw::Window) {
        self.imp().preferences.set(Some(preferences));
    }
}

/// A sidebar heading, which cannot be selected.
/// An album section's heading, with its menu: how many albums it lists, and in which order.
fn album_heading_row(title: &str, section: albums::Section) -> gtk::ListBoxRow {
    let name = if section == albums::Section::Mine { "my-albums" } else { "shared-albums" };
    let show = gio::Menu::new();
    for limit in albums::SHOW_COUNTS {
        let (label, target) = match limit {
            // Translators: An item under Show in the menu of an album section's heading in the window's sidebar (My
            // Albums, Shared Albums): list every album; and on the Albums page, the choice of every album.
            None => (tr("All Albums").to_owned(), "all".to_owned()),
            // Translators: An item under Show in the menu of an album section's heading in the window's sidebar: list
            // this many albums at most. {count} is the number (5, 10, 20). Title case, as a menu item.
            Some(count) => (tr_n("{count} Album", "{count} Albums", count as u64).replace("{count}", &count.to_string()), count.to_string()),
        };
        show.append(Some(&label), Some(&format!("win.{name}-show::{target}")));
    }
    let sort = gio::Menu::new();
    for (key, label) in sort_labels() {
        sort.append(Some(label), Some(&format!("win.{name}-sort::{}", key.code())));
    }
    let menu = gio::Menu::new();
    menu.append_section(Some(tr("Show")), &show);
    menu.append_section(Some(tr("Sort By")), &sort);
    let button = gtk::MenuButton::builder()
        .icon_name("view-more-horizontal-symbolic")
        .menu_model(&menu)
        .css_classes(["flat", "gallery-sidebar-menu"])
        // Translators: The tooltip of the button beside an album section's heading in the window's sidebar, which
        // opens a menu of how many albums it lists and in which order.
        .tooltip_text(tr("Show and Sort"))
        .valign(gtk::Align::Center)
        .build();
    let label = gtk::Label::builder().label(title).xalign(0.0).hexpand(true).css_classes(["dim-label", "gallery-sidebar-heading"]).build();
    let content = gtk::Box::builder().build();
    content.append(&label);
    content.append(&button);
    gtk::ListBoxRow::builder().child(&content).selectable(false).activatable(false).focusable(false).build()
}

/// The albums' sort keys with their labels, as Immich names them.
pub fn sort_labels() -> [(album_view::SortBy, &'static str); 6] {
    [
        // Translators: An order of albums under Sort By, in the Albums page's View Options and an album section's
        // menu in the sidebar, and a column of the Albums page's list: by the album's name.
        (album_view::SortBy::Title, tr("Title")),
        // Translators: An order of albums under Sort By, in the Albums page's View Options and an album section's
        // menu in the sidebar: by how many photos and videos each holds.
        (album_view::SortBy::ItemCount, tr("Item Count")),
        // Translators: An order of albums under Sort By, in the Albums page's View Options and an album section's
        // menu in the sidebar, and a column of the Albums page's list: by when each was last changed.
        (album_view::SortBy::DateModified, tr("Date Modified")),
        // Translators: An order of albums under Sort By, in the Albums page's View Options and an album section's
        // menu in the sidebar, and a column of the Albums page's list: by when each was made.
        (album_view::SortBy::DateCreated, tr("Date Created")),
        // Translators: An order of albums under Sort By, in the Albums page's View Options and an album section's
        // menu in the sidebar, and a column of the Albums page's list: by when each one's newest photo was taken.
        (album_view::SortBy::MostRecentPhoto, tr("Most Recent Photo")),
        // Translators: An order of albums under Sort By, in the Albums page's View Options and an album section's
        // menu in the sidebar, and a column of the Albums page's list: by when each one's oldest photo was taken.
        (album_view::SortBy::OldestPhoto, tr("Oldest Photo")),
    ]
}

fn heading_row(title: &str) -> gtk::ListBoxRow {
    let label = gtk::Label::builder().label(title).xalign(0.0).css_classes(["dim-label", "gallery-sidebar-heading"]).build();
    gtk::ListBoxRow::builder().child(&label).selectable(false).activatable(false).focusable(false).build()
}

/// A row of Edit Sidebar: a page (with its icon) or a section, a switch that shows or hides it (none for a page that
/// always shows), and its menu of moves.
fn editing_row(id: &str, title: &str, icon: Option<&str>, shown: Option<bool>, menu: Option<&gio::Menu>) -> gtk::ListBoxRow {
    let content = gtk::Box::builder().spacing(12).build();
    if let Some(icon) = icon {
        content.append(&gtk::Image::from_icon_name(icon));
    }
    let label = gtk::Label::builder().label(title).xalign(0.0).hexpand(true).ellipsize(gtk::pango::EllipsizeMode::End).build();
    if icon.is_none() {
        label.add_css_class("heading");
        label.set_margin_top(9);
    }
    content.append(&label);
    if let Some(shown) = shown {
        let switch = gtk::Switch::builder()
            .active(shown)
            .valign(gtk::Align::Center)
            // Translators: The tooltip of the switch on each row while the window's sidebar is edited, which shows
            // or hides that page or section in the sidebar.
            .tooltip_text(tr("Show in Sidebar"))
            .build();
        let id = id.to_owned();
        switch.connect_active_notify(move |switch| {
            let mut layout = sidebar_layout();
            match id.strip_prefix("section:") {
                Some(section) => {
                    layout.set_section_hidden(section, !switch.is_active());
                }
                None => layout.set_hidden(&id, !switch.is_active()),
            }
            verso_desktop::sidebar::save_hidden(verso_desktop::settings::shared(), &layout);
        });
        content.append(&switch);
    }
    if let Some(menu) = menu {
        content.append(&gtk::MenuButton::builder().icon_name("view-more-symbolic").menu_model(menu).css_classes(["flat"]).tooltip_text(tr("Move")).valign(gtk::Align::Center).build());
    }
    let row = gtk::ListBoxRow::builder().child(&content).selectable(false).activatable(false).build();
    row.add_css_class(if icon.is_some() { "verso-sidebar-page" } else { "verso-sidebar-section" });
    row
}

/// What a dragged sidebar page carries: this, then its id.
const SIDEBAR_DRAG: &str = "verso-sidebar-page:";

/// The built-in sections, each with its pages, as they first are, and the albums' two sections (which take no pages).
fn sidebar_defaults() -> Vec<(&'static str, Vec<&'static str>)> {
    let mut defaults: Vec<(&'static str, Vec<&'static str>)> = SIDEBAR.iter().map(|(heading, entries)| (*heading, entries.iter().map(|(id, _, _)| *id).collect())).collect();
    defaults.push(("my-albums", Vec::new()));
    defaults.push(("shared-albums", Vec::new()));
    defaults
}

/// The sidebar as Edit Sidebar left it.
fn sidebar_layout() -> verso_desktop::sidebar::Layout {
    let defaults = sidebar_defaults();
    let defaults: Vec<(&str, &[&str])> = defaults.iter().map(|(section, pages)| (*section, pages.as_slice())).collect();
    verso_desktop::sidebar::load(verso_desktop::settings::shared(), &defaults)
}

/// A page's title and icon, by its id.
fn page_entry(id: &str) -> Option<&'static Entry> {
    SIDEBAR.iter().flat_map(|(_, entries)| entries.iter()).find(|(known, _, _)| *known == id)
}

/// A section's heading: the user's own name, or the built-in one's, in the user's language.
fn section_title(section: &verso_desktop::sidebar::Section) -> String {
    match (section.name.as_deref(), section.id.as_str()) {
        (Some(name), _) => name.to_owned(),
        // Translators: A heading in the window's sidebar, over the albums the account owns; also a choice on the
        // Albums page of which albums it shows, and the heading over them there.
        (None, "my-albums") => tr("My Albums").to_owned(),
        // Translators: A heading in the window's sidebar, over the albums others share with the account; also a
        // choice on the Albums page of which albums it shows, and the heading over them there.
        (None, "shared-albums") => tr("Shared Albums").to_owned(),
        // Translators: A heading in the window's sidebar, over the Library, Favorites and Videos pages: the library's
        // photos.
        (None, "Photos") => tr_in("sidebar", "Photos").to_owned(),
        (None, id) => tr(id).to_owned(),
    }
}

/// The albums' sections: which albums each lists.
fn album_section_of(id: &str) -> Option<(albums::Section, album_view::Filter)> {
    match id {
        "my-albums" => Some((albums::Section::Mine, album_view::Filter::Owned)),
        "shared-albums" => Some((albums::Section::Shared, album_view::Filter::Shared)),
        _ => None,
    }
}

/// A sidebar page: its icon and title, its id as the row's name.
fn entry_row(id: &str, title: &str, icon: &str) -> gtk::ListBoxRow {
    let content = gtk::Box::builder().spacing(12).build();
    content.append(&gtk::Image::from_icon_name(icon));
    content.append(&gtk::Label::builder().label(title).xalign(0.0).ellipsize(gtk::pango::EllipsizeMode::End).build());
    gtk::ListBoxRow::builder().child(&content).name(id).build()
}

/// Whether `user` may add photos to `album`: its owner (or an album whose owner was not listed), or an editor.
fn adds_to(album: &Album, user: Option<&str>) -> bool {
    album.owner().is_none_or(|owner| Some(owner.id.as_str()) == user) || album.members.iter().any(|member| Some(member.user.id.as_str()) == user && member.role == immich_api::AlbumRole::Editor)
}

/// Takes files dropped from other apps (Files, the desktop): `take` gets the target and their paths, and says whether
/// it took them. A drag that starts in the gallery (photos dragged out) is never an import when let go over it again.
fn import_drop_target(take: impl Fn(&gtk::DropTarget, Vec<PathBuf>) -> bool + 'static) -> gtk::DropTarget {
    let target = gtk::DropTarget::new(gdk::FileList::static_type(), gdk::DragAction::COPY);
    target.connect_accept(|target, drop| drop.drag().is_none() && target.formats().is_some_and(|formats| formats.match_(&drop.formats())));
    target.connect_drop(move |target, value, _, _| {
        let Ok(files) = value.get::<gdk::FileList>() else { return false };
        let paths: Vec<PathBuf> = files.files().iter().filter_map(|file| file.path()).collect();
        !paths.is_empty() && take(target, paths)
    });
    target
}

/// Takes photos dragged from Verso's own grid or viewer (`drag::dragged_photos`): `take` gets the target and their
/// IDs, and says whether it took them. Their files are never asked for, so nothing is downloaded; files from other
/// apps go to `import_drop_target`.
fn photos_drop_target(take: impl Fn(&gtk::DropTargetAsync, Vec<String>) -> bool + 'static) -> gtk::DropTargetAsync {
    let target = gtk::DropTargetAsync::new(None, gdk::DragAction::COPY);
    target.connect_accept(|_, drop| crate::drag::dragged_photos(drop).is_some());
    target.connect_drag_enter(|_, _, _, _| gdk::DragAction::COPY);
    target.connect_drag_motion(|_, _, _, _| gdk::DragAction::COPY);
    target.connect_drop(move |target, drop, _, _| {
        let took = crate::drag::dragged_photos(drop).is_some_and(|ids| take(target, ids));
        if took {
            drop.finish(gdk::DragAction::COPY);
        }
        took
    });
    target
}

/// The album a list's cell shows, by the name it was given as it was bound.
fn named_album(target: &impl IsA<gtk::EventController>) -> Option<String> {
    target.widget().map(|widget| widget.widget_name().to_string()).filter(|id| !id.is_empty())
}

/// What Paste takes from the clipboard.
#[derive(Clone, Copy)]
enum Pasted {
    Files,
    Picture,
}

/// The pictures Paste takes as they came, by their type, with the extension each is saved under.
const PASTED_PICTURES: [(&str, &str); 6] = [("image/png", "png"), ("image/jpeg", "jpg"), ("image/gif", "gif"), ("image/webp", "webp"), ("image/heic", "heic"), ("image/avif", "avif")];

/// What the clipboard's `formats` hold that Paste imports: files, else a picture; nothing else.
fn pasted_kind(formats: &gdk::ContentFormats) -> Option<Pasted> {
    let types = formats.clone().union_deserialize_types();
    if types.contains_type(gdk::FileList::static_type()) {
        Some(Pasted::Files)
    } else if PASTED_PICTURES.iter().any(|(mime_type, _)| formats.contain_mime_type(mime_type)) || types.contains_type(gdk::Texture::static_type()) {
        Some(Pasted::Picture)
    } else {
        None
    }
}

/// The picture on the clipboard, saved in the cache's `pasted` folder for the import: as it came where its type is one
/// Immich takes (PNG, JPEG, GIF, WebP, HEIC, AVIF), else as PNG. Pasted pictures a day old go as the next is saved.
async fn pasted_picture(clipboard: &gdk::Clipboard, window: &Window) -> Result<PathBuf, String> {
    let session = window.session().ok_or_else(String::new)?;
    let folder = session.connection.cache_directory().join("pasted");
    if let Ok(entries) = std::fs::read_dir(&folder) {
        for entry in entries.flatten() {
            let old = entry.metadata().and_then(|metadata| metadata.modified()).ok().and_then(|modified| modified.elapsed().ok()).is_some_and(|age| age.as_secs() > 86_400);
            if old {
                let _ = std::fs::remove_file(entry.path());
            }
        }
    }
    std::fs::create_dir_all(&folder).map_err(|error| error.to_string())?;
    let offered: Vec<&str> = PASTED_PICTURES.iter().map(|(mime_type, _)| *mime_type).filter(|mime_type| clipboard.formats().contain_mime_type(mime_type)).collect();
    let (bytes, extension) = if offered.is_empty() {
        let texture = clipboard.read_texture_future().await.map_err(|error| error.to_string())?.ok_or_else(String::new)?;
        (texture.save_to_png_bytes().to_vec(), "png")
    } else {
        let (stream, mime_type) = clipboard.read_future(&offered, glib::Priority::DEFAULT).await.map_err(|error| error.to_string())?;
        let mut bytes = Vec::new();
        loop {
            let part = stream.read_bytes_future(1 << 16, glib::Priority::DEFAULT).await.map_err(|error| error.to_string())?;
            if part.is_empty() {
                break;
            }
            bytes.extend_from_slice(&part);
        }
        let extension = PASTED_PICTURES.iter().find(|(offered, _)| *offered == mime_type.as_str()).map_or("png", |(_, extension)| *extension);
        (bytes, extension)
    };
    let now = chrono::Local::now();
    // Translators: The name of the file made of a picture pasted into Verso (Ctrl+V) to import it, before its
    // extension: {date} is the day as 2026-12-13, {time} the time as 15-04-22. A file name: no / or : in it.
    let name = tr("Pasted Image {date} {time}").replace("{date}", &now.format("%Y-%m-%d").to_string()).replace("{time}", &now.format("%H-%M-%S").to_string());
    let path = free_name(&folder, &format!("{}.{extension}", name.replace(['/', ':'], "-")));
    std::fs::write(&path, bytes).map_err(|error| error.to_string())?;
    Ok(path)
}

/// A name for a downloaded file that takes nothing already in the folder: "IMG_1.jpg", then "IMG_1 (2).jpg".
fn free_name(folder: &std::path::Path, name: &str) -> PathBuf {
    let name = std::path::Path::new(name).file_name().map(|name| name.to_string_lossy().into_owned()).filter(|name| !name.is_empty()).unwrap_or_else(|| "photo".to_owned());
    let first = folder.join(&name);
    if !first.exists() {
        return first;
    }
    let (stem, extension) = match name.rsplit_once('.') {
        Some((stem, extension)) if !stem.is_empty() => (stem.to_owned(), format!(".{extension}")),
        _ => (name.clone(), String::new()),
    };
    (2..).map(|number| folder.join(format!("{stem} ({number}){extension}"))).find(|path| !path.exists()).unwrap_or(first)
}

/// A server address's host, with its port: `photos.example.org` for `https://photos.example.org/`.
fn host_of(server: &str) -> String {
    server.trim_start_matches("https://").trim_start_matches("http://").split('/').next().unwrap_or_default().to_owned()
}

/// Make the gallery the handler of `app.immich`, so the browser's redirect comes back to it.
fn claim_redirect() {
    // A Flatpak's exported entry carries the scheme; its sandbox cannot choose the host's default.
    if verso_core::product::current().sandboxed {
        return;
    }
    let desktop_id = format!("{}.desktop", crate::APP_ID);
    if let Some(info) = gio::AppInfo::all().into_iter().find(|info| info.id().as_deref() == Some(desktop_id.as_str())) {
        if let Err(error) = info.set_as_default_for_type("x-scheme-handler/app.immich") {
            eprintln!("could not make {desktop_id} the app.immich handler: {error}");
        }
    }
}

#[cfg(test)]
mod tests {
    use super::free_name;

    #[test]
    fn downloads_never_overwrite() {
        let folder = std::env::temp_dir().join(format!("verso-free-name-{}", std::process::id()));
        std::fs::create_dir_all(&folder).unwrap();
        assert_eq!(free_name(&folder, "IMG_1.jpg"), folder.join("IMG_1.jpg"));
        std::fs::write(folder.join("IMG_1.jpg"), b"x").unwrap();
        assert_eq!(free_name(&folder, "IMG_1.jpg"), folder.join("IMG_1 (2).jpg"));
        assert_eq!(free_name(&folder, "../../escape.jpg"), folder.join("escape.jpg"), "a name never leaves the folder");
        std::fs::remove_dir_all(&folder).unwrap();
    }
}
