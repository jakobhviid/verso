//! Verso's window for GNOME: an Immich library to browse, search and organise, in GTK 4 and libadwaita, with its
//! preferences, the drive's among them (ARCHITECTURE.md, "Verso's window"). The tray and the drive are `verso-service`'s.
//!
//! One instance per session (`dev.hviid.Verso`), so the browser's sign-in redirect and immich-crosslink links reach
//! the window already open.

mod account_settings;
mod activity;
mod admin;
mod album_page;
mod albums_page;
mod avatars;
mod cards;
mod collections;
mod connectivity;
mod crosslink;
mod crop;
mod dialogs;
mod drag;
mod drive_preferences;
mod edit;
mod explore;
mod faces;
mod folders_page;
mod grid;
mod hdr;
mod imports;
mod info;
mod jpeg;
mod links_page;
mod map;
mod map_style;
mod memories;
mod language;
mod mcp;
mod menu_actions;
mod motion;
mod notifications;
mod overview;
mod pages;
mod people_page;
mod photo_picker;
mod search_page;
mod preferences;
mod scrubber;
mod sharing;
mod similar;
mod slideshow;
mod stacks;
mod tag_marks;
mod tasks;
mod upgrade;
mod video_server;
mod video_stream;
mod textures;
mod utility_pages;
mod viewer;
mod welcome;
mod window;

use adw::prelude::*;
use gtk::{gdk, gio, glib};
use verso_linux::i18n::{to_translate, tr, tr_in};

pub const APP_ID: &str = "dev.hviid.Verso";

/// Whether Verso Drive is on, so the menus offer Show in Files (`mount.enabled`).
pub fn drive_on() -> bool {
    verso_desktop::session::drive_enabled()
}

/// The non-affiliation notice (SPEC.md).
// Translators: The notice that Verso is not part of the Immich project, in the About window under the app's one-line
// description. "Immich" and "FUTO" are names and stay as they are.
pub const NOTICE: &str = to_translate("Verso is an independent, unofficial project. It is not affiliated with, endorsed by, or \
                          sponsored by the Immich project or FUTO. “Immich” is used only to describe the server this \
                          software works with, and remains the mark of its owner.");

fn main() -> glib::ExitCode {
    if std::env::args().nth(1).as_deref() == Some("--probe") {
        return glib::ExitCode::SUCCESS;
    }
    // Before GTK starts, so it needs no display: the version and the build number, as `verso-service --version` prints
    // them.
    if std::env::args().nth(1).as_deref() == Some("--version") {
        println!("{} {}", verso_core::product::WINDOW, verso_core::product::version_line());
        return glib::ExitCode::SUCCESS;
    }
    // Verso's folders, keyring items and service, apart from Immich Mount's (`verso_core::product`), as it was
    // installed: a Flatpak, without what its sandbox cannot reach; an AppImage; the rpm or the deb, with the look for a
    // newer release in Preferences; or the tarball (verso_linux::installed).
    verso_core::product::set(verso_linux::installed::product());
    // The language chosen in Preferences, and the catalogs' place for GTK, before GTK starts and a text is looked up.
    language::prepare();
    // The stdio server an AI agent starts, between it and the window's MCP socket (`mcp`); no window of its own.
    if std::env::args().nth(1).as_deref() == Some("--mcp") {
        return mcp::pump();
    }
    // GTK's colour management, for HDR photos, when a monitor is in HDR (`hdr`).
    hdr::prepare();
    let application = adw::Application::builder().application_id(APP_ID).flags(gio::ApplicationFlags::HANDLES_OPEN).build();
    application.connect_startup(|application| {
        hdr::started();
        load_style();
        // Verso's MCP server, while Preferences, AI, has it on (`ai.mcp`).
        mcp::follow(application);
        // What the service would keep up with, while Verso Drive is off and it is not running.
        tasks::runtime().spawn(verso_desktop::session::follow_without_drive());
    });
    application.connect_shutdown(|_| mcp::shut_down());
    application.connect_activate(|application| window_of(application).present());
    application.connect_open(|application, files, _hint| {
        let window = window_of(application);
        window.present();
        for file in files {
            let address = file.uri();
            // From the tray: Preferences, or the question to sign out.
            match tray_request(&address).map(str::to_owned) {
                Some(request) => window.when_ready(move |window| match request.as_str() {
                    request if Some(request) == tray_request(verso_linux::tray::OPEN_SETTINGS) => window.show_preferences(None),
                    request if Some(request) == tray_request(verso_linux::tray::OPEN_SIGN_OUT) => {
                        window.show_preferences(Some("account"));
                        window.confirm_sign_out();
                    }
                    // Opened again after an upgrade (`upgrade`), on the page it showed.
                    request if request.starts_with(upgrade::SHOW) => window.select_section(&request[upgrade::SHOW.len()..]),
                    request => eprintln!("the tray asked for something this app does not know: {request}"),
                }),
                None => window.handle_address(&address),
            }
        }
    });
    let about = gio::ActionEntry::builder("about").activate(|application: &adw::Application, _, _| show_about(application)).build();
    let quit = gio::ActionEntry::builder("quit").activate(|application: &adw::Application, _, _| application.quit()).build();
    let preferences = gio::ActionEntry::builder("preferences")
        .activate(|application: &adw::Application, _, _| window_of(application).show_preferences(None))
        .build();
    let shortcuts = gio::ActionEntry::builder("shortcuts").activate(|application: &adw::Application, _, _| show_shortcuts(application)).build();
    // Another window on the same account, as Files opens one: each with its own pages and viewer.
    let new_window = gio::ActionEntry::builder("new-window").activate(|application: &adw::Application, _, _| window::Window::new(application).present()).build();
    application.add_action_entries([about, quit, preferences, shortcuts, new_window]);
    upgrade::follow(&application);
    for (action, _, keys) in SHORTCUTS {
        application.set_accels_for_action(action, keys);
    }
    application.run()
}

