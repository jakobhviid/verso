//! The settings pages every desktop app shows (ARCHITECTURE.md, "One layout for every settings window"): designed here,
//! once, over the core's settings table, the same one behind `verso-service configure`. Each setting's pane comes from
//! the core (`settings::PANES`); this says how each page reads. The apps differ only in their widgets.

use verso_core::settings::{self, Pane, Setting, SETTINGS};
use verso_linux::i18n::tr;
use verso_linux::paths::Paths;

/// One row of a settings page: a setting, its title and the line under it, in English (`tr` translates them), and,
/// for a section, the setting shown with it (its date folders, or what Upload does with folders).
pub struct Row {
    pub key: &'static str,
    pub title: &'static str,
    pub subtitle: Option<&'static str>,
    pub inner: Option<(&'static str, &'static str)>,
}

/// A group of rows under a title. `apps`: the apps that take part in Immich Crosslink follow this group.
pub struct Group {
    pub title: Option<&'static str>,
    pub description: Option<&'static str>,
    pub rows: &'static [Row],
    pub apps: bool,
}

/// A page of settings, by the pane it shows, its title, its icon and its groups.
pub struct Page {
    pub pane: Pane,
    pub id: &'static str,
    pub title: &'static str,
    pub icon: &'static str,
    pub groups: &'static [Group],
}

const fn row(key: &'static str, title: &'static str, subtitle: Option<&'static str>) -> Row {
    Row { key, title, subtitle, inner: None }
}

const fn section(key: &'static str, title: &'static str, subtitle: Option<&'static str>, inner: (&'static str, &'static str)) -> Row {
    Row { key, title, subtitle, inner: Some(inner) }
}

/// The app icon on Verso's General page: its look in the desktop's light style and in its dark style (`app.icon`,
/// `app.icon_dark`), each a picture, a paper and a lens. GNOME keeps the icons it has drawn, so its app grid shows
/// another from the next login (ARCHITECTURE.md, "The app icon's designs on Linux"). Not in a Flatpak, which hides both
/// settings: its launcher is the Flatpak's to export.
pub const APP_ICON_GROUP: Group = Group {
    // Translators: The heading of a group on the Appearance page of Preferences, where the app's icon is chosen.
    title: Some("App Icon"),
    // Translators: The line under the App Icon heading in Preferences. "The dash" is GNOME's row of favourite apps.
    description: Some("Verso's icon in the app grid, the dash and its windows, one for the desktop's light style and one for its dark style. The app grid shows a new one from the next login."),
    rows: &[
        // Translators: A row under App Icon in Preferences: the icon used while the desktop is in its light style.
        row("app.icon", "Light Style", None),
        // Translators: A row under App Icon in Preferences: the icon used while the desktop is in its dark style.
        row("app.icon_dark", "Dark Style", None),
    ],
    apps: false,
};

/// The drive's General page's groups, each on its own, so Verso's window can place them: the drive's own two on the
/// drive's page, and Updates, which is all of Verso's, on Verso's General page.
pub const DRIVE_GROUP: Group = Group {
    // Translators: Drive: Verso Drive, the photo library as a drive in Files. The heading of the drive's settings in
    // Preferences, the sidebar entry of its settings page, and the row on its Status page that says whether it is
    // mounted.
    title: Some("Drive"),
    description: None,
    rows: &[
        // Translators: A switch in Preferences, under Drive: mount the drive each time the user logs in.
        row("mount.at_login", "Mount at Login", None),
        // Translators: Location: a row in Preferences, under Drive, showing the folder where the drive appears; also
        // the title of a photo's place (where it was taken) in its details, in search and in a menu's section. If your
        // language has no one word for both, prefer the word for a place.
        row("mount.path", "Location", None),
        // Translators: A row in Preferences, under Drive: the name the drive has in the sidebar of Files.
        row("mount.name", "Name in the Sidebar", None),
        // Translators: A switch in Preferences, under Drive: list the drive in the sidebar of Files as a bookmark
        // rather than as a drive.
        row("mount.unmount_button", "Bookmark Instead of Drive",
            // Translators: The line under the switch Bookmark Instead of Drive in Preferences. GVfs is the GNOME part
            // that lists drives in the sidebar of Files: keep the name.
            Some("GVfs leaves the drive out of Files' sidebar, and a bookmark takes its place: no unmount button, but a plain folder icon.")),
    ],
    apps: false,
};
pub const STORAGE_GROUP: Group = Group {
    // Translators: Storage: the heading of the drive's cache and thumbnails in Preferences, and the title of a row
    // giving how much space the account's photos take on the server (the account's profile and the server's
    // Administration page).
    title: Some("Storage"),
    description: None,
    rows: &[
        // Translators: A row in Preferences, under Storage: how much space the drive's cache may take on this computer.
        row("cache.limit", "Cache Size",
            // Translators: The line under Cache Size in Preferences. Originals are the photos' full files.
            Some("Opened originals are kept on this computer up to this size.")),
        // Translators: A switch in Preferences, under Storage: sharper thumbnails of the drive's photos in Files.
        row("thumbnails.sharp", "Sharp Thumbnails",
            // Translators: The line under Sharp Thumbnails in Preferences.
            Some("Also download larger previews, for big icon sizes. Uses more data.")),
    ],
    apps: false,
};
pub const UPDATES_GROUP: Group = Group {
    // Translators: The heading of the update check's switch on Verso's General page in Preferences.
    title: Some("Updates"),
    description: None,
    rows: &[
        // Translators: Check for Updates: a switch in Preferences, under Updates, that has the app tell when a new
        // version is out; also the item of Verso's top bar menu that looks for one now.
        row("updates.check", "Check for Updates",
            // Translators: The line under the switch Check for Updates in Preferences.
            Some("Tell me when a new version is out.")),
        // Translators: Get Beta Versions: a switch in Preferences, under Updates, that has the app also tell of beta
        // versions, the test versions that come before each release.
        row("updates.beta", "Get Beta Versions",
            // Translators: The line under the switch Get Beta Versions in Preferences.
            Some("Also tell me of the betas, which come before each release to be tried out.")),
    ],
    apps: false,
};
/// The Immich web app's links, on Verso's Other Apps page.
pub const WEB_APP_GROUP: Group = Group {
    // Translators: The heading of a group on the Other Apps page of Preferences, about Immich's own app in the web
    // browser.
    title: Some("Immich Web App"),
    description: None,
    rows: &[
        // Translators: A switch in Preferences, under Immich Web App, and a setting's description: whether the menus
        // offer Open in Immich (opens an item in Immich's web app) and Copy Immich Link (copies its address).
        row("web.links", "Open in Immich and Copy Immich Link", None),
    ],
    apps: false,
};