/// What the tray asked for, from the address GIO makes of `verso:settings` (it may add slashes). A tray or window from
/// before Verso's names took Immich Mount's place says `immich-mount:`, until the upgrade restarts it.
fn tray_request(address: &str) -> Option<&str> {
    let rest = address.strip_prefix("verso:").or_else(|| address.strip_prefix("immich-mount:"))?;
    Some(rest.trim_start_matches('/').trim_end_matches('/'))
}

fn load_style() {
    let provider = gtk::CssProvider::new();
    provider.load_from_string(include_str!("style.css"));
    if let Some(display) = gdk::Display::default() {
        gtk::style_context_add_provider_for_display(&display, &provider, gtk::STYLE_PROVIDER_PRIORITY_APPLICATION);
        // Its own icons (the Date Scroller's, the app icon's designs): in `icons` in the install's folder, as the
        // tarball has them, or, run from a checkout, beside the sources. The app's icon is installed in the icon theme.
        for icons in verso_linux::app_icon::icon_folders() {
            gtk::IconTheme::for_display(&display).add_search_path(icons);
        }
    }
    // The app icon chosen for the style (`app.icon`, `app.icon_dark`): its windows', and the launcher's entry, which an
    // upgrade may have replaced; again whenever libadwaita's style turns light or dark.
    let style = adw::StyleManager::default();
    show_app_icon(style.is_dark());
    style.connect_dark_notify(|style| show_app_icon(style.is_dark()));
}

/// The icon the windows, About and the sign-in page show, the look chosen for the window's style now.
pub fn app_icon_name() -> String {
    verso_desktop::preferences::app_icon_name(adw::StyleManager::default().is_dark())
}

/// The look chosen for the style (`dark`) as the windows' icon, and in the launcher's entry, off the main thread.
fn show_app_icon(dark: bool) {
    verso_linux::app_icon::set_dark_style(dark);
    gtk::Window::set_default_icon_name(&verso_desktop::preferences::app_icon_name(dark));
    std::thread::spawn(move || verso_desktop::preferences::apply_app_icon(dark));
}