/// The settings, by the panes they are kept under (`settings::pane`), each setting once: the source of every row's
/// title, subtitle and choices. Verso's window draws its pages from these groups, placed as its sidebar has them
/// (`linux/verso/src/preferences.rs`).
pub const PAGES: &[Page] = &[
    Page {
        pane: Pane::General,
        id: "general",
        // Translators: General: the title of a page of Preferences with the general settings, its entry in the
        // window's sidebar, and the heading of the general keyboard shortcuts.
        title: "General",
        icon: "preferences-system-symbolic",
        groups: &[DRIVE_GROUP, STORAGE_GROUP, UPDATES_GROUP],
    },
    Page {
        pane: Pane::Folders,
        id: "folders",
        // Translators: Folders: the page of Preferences with the drive's folders (its entry in the sidebar), and the
        // gallery's page of the folders the server keeps photos in (its sidebar entry and heading).
        title: "Folders",
        icon: "folder-symbolic",
        groups: &[
            Group {
                // Translators: The heading of the drive's top folders (Photos, Albums, People...) on the Folders page
                // of Preferences, each with a switch.
                title: Some("Sections"),
                // Translators: The line under the heading Sections on the Folders page of Preferences.
                description: Some("The folders the drive shows, and how each splits its photos by date."),
                rows: &[
                    section("sections.photos", "Photos",
                        // Translators: The line under the drive's Photos folder (its name stays in English) on the
                        // Folders page of Preferences: it holds the timeline, in a folder for each year and month.
                        Some("The timeline, by year and month"),
                        // Translators: A row inside the drive's Photos folder in Preferences: whether the month folders
                        // hold a folder for each day, with a choice of Never, From 500 Items or Always.
                        ("grouping.photos", "Day Folders")),
                    // Translators: A row inside each of the drive's folders (Albums, People, Places...) in Preferences:
                    // whether each album's, person's or place's folder splits its photos into year and month folders,
                    // with a choice of Never, From 500 Items or Always.
                    section("sections.albums", "Albums", None, ("grouping.albums", "Year and Month Folders")),
                    section("sections.people", "People", None, ("grouping.people", "Year and Month Folders")),
                    section("sections.places", "Places", None, ("grouping.places", "Year and Month Folders")),
                    section("sections.favorites", "Favorites", None, ("grouping.favorites", "Year and Month Folders")),
                    section("sections.archive", "Archive", None, ("grouping.archive", "Year and Month Folders")),
                    section("uploads.enabled", "Upload",
                        // Translators: The line under the drive's Upload folder (its name stays in English) on the
                        // Folders page of Preferences: what is copied into the folder is uploaded to Immich.
                        Some("What is copied into it is uploaded"),
                        // Translators: A row inside the drive's Upload folder in Preferences (keep Upload in English):
                        // what to do with folders copied into it, with a choice of Ask Each Time, Timeline Only or Make
                        // Albums.
                        ("uploads.folders", "Folders Copied Into Upload")),
                ],
                apps: false,
            },
            Group {
                // Translators: The heading of the settings for how the drive names its folders and files, on the
                // Folders page of Preferences.
                title: Some("Names"),
                description: None,
                rows: &[
                    // Translators: A row under Names in Preferences: how the drive names its album folders.
                    row("albums.layout", "Album Folders", None),
                    // Translators: A row under Names in Preferences: how the drive names its photo files.
                    row("files.naming", "File Names", None),
                ],
                apps: false,
            },
        ],
    },
    Page {
        pane: Pane::OtherApps,
        id: "other-apps",
        // Translators: Other Apps: the page of Preferences about other apps (other apps that show the library's photos,
        // and Immich's web app), its entry in the sidebar.
        title: "Other Apps",
        icon: "send-to-symbolic",
        groups: &[
            Group { title: None, description: None, rows: &[row("crosslink.enabled", "Immich Crosslink", None)], apps: true },
            WEB_APP_GROUP,
        ],
    },
];

/// A folder as the location setting is written: `~/…` under home, which may be reached through a symlink (Fedora's
/// atomic desktops, Bazzite: a folder chooser may give the resolved path), else the path as it is.
pub fn home_relative(path: &std::path::Path) -> String {
    let home = std::env::var_os("HOME").map(std::path::PathBuf::from).unwrap_or_default();
    let homes = [home.clone(), home.canonicalize().unwrap_or(home)];
    for home in homes.iter().filter(|home| !home.as_os_str().is_empty()) {
        if let Ok(rest) = path.strip_prefix(home) {
            return if rest.as_os_str().is_empty() { "~".to_owned() } else { format!("~/{}", rest.display()) };
        }
    }
    path.display().to_string()
}

/// A setting of the table, by key.
pub fn setting(key: &str) -> &'static Setting {
    SETTINGS.iter().find(|setting| setting.key == key).expect("every row names a setting of the table")
}

/// The cache size a row shows: one of the sizes offered, or, set by hand to another, itself.
pub fn cache_sizes() -> Vec<String> {
    let current = current_value(setting("cache.limit"));
    let mut sizes: Vec<String> = settings::CACHE_SIZES.iter().map(|size| (*size).to_owned()).collect();
    if !settings::CACHE_SIZES.contains(&current.as_str()) {
        sizes.push(current);
    }
    sizes
}

/// A size in decimal units, as Files and Dolphin count, the same in both apps: whole where it is ("10 GB"), else to a
/// tenth ("1.4 GB").
pub fn format_size(bytes: u64) -> String {
    let (value, unit) = match bytes {
        1_000_000_000_000.. => (bytes as f64 / 1e12, "TB"),
        1_000_000_000.. => (bytes as f64 / 1e9, "GB"),
        _ => (bytes as f64 / 1e6, "MB"),
    };
    if (value - value.round()).abs() < 0.05 { format!("{value:.0} {unit}") } else { format!("{value:.1} {unit}") }
}

/// How a cache size reads, marked when it was set by hand to one the apps do not offer.
pub fn cache_size_label(size: &str) -> String {
    let bytes = format_size(settings::parse_size(size).unwrap_or_default());
    if settings::CACHE_SIZES.contains(&size) {
        bytes
    } else {
        // Translators: A cache size set by hand in the settings file to one that Preferences does not offer, as the
        // Cache Size row shows it. {size} is the size, as "12 GB".
        tr("Custom ({size})").replace("{size}", &bytes)
    }
}

/// The protocol behind `crosslink.enabled`, linked beside its switch so it is clear what it is (immich-crosslink,
/// "Settings": the same label and link in every app that takes part).
pub const CROSSLINK_PAGE: &str = "https://jakob.hviid.phd/immich-crosslink/";

/// The protocol's list of the apps that take part, linked when none is found.
pub const PARTICIPANTS_PAGE: &str = "https://jakob.hviid.phd/immich-crosslink/participants.html";

/// What the switches and Forget of the apps that take part do, under their list.
pub fn apps_description() -> &'static str {
    // Translators: The line under the list of other apps in Preferences, Other Apps. Show in is the name of a menu
    // (Show in…) that offers these apps; Forget is a button beside an app not found.
    tr("Apps that take part are found by themselves. Turn one off to leave it out of Show in. One not found stays listed for 30 days, so it stays off if it comes back; Forget removes it now.")
}

/// The title of the list of apps under Immich Crosslink's switch, in the user's language.
pub fn apps_heading() -> &'static str {
    // Translators: The heading of the list of other installed apps that show photos from the same Immich library (they
    // take part in Immich Crosslink), on the Other Apps page of Preferences.
    tr("Apps That Take Part")
}

/// A line under a setting's title, in the user's language, where one says more than the title: the row's own, or
/// one of these.
pub fn caption(setting: &Setting) -> Option<&'static str> {
    if let Some(subtitle) = PAGES.iter().flat_map(|page| page.groups).flat_map(|group| group.rows).find(|row| row.key == setting.key).and_then(|row| row.subtitle) {
        return Some(tr(subtitle));
    }
    match setting.key {
        // Translators: The line under the switch Open in Immich and Copy Immich Link, on the Other Apps page of
        // Preferences.
        "web.links" => Some(tr("Open photos, albums, people and places in Immich's web app in your browser, or copy their address.")),
        // Translators: The line under the switch Smart Albums on Verso's General page of Preferences.
        "smart_albums.enabled" => Some(tr("Searches saved under a name, shown among the albums and filled again each time one opens. They are kept on this computer, not on your Immich server, so Immich's own apps don't show them.")),
        // Translators: The line under the switch Immich Crosslink (a name, kept in English) on the Other Apps page of
        // Preferences: other apps that take part show items from Verso, and Verso shows what they send.
        "crosslink.enabled" => Some(tr("Show photos, albums, people and places in other apps that take part, and show what they send in Verso.")),
        // Verso's own participants (`participants`), on its Other Apps page.
        // Translators: The line under the switch Verso Gallery (Verso's name among the other apps) on the Other Apps
        // page of Preferences.
        "crosslink.gallery" => Some(tr("Other apps can show photos, albums, people and places in the gallery.")),
        // Translators: The line under the switch Verso Drive on the Other Apps page of Preferences: other apps can show
        // photos, albums, people and places in Files (GNOME's file manager).
        "crosslink.drive" => Some(tr("Other apps can show them in Files, while the drive is on.")),
        _ => None,
    }
}

/// Whether a setting's switch reads the other way round from the value kept: the drive's entry in Files is kept as
/// whether it has an unmount button (`mount.unmount_button`, as the command line and the daemon know it), and asked as
/// whether a bookmark takes the drive's place.
pub fn reversed(key: &str) -> bool {
    key == "mount.unmount_button"
}

/// Whether a switch is on for a setting's kept value.
pub fn switch_on(key: &str, value: &str) -> bool {
    (value == "true") != reversed(key)
}

/// The value kept for a switch's position.
pub fn switch_value(key: &str, on: bool) -> &'static str {
    if on != reversed(key) { "true" } else { "false" }
}

/// The page a setting's row links to, if any.
pub fn link(setting: &Setting) -> Option<&'static str> {
    (setting.key == "crosslink.enabled").then_some(CROSSLINK_PAGE)
}