/// The app's keyboard shortcuts: its action, what it does, and its keys. The dialog lists exactly these.
pub const SHORTCUTS: &[(&str, &str, &[&str])] = &[
    // Translators: An action in the Keyboard Shortcuts dialog, beside its keys: opens another window.
    ("app.new-window", to_translate("New Window"), &["<Control>n"]),
    // Translators: Search: an action in the Keyboard Shortcuts dialog, the search page's title, and the placeholder
    // and tooltip of the search fields and buttons. Title case, short.
    ("win.search", to_translate("Search"), &["<Control>f"]),
    ("win.refresh", to_translate("Refresh"), &["<Control>r", "F5"]),
    // Translators: Import: an action in the Keyboard Shortcuts dialog that imports files from this computer into
    // Immich, and the heading of the import panel. Title case, short.
    ("win.import", to_translate("Import"), &["<Control><Shift>i"]),
    // Translators: An action in the Keyboard Shortcuts dialog, beside its keys: shows or hides the side panel with a photo's details.
    ("win.toggle-info", to_translate("Show or Hide Info"), &["<Control>i"]),
    ("win.zoom-in", to_translate("Bigger Thumbnails"), &["<Control>plus", "<Control>equal", "<Control>KP_Add"]),
    ("win.zoom-out", to_translate("Smaller Thumbnails"), &["<Control>minus", "<Control>KP_Subtract"]),
    // Translators: New Album: an action in the Keyboard Shortcuts dialog, a tooltip on the Albums page's add button,
    // and the heading of the dialog that names a new album. Title case.
    ("win.new-album", to_translate("New Album"), &["<Control><Alt>n"]),
    ("app.preferences", to_translate("Preferences"), &["<Control>comma"]),
    // Translators: An action in the Keyboard Shortcuts dialog, beside its keys: opens this dialog, which has the same title.
    ("app.shortcuts", to_translate("Keyboard Shortcuts"), &["<Control>question"]),
    // Translators: An action in the Keyboard Shortcuts dialog, beside its keys: quits the app. Title case, short.
    ("app.quit", to_translate("Quit"), &["<Control>q"]),
];

/// Keys that work in the grid and the viewer, listed in the dialog beside the app's own.
const VIEW_KEYS: &[(&str, &str)] = &[
    (to_translate("Select All"), "<Control>a"),
    // Translators: An action in the Keyboard Shortcuts dialog, beside its keys: the arrow keys move between photos in the grid.
    (to_translate("Move Between Photos"), "Left Right Up Down"),
    // Translators: An action in the Keyboard Shortcuts dialog, beside its keys: Shift with an arrow key selects more photos.
    (to_translate("Extend the Selection"), "<Shift>Left <Shift>Right"),
    // Translators: An action in the Keyboard Shortcuts dialog, beside its keys: opens the photo in the grid that has the keyboard's ring around it.
    (to_translate("Open the Photo"), "Return"),
    // Translators: An action in the Keyboard Shortcuts dialog, beside its keys: the Delete key moves photos to the trash; on the Recently
    // Deleted page it deletes them for good, after asking. "Recently Deleted" and "Delete Forever" name a page and a
    // button.
    (to_translate("Move to Trash (in Recently Deleted's grid: Delete Forever, after asking)"), "Delete"),
    // Translators: An action in the Keyboard Shortcuts dialog, beside its keys: the space bar opens the photo with the keyboard's ring
    // around it, or, while photos are being selected, selects it too.
    (to_translate("Open the Ringed Photo, or Add It to the Selection While Selecting"), "space"),
    (to_translate("Favorite"), "period"),
    // Translators: An action in the Keyboard Shortcuts dialog, beside its keys: Ctrl+L moves the photos to the
    // Archive, or out of it when every one of them is archived already.
    (to_translate("Archive or Unarchive"), "<Control>l"),
    (to_translate("Info"), "<Control>i"),
    // Translators: An action in the Keyboard Shortcuts dialog, beside its keys: Ctrl+V imports what the clipboard holds
    // (files copied in Files, or a picture), as the main menu's Paste does.
    (to_translate("Paste Into Immich"), "<Control>v"),
    // Translators: An action in the Keyboard Shortcuts dialog, beside its keys: the left and right arrows go to the photo before or after
    // while one photo fills the window.
    (to_translate("Previous or Next Photo in the Viewer"), "Left Right"),
    // Translators: An action in the Keyboard Shortcuts dialog, beside its keys: the down arrow shows the photo's details under it, and the
    // up arrow goes back to the photo, while one photo fills the window.
    (to_translate("The Photo's Details, or Back to the Photo, in the Viewer"), "Down Up"),
    // Translators: An action in the Keyboard Shortcuts dialog, beside its keys: plus, minus and 0 zoom the photo in, out and back.
    (to_translate("Zoom the Photo"), "plus minus 0"),
    // Translators: An action in the Keyboard Shortcuts dialog, beside its keys: Escape goes back to the page before. Title case, short.
    (to_translate("Back"), "Escape"),
    // Translators: An action in the Keyboard Shortcuts dialog, beside its keys: the space bar goes back from a photo to the grid, or plays
    // and pauses a video, while one fills the window.
    (to_translate("Back From a Photo, or Play and Pause a Video, in the Viewer"), "space"),
];