/// A setting's title in the user's language: its row's title, or, for one shown inside a section, the title given
/// there, translated. Immich Crosslink's switch carries the protocol's name, in English in every language.
pub fn title(setting: &Setting) -> &'static str {
    // The protocol's name, and Verso's participants by theirs, as other apps list them.
    match setting.key {
        "crosslink.enabled" => return "Immich Crosslink",
        "crosslink.gallery" => return verso_linux::participants::GALLERY.name,
        "crosslink.drive" => return verso_linux::participants::DRIVE.name,
        // Verso's General, under Photo Grid.
        // Translators: A switch on Verso's General page of Preferences, under Photos: a small mark on each photo in the
        // grids that has tags.
        "grid.tags" => return tr("Show Tags on Photos"),
        // Verso's General, under Top Bar Icon.
        // Translators: A switch on the Appearance page of Preferences, under Top Bar Icon: whether Verso's icon shows in
        // the desktop's top bar.
        "tray.show" => return tr("Show in Top Bar"),
        // Translators: A row on the Appearance page of Preferences, under Top Bar Icon (Verso's icon in the desktop's
        // top bar), choosing what a double click on the icon opens.
        "tray.double_click" => return tr("Double-Click Opens"),
        // Translators: Colour: a switch on the Appearance page of Preferences that draws Verso's top bar icon in
        // colour; one of two toggles for the lens drawn on the app icon, Colour or Graphite; and the title of a tag's
        // colour where a tag is edited.
        "tray.colour" => return tr("Colour"),
        // Verso's General, under App Icon (`APP_ICON_GROUP`).
        "app.icon" => return tr("Light Style"),
        "app.icon_dark" => return tr("Dark Style"),
        // Verso's General, under Albums.
        // Translators: Smart Albums: searches saved under a name that show among the albums. A switch on Verso's
        // General page of Preferences, a switch on the welcome pages, and the heading of their row on the Albums page.
        "smart_albums.enabled" => return tr("Smart Albums"),
        // Verso's General, under Photos.
        // Translators: A switch on Verso's General page of Preferences, under Photos: whether photos dragged out of
        // Verso with the Shift key held go as JPEG files (HEIC, HEIF and AVIF photos made JPEG). JPEG is a name.
        "drag.shift_jpeg" => return tr("Shift-Drag as JPEG"),
        _ => {}
    }
    let rows = || PAGES.iter().flat_map(|page| page.groups).flat_map(|group| group.rows);
    if let Some(row) = rows().find(|row| row.key == setting.key) {
        return tr(row.title);
    }
    if let Some((_, title)) = rows().filter_map(|row| row.inner).find(|(key, _)| *key == setting.key) {
        return tr(title);
    }
    tr(setting.description)
}

/// How a choice reads in a dialog, in the user's language. The names the drive may have stay as they are.
pub fn choice_label(word: &str) -> &str {
    tr(settings::choice_label(word))
}

/// The other apps that take crosslinks, installed now or seen in the last 30 days, each with whether Show in offers
/// it (Immich Crosslink, "Settings"). Apps forgotten now lose their switch too.
pub fn crosslink_apps() -> Vec<(verso_linux::crosslink_apps::ListedApp, bool)> {
    use verso_linux::crosslink_apps;
    let (listed, forgotten) = crosslink_apps::listed(&seen_file(), crosslink_apps::installed(), chrono::Utc::now());
    for id in &forgotten {
        let _ = show_app(id, true);
    }
    let hidden = stored("crosslink.hidden");
    listed
        .into_iter()
        .map(|listed| {
            let shown = !crosslink_apps::is_hidden(&hidden, &listed.app.id);
            (listed, shown)
        })
        .collect()
}

/// Forget an app not found, and its switch: should it come back, it is new, and on.
pub fn forget_app(id: &str) -> Result<bool, String> {
    verso_linux::crosslink_apps::forget(&seen_file(), id);
    show_app(id, true)
}

/// Where the apps seen are remembered: the app's state, not a setting.
fn seen_file() -> std::path::PathBuf {
    Paths::from_environment().state_directory.join("crosslink-seen.json")
}

/// Offer an app in Show in, or leave it out. `Ok(true)`: the daemon restarts to see it, as for any setting.
pub fn show_app(id: &str, shown: bool) -> Result<bool, String> {
    let hidden = verso_linux::crosslink_apps::set_hidden(&stored("crosslink.hidden"), id, !shown);
    if hidden.is_empty() {
        // No app left out: the key goes, since a text setting takes no empty value.
        unset("crosslink.hidden")?;
        return Ok(true);
    }
    change("crosslink.hidden", &hidden)
}

/// One setting's stored value, or empty.
fn stored(key: &str) -> String {
    settings::stored_values(&config_text(&Paths::from_environment())).unwrap_or_default().get(key).cloned().unwrap_or_default()
}

fn config_text(paths: &Paths) -> String {
    std::fs::read_to_string(paths.config_file()).unwrap_or_default()
}

/// Every setting's current value as stored, or Verso's default (its drive at `~/Verso`).
pub fn current_value(setting: &Setting) -> String {
    let stored = settings::stored_values(&config_text(&Paths::from_environment())).unwrap_or_default();
    stored.get(setting.key).cloned().unwrap_or_else(|| settings::default_value(setting).to_owned())
}

/// The drive's name in the sidebar (`mount.name`), for the entry the setup adds.
pub fn drive_name() -> &'static str {
    SETTINGS.iter().find(|setting| setting.key == "mount.name").map_or(settings::DEFAULT_MOUNT_NAME, |setting| {
        settings::mount_name(&current_value(setting))
    })
}

/// Whether the window shows smart albums (`smart_albums.enabled`), read from `config.toml` as it is now.
pub fn smart_albums_on() -> bool {
    current_value(setting("smart_albums.enabled")) == "true"
}

/// Store one value, comments in `config.toml` kept. The message says why when it is refused.
pub fn store(key: &str, value: &str) -> Result<(), String> {
    let paths = Paths::from_environment();
    let updated = settings::set_value(&config_text(&paths), key, value).map_err(|error| crate::errors::setting(&error))?;
    write_config(&paths, updated)
}

/// Remove one value, so its default applies again.
fn unset(key: &str) -> Result<(), String> {
    let paths = Paths::from_environment();
    let updated = settings::unset_value(&config_text(&paths), key).map_err(|error| crate::errors::setting(&error))?;
    write_config(&paths, updated)
}

fn write_config(paths: &Paths, updated: String) -> Result<(), String> {
    std::fs::create_dir_all(&paths.config_directory).map_err(|error| crate::errors::settings_not_saved(&error))?;
    let temporary = paths.config_file().with_extension("toml.tmp");
    std::fs::write(&temporary, updated).map_err(|error| crate::errors::settings_not_saved(&error))?;
    std::fs::rename(&temporary, paths.config_file()).map_err(|error| crate::errors::settings_not_saved(&error))
}

/// Store one value, and act on the one that is not read from the file: mounting at login is the user service being
/// enabled. `Ok(true)` when the daemon must restart to see the change (`restart_daemon`, once the page closes).
pub fn change(key: &str, value: &str) -> Result<bool, String> {
    store(key, value)?;
    if key == "mount.at_login" {
        // With the drive off the service stays off, and switching the drive on enables it as this says.
        let verb = if value == "true" && crate::session::drive_enabled() { "enable" } else { "disable" };
        std::thread::spawn(move || {
            let _ = std::process::Command::new("systemctl").args(["--user", verb, &verso_linux::service::user_service()]).status();
        });
        return Ok(false);
    }
    // The window's own, read as its grids are drawn: the service needs nothing.
    if key == "grid.tags" {
        return Ok(false);
    }
    // The top bar icon's settings are read as they are needed, without a restart; its colour is drawn again at once.
    // Smart albums are the window's alone: it shows them or not as its albums page next shows.
    if key == "smart_albums.enabled" {
        return Ok(false);
    }
    // Read by the window as a drag starts.
    if key == "drag.shift_jpeg" {
        return Ok(false);
    }
    // The language takes a start of the window and the service, which the Language row asks for itself.
    if key == "app.language" {
        return Ok(false);
    }
    if key.starts_with("tray.") {
        if key == "tray.colour" || key == "tray.show" {
            refresh_tray_icon();
        }
        return Ok(false);
    }
    // The launcher's entry names the look chosen for the style the window last had, at once; the service needs nothing.
    if key == "app.icon" || key == "app.icon_dark" {
        apply_app_icon(verso_linux::app_icon::dark_style());
        return Ok(false);
    }
    Ok(true)
}