fn show_shortcuts(application: &adw::Application) {
    let general = adw::ShortcutsSection::new(Some(tr("General")));
    for (_, title, keys) in SHORTCUTS {
        general.add(adw::ShortcutsItem::new(tr(title), keys[0]));
    }
    // Translators: A heading in the Keyboard Shortcuts window, over the shortcuts for photos (zoom, select, open).
    let photos = adw::ShortcutsSection::new(Some(tr_in("noun", "Photos")));
    for (title, keys) in VIEW_KEYS {
        photos.add(adw::ShortcutsItem::new(tr(title), keys));
    }
    let dialog = adw::ShortcutsDialog::new();
    dialog.add(general);
    dialog.add(photos);
    dialog.present(application.active_window().as_ref());
}

fn window_of(application: &adw::Application) -> window::Window {
    application.active_window().and_downcast::<window::Window>().unwrap_or_else(|| window::Window::new(application))
}

fn show_about(application: &adw::Application) {
    let about = adw::AboutDialog::builder()
        .application_name("Verso")
        .application_icon(app_icon_name())
        .developer_name("Jakob Hviid")
        .version(verso_linux::updates::version_shown())
        .comments(format!(
            "{}\n\n{}",
            // Translators: The app's one-line description in its About window, under its name.
            tr("Your Immich photos and videos, on your desktop."),
            tr(NOTICE)
        ))
        .license_type(gtk::License::MitX11)
        .build();
    about.add_credit_section(
        // Translators: The heading of a credits section in the About window, over the people who made Immich Gallery,
        // the Mac app Verso on the Mac starts from. "Immich Gallery" is a name and stays as it is.
        Some(tr("Immich Gallery for the Mac")),
        &["Alessandro Craciun https://github.com/IGOLz/ImmichGallery", "Jakob Hviid https://github.com/jakobhviid"],
    );
    // Translators: The heading of a credits section in the About window, over the app Verso Drive comes from.
    about.add_credit_section(Some(tr("The Drive")), &["Immich Mount https://jakob.hviid.phd/immich-mount/"]);
    // Translators: The heading of a credits section in the About window, over the project Verso's code that talks to
    // the Immich server comes from.
    about.add_credit_section(Some(tr("The Immich API Layer")), &["immich-rs https://github.com/boul2gom/immich-rs"]);
    // Translators: The heading of a credits section in the About window, over the method that draws the blurred
    // pictures shown while photos load.
    about.add_credit_section(Some(tr("Placeholders")), &["ThumbHash by Evan Wallace https://evanw.github.io/thumbhash/"]);
    about.add_legal_section(
        // Translators: The heading of a section of the About window's Legal page that says how AI was used to make
        // the app.
        tr("AI Disclosure"),
        None,
        gtk::License::Custom,
        // Translators: The text of the About window's AI Disclosure section.
        Some(tr("Parts of this project were written with the assistance of AI coding agents. All changes are reviewed by the maintainer.")),
    );
    // Its icon follows the style while it is open.
    let style = adw::StyleManager::default();
    let shown = about.downgrade();
    let following = std::cell::Cell::new(Some(style.connect_dark_notify(move |_| {
        if let Some(about) = shown.upgrade() {
            about.set_application_icon(&app_icon_name());
        }
    })));
    about.connect_closed(move |_| {
        if let Some(handler) = following.take() {
            style.disconnect(handler);
        }
    });
    about.present(application.active_window().as_ref());
}

#[cfg(test)]
mod tests {
    #[test]
    fn the_trays_requests_read_as_gio_spells_them() {
        assert_eq!(super::tray_request(verso_linux::tray::OPEN_SETTINGS), Some("settings"));
        assert_eq!(super::tray_request(verso_linux::tray::OPEN_SIGN_OUT), Some("sign-out"));
        assert_eq!(super::tray_request("verso:///sign-out/"), Some("sign-out"));
        assert_eq!(super::tray_request("immich-mount:settings"), Some("settings"), "from a tray started before the upgrade");
        assert_eq!(super::tray_request("app.immich:///oauth-callback?code=1"), None);
    }
}