/// The app icon's looks, the light style's and the dark style's (`app.icon`, `app.icon_dark`), as this build reads them:
/// Mist and Mist Night in a Flatpak, which offers no choice.
pub fn app_icons() -> (&'static str, &'static str) {
    settings::Config::from_toml(&config_text(&Paths::from_environment()))
        .map_or((settings::DEFAULT_APP_ICON, settings::DEFAULT_APP_ICON_DARK), |config| (config.app_icon, config.app_icon_dark))
}

/// The icon the window, About and the sign-in page show in the window's style (`dark`): the look chosen for it
/// (`dev.hviid.Verso-sand`, `dev.hviid.Verso-mist-night`), among the app's own icons.
pub fn app_icon_name(dark: bool) -> String {
    let (light, dark_look) = app_icons();
    verso_core::product::current().app_icon(if dark { dark_look } else { light })
}

/// Have Verso's launcher entry name the look chosen for the style (`verso_linux::app_icon`).
pub fn apply_app_icon(dark: bool) {
    verso_linux::app_icon::apply(&Paths::from_environment(), dark);
}

/// Have the service draw its top bar icon again (`RefreshIcon`), off the caller's thread.
fn refresh_tray_icon() {
    std::thread::spawn(|| {
        crate::instance::run(async {
            let Ok(connection) = zbus::Connection::session().await else { return };
            let name = verso_linux::dbus::bus_name();
            let path = verso_linux::dbus::OBJECT_PATH;
            let _ = connection.call_method(Some(name.as_str()), path, Some(verso_linux::dbus::INTERFACE), "RefreshIcon", &()).await;
        });
    });
}

/// The daemon reads its settings at start: restart it, if it is running, off the caller's thread. Verso's participants
/// in Immich Crosslink follow the settings here too, as the daemon is not running while Verso Drive is off.
pub fn restart_daemon() {
    std::thread::spawn(|| {
        let paths = Paths::from_environment();
        if let Some(config) = std::fs::read_to_string(paths.config_file()).ok().and_then(|text| verso_core::settings::Config::from_toml(&text).ok()) {
            verso_linux::participants::sync(&paths, &config);
        }
        if verso_core::product::current().installed() {
            let _ = std::process::Command::new("systemctl").args(["--user", "try-restart", &verso_linux::service::user_service()]).status();
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;
    use verso_core::settings::Kind;

    #[test]
    fn the_bookmark_switch_reads_the_unmount_button_the_other_way_round() {
        assert!(!switch_on("mount.unmount_button", "true"));
        assert_eq!(switch_value("mount.unmount_button", true), "false");
        assert!(switch_on("mount.at_login", "true"));
        assert_eq!(switch_value("mount.at_login", true), "true");
    }

    #[test]
    fn every_setting_a_window_shows_is_on_its_pane_page_once() {
        let mut shown: Vec<&str> = Vec::new();
        for page in PAGES {
            for row in page.groups.iter().flat_map(|group| group.rows) {
                for key in std::iter::once(row.key).chain(row.inner.map(|(key, _)| key)) {
                    assert_eq!(settings::pane(key), Some(page.pane), "{key} is on the {} page, its pane says otherwise", page.id);
                    assert!(!shown.contains(&key), "{key} is shown twice");
                    shown.push(key);
                }
            }
        }
        for setting in SETTINGS {
            let placed = settings::pane(setting.key) != Some(Pane::CommandLine);
            assert_eq!(placed, shown.contains(&setting.key), "{}: placed on a pane, it must be shown; on the command line only, never", setting.key);
        }
    }

    #[test]
    fn sizes_read_as_the_file_managers_count() {
        assert_eq!(format_size(10_000_000_000), "10 GB");
        assert_eq!(format_size(1_400_000_000), "1.4 GB");
        assert_eq!(format_size(0), "0 MB");
        assert_eq!(cache_size_label("25GB"), "25 GB");
    }

    #[test]
    fn every_choice_shown_has_a_label() {
        for row in PAGES.iter().flat_map(|page| page.groups).flat_map(|group| group.rows) {
            for key in std::iter::once(row.key).chain(row.inner.map(|(key, _)| key)) {
                if let Kind::Choice(words) = setting(key).kind {
                    for word in words {
                        assert_ne!(choice_label(word), *word, "{key} has no label for {word}");
                    }
                }
            }
        }
    }
}
