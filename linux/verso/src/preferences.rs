//! Preferences: a sidebar of pages beside them, as the Mac's Settings, the iPhone's and the iPad's have them: the
//! account first (its profile, password, keys, and the devices signed in, on a level of their own), Verso's General
//! and Appearance, the account's Immich features, Other Apps, then the drive (its status, then its settings pages,
//! `drive_preferences`, drawn from the groups every edition shares), and the server's administration for its admins.
//! The service reads its settings as it starts, so a change restarts it when its page is left or the window closes.

use std::cell::Cell;
use std::rc::Rc;

use adw::prelude::*;
use gtk::{gio, glib};
use verso_desktop::session;
use verso_linux::i18n::{to_translate, tr, tr_n};
use verso_linux::to_translate_in;

use verso_core::settings::Pane;
use verso_desktop::preferences::{Group, Page, Row};

use crate::window::Window;

/// A page of the Preferences window: its id, title and icon, and the heading it starts, if any.
struct Entry {
    id: &'static str,
    title: &'static str,
    icon: &'static str,
    heading: Option<&'static str>,
}

/// Verso's own pages, for all of it, Verso Gallery and Verso Drive alike, built as the drive's pages are, from the
/// settings they show. General: the photos (the grid's tag mark), the albums (smart albums) and updates.
const GENERAL: Page = Page {
    pane: Pane::OtherApps,
    id: "verso-general",
    title: to_translate("General"),
    icon: "preferences-system-symbolic",
    groups: &[
        // The language of Verso's texts, first, where it is looked for (`language`): shown when it offers a choice.
        Group {
            title: None,
            description: None,
            rows: &[Row { key: "app.language", title: "Language", subtitle: None, inner: None }],
            apps: false,
        },
        Group {
            // Translators: A heading on the General page of Preferences, over the settings for how photos show.
            title: Some(to_translate_in!("settings", "Photos")),
            description: None,
            rows: &[
                // Translators: The line under Show Tags on Photos on Verso's General page of Preferences: a small tag
                // mark on each photo in the grids that has tags.
                Row { key: "grid.tags", title: "Show Tags on Photos", subtitle: Some(to_translate("A tag on each photo that has one or more tags.")), inner: None },
                // Translators: The line under Shift-Drag as JPEG on Verso's General page of Preferences: photos dragged
                // out of Verso (into Files, a message) with the Shift key held from the start go as JPEG files.
                Row { key: "drag.shift_jpeg", title: "Shift-Drag as JPEG", subtitle: Some(to_translate("Hold Shift, then drag photos out: HEIC and AVIF photos go as JPEG files, the rest as they are.")), inner: None },
            ],
            apps: false,
        },
        // Off by default; on, the albums page shows them and Search saves them.
        Group {
            // Translators: A heading on the General page of Preferences, over the settings for albums.
            title: Some(to_translate_in!("settings", "Albums")),
            description: None,
            rows: &[Row { key: "smart_albums.enabled", title: "Smart Albums", subtitle: None, inner: None }],
            apps: false,
        },
        // Verso's update check, which the packages that update themselves (Homebrew's, the Flatpak) leave out.
        verso_desktop::preferences::UPDATES_GROUP,
    ],
};

/// Appearance: the app icon by day and by night (not in a Flatpak, which hides both settings) and the top bar icon.
const APPEARANCE: Page = Page {
    pane: Pane::OtherApps,
    id: "appearance",
    // Translators: The page of Preferences about how Verso looks (its app icon and its top bar icon), its entry in the
    // sidebar.
    title: to_translate("Appearance"),
    icon: "preferences-desktop-appearance-symbolic",
    groups: &[
        verso_desktop::preferences::APP_ICON_GROUP,
        Group {
            // Translators: The heading of the settings of Verso's icon in the desktop's top bar, on the Appearance page
            // of Preferences.
            title: Some(to_translate("Top Bar Icon")),
            // Translators: The line under the heading Top Bar Icon in Preferences: a click on the icon shows its menu.
            description: Some(to_translate("A click shows its menu.")),
            rows: &[
                // Translators: The line under Show in Top Bar on the Appearance page of Preferences: what stays
                // where with Verso's top bar icon hidden.
                Row { key: "tray.show", title: "Show in Top Bar", subtitle: Some(to_translate("While Verso Drive is on. Hidden, the drive keeps working; its status and switch are in Preferences.")), inner: None },
                Row { key: "tray.double_click", title: "Double-Click Opens", subtitle: None, inner: None },
                // Translators: The line under Colour, Verso's top bar icon in colour, on the Appearance page of
                // Preferences.
                Row { key: "tray.colour", title: "Colour", subtitle: Some(to_translate("The lens in its five colours, grey while the server cannot be reached.")), inner: None },
            ],
            apps: false,
        },
    ],
};

/// Other Apps: Immich Crosslink, with the two participants Verso announces and the other apps found, and the links to
/// Immich's web app. Its id is `crosslink`, which the links that open Preferences on it name.
const CROSSLINK: Page = Page {
    pane: Pane::OtherApps,
    id: "crosslink",
    title: to_translate("Other Apps"),
    icon: "verso-crosslink-symbolic",
    groups: &[
        Group { title: None, description: None, rows: &[Row { key: "crosslink.enabled", title: "Immich Crosslink", subtitle: None, inner: None }], apps: false },
        Group {
            // Translators: A heading on the Other Apps page of Preferences, over two switches named Verso Gallery and
            // Verso Drive: the names Verso is announced under to other apps.
            title: Some(to_translate("Verso Takes Part As")),
            // Translators: The line under the heading Verso Takes Part As in Preferences, Other Apps.
            description: Some(to_translate("Each is announced to other apps while its switch is on, so they offer to show what you choose in it.")),
            rows: &[
                Row { key: "crosslink.gallery", title: "Verso Gallery", subtitle: None, inner: None },
                Row { key: "crosslink.drive", title: "Verso Drive", subtitle: None, inner: None },
            ],
            apps: true,
        },
        verso_desktop::preferences::WEB_APP_GROUP,
    ],
};

/// Other Apps in Verso's Flatpak: the switch, and what a sandbox offers. It announces Verso Gallery with the entry it
/// exports, and cannot list the other apps.
const CROSSLINK_SANDBOXED: Page = Page {
    pane: Pane::OtherApps,
    id: "crosslink",
    title: to_translate("Other Apps"),
    icon: "verso-crosslink-symbolic",
    groups: &[
        Group {
            title: None,
            // Translators: Above the switch Immich Crosslink in Preferences, Other Apps, in Verso's Flatpak. Verso
            // Gallery is Verso's name among the other apps (keep it in English); Show in is a menu, and Show in
            // Another App… an item of it.
            description: Some(to_translate("Verso takes part as Verso Gallery. Show in offers Show in Another App…, where you choose the app, as this version of Verso cannot list the apps that take part.")),
            rows: &[Row { key: "crosslink.enabled", title: "Immich Crosslink", subtitle: None, inner: None }],
            apps: false,
        },
        verso_desktop::preferences::WEB_APP_GROUP,
    ],
};

/// Other Apps in Verso's AppImage: the switch, and the other apps that take part. Verso takes no part itself: an entry
/// announcing it would name a program in a mount that goes.
const CROSSLINK_APPIMAGE: Page = Page {
    pane: Pane::OtherApps,
    id: "crosslink",
    title: to_translate("Other Apps"),
    icon: "verso-crosslink-symbolic",
    groups: &[
        Group {
            title: None,
            // Translators: Above the switch Immich Crosslink in Preferences, Other Apps, in Verso's AppImage (a single
            // file that runs as an app). Show in is a menu that offers the other apps.
            description: Some(to_translate("Show in offers the apps that take part. This version of Verso takes no part itself: it runs from a file that may move, so it cannot announce itself to them.")),
            rows: &[Row { key: "crosslink.enabled", title: "Immich Crosslink", subtitle: None, inner: None }],
            apps: true,
        },
        verso_desktop::preferences::WEB_APP_GROUP,
    ],
};

/// Other Apps' page, as this build of Verso has it.
fn crosslink_page() -> &'static Page {
    let product = verso_core::product::current();
    if product.sandboxed {
        &CROSSLINK_SANDBOXED
    } else if product.appimage {
        &CROSSLINK_APPIMAGE
    } else {
        &CROSSLINK
    }
}

/// The drive's own General page, Drive here, beside Verso's General: the drive and its storage. Updates is Verso's, on
/// Verso's General page.
const DRIVE_GENERAL: Page = Page {
    pane: Pane::General,
    id: "general",
    title: "General",
    icon: "preferences-system-symbolic",
    groups: &[verso_desktop::preferences::DRIVE_GROUP, verso_desktop::preferences::STORAGE_GROUP],
};

/// The drive's own pages, under Verso Drive: its General (Drive) and Folders. Its Other Apps is Verso's, above.
fn drive_pages() -> impl Iterator<Item = &'static Page> {
    std::iter::once(&DRIVE_GENERAL).chain(verso_desktop::preferences::PAGES.iter().filter(|page| page.id == "folders"))
}

/// Verso Drive's own page (its switch, whether it is mounted, Mount, Unmount and Open) shows the drive as Files and the
/// top bar do, by Verso's mark; the drive's settings (where it mounts, its name, its cache) have the disk.
const DRIVE_MARK: &str = "dev.hviid.Verso-symbolic";

/// The window's pages, in its sidebar's order: the account and what is Verso's as a whole first, then the drive, then
/// the server for its admins.
fn entries(admin: bool) -> Vec<Entry> {
    let mut entries = vec![
        // Translators: Account: the page of Preferences about the account signed in (its entry in the sidebar, and its
        // first heading), and the tooltip of the account's button at the foot of the window's sidebar.
        Entry { id: "account", title: tr("Account"), icon: "avatar-default-symbolic", heading: None },
        Entry { id: GENERAL.id, title: tr(GENERAL.title), icon: GENERAL.icon, heading: None },
        Entry { id: APPEARANCE.id, title: tr(APPEARANCE.title), icon: APPEARANCE.icon, heading: None },
        // Translators: The page of Preferences with the account's settings in Immich (memories, ratings, folders, tags,
        // people and more), its entry in the sidebar and its title.
        Entry { id: "features", title: tr("Immich Features"), icon: "application-x-addon-symbolic", heading: None },
        Entry { id: CROSSLINK.id, title: tr(CROSSLINK.title), icon: CROSSLINK.icon, heading: None },
        // Translators: The page of Preferences about letting AI agents use Verso, its entry in the sidebar: AI as in
        // artificial intelligence.
        Entry { id: "ai", title: tr("AI"), icon: AI_ICON, heading: None },
        // Without a drive, one page saying it is not there, under its own name.
        if !verso_core::product::current().drive {
            Entry { id: "drive", title: tr("Verso Drive"), icon: DRIVE_MARK, heading: None }
        } else {
            Entry {
                id: "drive",
                // Translators: Status: the entry in Preferences' sidebar, under the heading Verso Drive, of the drive's
                // page (its switch, whether it is mounted, Mount and Unmount), and the heading of that page's rows.
                title: tr("Status"),
                icon: DRIVE_MARK,
                heading: Some(tr("Verso Drive")),
            }
        },
    ];
    entries.extend(drive_pages().map(|page| Entry {
        id: page.id,
        title: if page.id == "general" { tr("Drive") } else { tr(page.title) },
        icon: if page.id == "general" { "drive-harddisk-symbolic" } else { page.icon },
        heading: None,
    }));
    if admin {
        entries.push(Entry {
            id: "admin",
            // Translators: The page of Preferences for the server's administrators (its users, storage and background
            // jobs), its entry in the sidebar under the heading Server.
            title: tr("Administration"),
            icon: "verso-server-symbolic",
            // Translators: Server: the Immich server. A heading in Preferences' sidebar (over Administration), the
            // title of the row with the server's address on the Account page, and the heading of the server's facts on
            // the Administration page.
            heading: Some(tr("Server")),
        });
    }
    entries
}

/// Preferences: pages in a sidebar beside them. One window per
/// gallery window, shown again when asked again; `page` opens one of its pages. The daemon reads its settings as it
/// starts, so a change of the drive's restarts it when its page is left or the window closes.
pub fn show(window: &Window, page: Option<&str>) {
    if let Some(open) = window.preferences_window() {
        if let Some(page) = page {
            select(&open, page);
        }
        open.present();
        return;
    }
    let admin = window.session().is_some_and(|session| session.connection.is_admin());
    let list = gtk::ListBox::builder().selection_mode(gtk::SelectionMode::Browse).css_classes(["navigation-sidebar"]).build();
    for entry in entries(admin) {
        if let Some(heading) = entry.heading {
            let label = gtk::Label::builder().label(heading).xalign(0.0).css_classes(["dim-label", "gallery-sidebar-heading"]).build();
            list.append(&gtk::ListBoxRow::builder().child(&label).selectable(false).activatable(false).focusable(false).build());
        }
        let content = gtk::Box::builder().spacing(12).build();
        content.append(&gtk::Image::from_icon_name(entry.icon));
        content.append(&gtk::Label::builder().label(entry.title).xalign(0.0).build());
        // The drive's own pages, only while it is on.
        let drive_page = drive_pages().any(|page| page.id == entry.id);
        list.append(&gtk::ListBoxRow::builder().child(&content).name(entry.id).visible(!drive_page || crate::drive_on()).build());
    }
    let sidebar_toolbar = adw::ToolbarView::new();
    sidebar_toolbar.add_top_bar(&adw::HeaderBar::new());
    sidebar_toolbar.set_content(Some(&gtk::ScrolledWindow::builder().child(&list).hscrollbar_policy(gtk::PolicyType::Never).build()));
    let sidebar = adw::NavigationPage::builder().title(tr("Preferences")).child(&sidebar_toolbar).build();
    let pages = gtk::Stack::new();
    let content_toolbar = adw::ToolbarView::new();
    content_toolbar.add_top_bar(&adw::HeaderBar::new());
    content_toolbar.set_content(Some(&pages));
    // A page opens a level of its own (the account's devices) by pushing it here; another page chosen goes back.
    let shown_page = adw::NavigationPage::builder().title("").tag(SHOWN_PAGE).child(&content_toolbar).build();
    let levels = adw::NavigationView::new();
    levels.add(&shown_page);
    let content = adw::NavigationPage::builder().title("").child(&levels).build();
    let split = adw::NavigationSplitView::builder().sidebar(&sidebar).content(&content).min_sidebar_width(200.0).max_sidebar_width(260.0).build();
    let preferences = adw::Window::builder().title(tr("Preferences")).default_width(920).default_height(680).transient_for(window).content(&split).build();
    let narrow = adw::Breakpoint::new(adw::BreakpointCondition::parse("max-width: 560sp").expect("a valid condition"));
    narrow.add_setter(&split, "collapsed", Some(&true.to_value()));
    preferences.add_breakpoint(narrow);
    let changed = Rc::new(Cell::new(false));
    let shown: Rc<std::cell::RefCell<String>> = Rc::default();
    let (weak_window, applied_window) = (window.downgrade(), window.downgrade());
    let context = crate::drive_preferences::Context {
        changed: changed.clone(),
        report: Rc::new(move |message: &str| {
            if let Some(window) = weak_window.upgrade() {
                window.toast(message);
            }
        }),
        // The tag mark shows or goes on the grids as its switch is turned.
        applied: Rc::new(move |key: &str| {
            if let Some(window) = applied_window.upgrade().filter(|_| key == "grid.tags") {
                window.gather_tag_marks();
            }
        }),
    };
    let (weak_window, weak_pages, weak_content, weak_split, settings_changed) = (window.downgrade(), pages.downgrade(), content.downgrade(), split.downgrade(), changed.clone());
    let (weak_levels, weak_shown_page) = (levels.downgrade(), shown_page.downgrade());
    list.connect_row_selected(move |_, row| {
        let (Some(row), Some(window), Some(pages), Some(content), Some(split)) = (row, weak_window.upgrade(), weak_pages.upgrade(), weak_content.upgrade(), weak_split.upgrade()) else { return };
        if let Some(levels) = weak_levels.upgrade() {
            levels.pop_to_tag(SHOWN_PAGE);
        }
        let id = row.widget_name().to_string();
        // Leaving a drive page where something changed: the daemon reads its settings again.
        if *shown.borrow() != id && settings_changed.replace(false) {
            verso_desktop::preferences::restart_daemon();
        }
        shown.replace(id.clone());
        // Drawn anew each time, so a page shows things as they are now.
        if let Some(old) = pages.child_by_name(&id) {
            pages.remove(&old);
        }
        let drawn: gtk::Widget = match id.as_str() {
            "account" => account_page(&window).upcast(),
            "features" => crate::account_settings::features_page(&window).upcast(),
            "ai" => ai_page(&window).upcast(),
            "drive" if !verso_core::product::current().drive => drive_unavailable_page().upcast(),
            "drive" => drive_page(&window).upcast(),
            "admin" => crate::admin::admin_preferences(&window).upcast(),
            other => match drive_pages().chain([&GENERAL, &APPEARANCE, crosslink_page()]).find(|page| page.id == other) {
                Some(layout) => crate::drive_preferences::page(layout, &context, window.upcast_ref()).upcast(),
                None => return,
            },
        };
        pages.add_named(&drawn, Some(&id));
        pages.set_visible_child_name(&id);
        let title = entries(true).iter().find(|entry| entry.id == id).map_or(String::new(), |entry| entry.title.to_owned());
        content.set_title(&title);
        if let Some(shown_page) = weak_shown_page.upgrade() {
            shown_page.set_title(&title);
        }
        split.set_show_content(true);
    });
    preferences.connect_close_request(move |_| {
        if changed.replace(false) {
            verso_desktop::preferences::restart_daemon();
        }
        glib::Propagation::Proceed
    });
    window.set_preferences_window(&preferences);
    select(&preferences, page.unwrap_or("account"));
    preferences.present();
}

/// The tag of the content side's first level, the page chosen in the sidebar.
const SHOWN_PAGE: &str = "shown";

/// Open one of the window's pages, by its id.
fn select(preferences: &adw::Window, id: &str) {
    let Some(list) = find_list(preferences.upcast_ref()) else { return };
    let mut index = 0;
    while let Some(row) = list.row_at_index(index) {
        if row.widget_name() == id {
            list.select_row(Some(&row));
            return;
        }
        index += 1;
    }
}

/// The window's sidebar list.
fn find_list(widget: &gtk::Widget) -> Option<gtk::ListBox> {
    if let Some(list) = widget.downcast_ref::<gtk::ListBox>() {
        return Some(list.clone());
    }
    let mut child = widget.first_child();
    while let Some(current) = child {
        if let Some(found) = find_list(&current) {
            return Some(found);
        }
        child = current.next_sibling();
    }
    None
}

/// Show or hide the drive's own pages in the window's sidebar (General, Folders, Other Apps), as the drive is on or off.
fn show_drive_pages(preferences: &gtk::Widget, on: bool) {
    let Some(list) = find_list(preferences) else { return };
    let mut index = 0;
    while let Some(row) = list.row_at_index(index) {
        if drive_pages().any(|page| page.id == row.widget_name()) {
            row.set_visible(on);
        }
        index += 1;
    }
}

/// Verso Drive: its switch, then, while it is on, where it is, whether it is mounted, and the buttons to mount,
/// unmount and open it.
/// Verso Drive in Verso's Flatpak and AppImage: not there, why, and where to have it.
/// AI's page in the sidebar: Adwaita's flask, as no AI symbol of its own is in the icon theme.
const AI_ICON: &str = "applications-science-symbolic";

/// AI: the switch of Verso's MCP server (`mcp`), off by default; once on, how an agent connects to it, whether one is,
/// and what it may do beyond looking and moving about: take pictures of Verso's windows, and change Verso's settings.
fn ai_page(window: &Window) -> adw::PreferencesPage {
    let page = adw::PreferencesPage::new();
    let on = crate::mcp::enabled();
    let switch_group = adw::PreferencesGroup::new();
    let switch = adw::SwitchRow::builder()
        // Translators: The switch at the top of the AI page of Preferences.
        .title(tr("Let AI Agents Use Verso"))
        // Translators: The line under the switch Let AI Agents Use Verso in Preferences. Claude Code is an AI agent's
        // name: keep it.
        .subtitle(tr("An AI agent you run, Claude Code for one, can use Verso's window as you do: see what it shows, go to a page, open a photo. On this computer only, and nothing it does deletes or changes your photos."))
        .active(on)
        .build();
    switch_group.add(&switch);
    page.add(&switch_group);

    let connect = adw::PreferencesGroup::builder()
        // Translators: A heading on the AI page of Preferences, over the commands that connect an AI agent to Verso.
        .title(tr("Connect an Agent"))
        // Translators: The line under the heading Connect an Agent in Preferences. MCP is the Model Context Protocol,
        // by which AI agents use apps: keep the name. The commands are shown below it.
        .description(tr("Verso's MCP server: an agent starts the command, which reaches Verso while this switch is on."))
        .visible(on)
        .build();
    let command = crate::mcp::command();
    for (title, text) in [
        // Translators: A row on the AI page of Preferences, over the command that connects the AI agent Claude Code to
        // Verso: the agent's name, kept as it is.
        (tr("Claude Code"), format!("claude mcp add verso -- {command}")),
        // Translators: A row on the AI page of Preferences, over the command that connects any other AI agent that
        // speaks MCP (the Model Context Protocol) to Verso.
        (tr("Any MCP Client"), command),
    ] {
        let row = adw::ActionRow::builder().title(title).subtitle(glib::markup_escape_text(&text)).subtitle_selectable(true).css_classes(["property"]).build();
        // Translators: Copy: the tooltip of a button that copies a command to the clipboard, on the AI page of
        // Preferences; also the button that copies a new API key.
        let copy = gtk::Button::builder().icon_name("edit-copy-symbolic").tooltip_text(tr("Copy")).valign(gtk::Align::Center).css_classes(["flat"]).build();
        let weak = window.downgrade();
        copy.connect_clicked(move |button| {
            button.clipboard().set_text(&text);
            if let Some(window) = weak.upgrade() {
                // Translators: A brief message after a command was copied to the clipboard on the AI page of Preferences.
                window.toast(tr("Command copied"));
            }
        });
        row.add_suffix(&copy);
        connect.add(&row);
    }
    // Translators: A row on the AI page of Preferences, saying how many AI agents are connected to Verso now.
    let status = adw::ActionRow::builder().title(tr("Agents")).css_classes(["property"]).build();
    let said = |count: usize| match count {
        // Translators: Under Agents on the AI page of Preferences: no AI agent is connected to Verso now.
        0 => tr("None connected").to_owned(),
        // Translators: Under Agents on the AI page of Preferences: one AI agent is connected to Verso now.
        1 => tr("One connected").to_owned(),
        // Translators: Under Agents on the AI page of Preferences: how many AI agents are connected to Verso now
        // (two or more in English). {count} is the number, as 3.
        count => tr_n("{count} connected", "{count} connected", count as u64).replace("{count}", &count.to_string()),
    };
    status.set_subtitle(&said(crate::mcp::connected()));
    let weak_status = status.downgrade();
    crate::mcp::watch(move |count| {
        if let Some(status) = weak_status.upgrade() {
            status.set_subtitle(&said(count));
        }
    });
    connect.add(&status);
    page.add(&connect);

    // Translators: A heading on the AI page of Preferences, over switches for what AI agents may do beyond looking and
    // moving about in Verso.
    let allow = adw::PreferencesGroup::builder().title(tr("Allow")).visible(on).build();
    for (key, title, subtitle) in [
        (
            "ai.pictures",
            // Translators: A switch under Allow on the AI page of Preferences: AI agents may take pictures
            // (screenshots) of Verso's windows.
            tr("Allow Pictures of Verso's Windows"),
            // Translators: The line under the switch Allow Pictures of Verso's Windows in Preferences.
            tr("An agent may see what Verso's windows show, your photos too."),
        ),
        (
            "ai.settings",
            // Translators: A switch under Allow on the AI page of Preferences: AI agents may change Verso's settings.
            tr("Allow Changing Verso's Settings"),
            // Translators: The line under the switch Allow Changing Verso's Settings in Preferences: an agent may never
            // change the settings on this AI page.
            tr("An agent may change Verso's own settings on this computer, never this page's."),
        ),
    ] {
        let setting = verso_desktop::preferences::setting(key);
        let row = adw::SwitchRow::builder().title(title).subtitle(subtitle).active(verso_desktop::preferences::current_value(setting) == "true").build();
        let weak = window.downgrade();
        row.connect_active_notify(move |row| {
            if let (Err(message), Some(window)) = (verso_desktop::preferences::store(key, if row.is_active() { "true" } else { "false" }), weak.upgrade()) {
                window.toast(&message);
            }
        });
        allow.add(&row);
    }
    page.add(&allow);

    let (weak_connect, weak_allow, weak_window) = (connect.downgrade(), allow.downgrade(), window.downgrade());
    switch.connect_active_notify(move |switch| {
        let on = switch.is_active();
        if let Err(message) = verso_desktop::preferences::store("ai.mcp", if on { "true" } else { "false" }) {
            if let Some(window) = weak_window.upgrade() {
                window.toast(&message);
            }
        }
        crate::mcp::sync();
        for group in [weak_connect.upgrade(), weak_allow.upgrade()].into_iter().flatten() {
            group.set_visible(on);
        }
    });
    page
}

fn drive_unavailable_page() -> adw::PreferencesPage {
    let why = if verso_core::product::current().appimage {
        // Translators: On the Verso Drive page of Preferences in Verso's AppImage (a single file that runs as an app),
        // which has no drive. Homebrew is a package manager: keep the name.
        to_translate("Your library as a drive in Files needs Verso installed on the system, not run from an AppImage, so it is not part of this version of Verso. Verso installed with Homebrew has it.")
    } else {
        // Translators: On the Verso Drive page of Preferences in Verso's Flatpak, which has no drive. Homebrew is a
        // package manager: keep the name.
        to_translate("Your library as a drive in Files needs access outside the Flatpak's sandbox, so it is not part of this version of Verso. Verso installed with Homebrew has it.")
    };
    let status = adw::StatusPage::builder().icon_name("drive-harddisk-symbolic").title(tr("Verso Drive")).description(tr(why)).build();
    // Translators: A link on the Verso Drive page of Preferences in the Flatpak and the AppImage, to the instructions
    // for installing Verso with Homebrew, a package manager (keep the name).
    status.set_child(Some(&gtk::LinkButton::builder().label(tr("Installing Verso with Homebrew")).uri("https://github.com/jakobhviid/verso#with-homebrew").halign(gtk::Align::Center).build()));
    let group = adw::PreferencesGroup::new();
    group.add(&status);
    let page = adw::PreferencesPage::new();
    page.add(&group);
    page
}

fn drive_page(window: &Window) -> adw::PreferencesPage {
    let page = adw::PreferencesPage::new();
    let switch_group = adw::PreferencesGroup::builder()
        // Translators: At the top of the Verso Drive page of Preferences. Originals are the photos' full files.
        .description(tr("Verso Drive shows your library as folders in Files and in every file dialog, so any program can open a photo. Originals download only when something opens them."))
        .build();
    let on = crate::drive_on();
    let switch = adw::SwitchRow::builder()
        .title(tr("Verso Drive"))
        // Translators: The line under the switch Verso Drive in Preferences: show the photo library in Files, GNOME's
        // file manager.
        .subtitle(tr("Show your library in Files"))
        .active(on)
        .build();
    switch_group.add(&switch);
    page.add(&switch_group);
    let group = adw::PreferencesGroup::builder().title(tr("Status")).visible(on).build();
    let state = adw::ActionRow::builder()
        .title(tr("Drive"))
        // Translators: Under Drive on the drive's Status page in Preferences, while whether it is mounted is looked up.
        .subtitle(tr("Checking…"))
        .build();
    // Translators: A row on the drive's Status page in Preferences: the drive's connection to the Immich server.
    let connection = adw::ActionRow::builder().title(tr("Connection")).visible(false).build();
    // What the drive's Status page shows besides: uploads, the cache, where the sign-in is kept.
    // Translators: A row on the drive's Status page in Preferences: the uploads through the drive's Upload folder.
    let uploads = adw::ActionRow::builder().title(tr("Uploads")).visible(false).build();
    // Translators: A row on the drive's Status page in Preferences: how much its cache of downloaded files holds.
    let cache = adw::ActionRow::builder().title(tr("Cache")).visible(false).build();
    // Translators: A row on the drive's Status page in Preferences: where the drive's sign-in to the server is kept.
    let kept = adw::ActionRow::builder().title(tr("Sign-In")).visible(false).build();
    // Translators: Open in Files: a button on the drive's Status page in Preferences, and an item of Verso's top bar
    // menu, that open the drive in Files, GNOME's file manager.
    let open = gtk::Button::builder().label(tr("Open in Files")).valign(gtk::Align::Center).visible(false).build();
    // Translators: A button on the drive's Status page in Preferences that mounts the drive (makes it appear in Files).
    let mount = gtk::Button::builder().label(tr("Mount")).valign(gtk::Align::Center).css_classes(["suggested-action"]).visible(false).build();
    // Translators: A button on the drive's Status page in Preferences that unmounts the drive (takes it out of Files).
    let unmount = gtk::Button::builder().label(tr("Unmount")).valign(gtk::Align::Center).visible(false).build();
    state.add_suffix(&open);
    state.add_suffix(&mount);
    state.add_suffix(&unmount);
    group.add(&state);
    group.add(&connection);
    group.add(&uploads);
    group.add(&cache);
    group.add(&kept);
    page.add(&group);

    let refresh: Rc<dyn Fn()> = {
        let (weak_state, weak_connection, weak_open, weak_mount, weak_unmount) =
            (state.downgrade(), connection.downgrade(), open.downgrade(), mount.downgrade(), unmount.downgrade());
        let (weak_uploads, weak_cache, weak_kept) = (uploads.downgrade(), cache.downgrade(), kept.downgrade());
        Rc::new(move || {
            let (weak_state, weak_connection, weak_open, weak_mount, weak_unmount) =
                (weak_state.clone(), weak_connection.clone(), weak_open.clone(), weak_mount.clone(), weak_unmount.clone());
            let (weak_uploads, weak_cache, weak_kept) = (weak_uploads.clone(), weak_cache.clone(), weak_kept.clone());
            crate::tasks::run(session::current_status(), move |status| {
                if let (Some(uploads), Some(cache), Some(kept), Some(status)) = (weak_uploads.upgrade(), weak_cache.upgrade(), weak_kept.upgrade(), status.as_ref()) {
                    uploads.set_visible(status.uploads_text().is_some());
                    uploads.set_subtitle(&status.uploads_text().unwrap_or_default());
                    cache.set_visible(true);
                    cache.set_subtitle(&status.cache_text(verso_desktop::preferences::format_size));
                    kept.set_visible(!status.credential_place.is_empty());
                    kept.set_subtitle(&status.credential_place);
                }
                let (Some(state), Some(connection), Some(open), Some(mount), Some(unmount)) =
                    (weak_state.upgrade(), weak_connection.upgrade(), weak_open.upgrade(), weak_mount.upgrade(), weak_unmount.upgrade())
                else {
                    return;
                };
                match status {
                    Some(status) => {
                        state.set_subtitle(if status.mounted {
                            // Translators: Under Drive on the drive's Status page in Preferences: the drive is mounted.
                            tr("Mounted")
                        } else {
                            // Translators: Under Drive on the drive's Status page in Preferences: the drive is not
                            // mounted.
                            tr("Not mounted")
                        });
                        connection.set_visible(true);
                        connection.set_subtitle(&status.connection_text());
                        open.set_visible(status.mounted);
                        unmount.set_visible(status.mounted);
                        mount.set_visible(!status.mounted);
                    }
                    None => {
                        // Translators: Under Drive on the drive's Status page in Preferences: the drive's service is
                        // not set up, so there is no drive yet.
                        state.set_subtitle(tr("Not set up"));
                        mount.set_visible(true);
                    }
                }
            });
        })
    };
    refresh();
    let set_mounted = |button: &gtk::Button, mounted: bool, refresh: Rc<dyn Fn()>, window: &Window| {
        let weak_window = window.downgrade();
        button.connect_clicked(move |button| {
            button.set_sensitive(false);
            let (refresh, weak_window, weak_button) = (refresh.clone(), weak_window.clone(), button.downgrade());
            crate::tasks::run(async move { session::set_mounted(mounted) }, move |outcome| {
                if let (Err(message), Some(window)) = (outcome, weak_window.upgrade()) {
                    window.toast(&message);
                }
                if let Some(button) = weak_button.upgrade() {
                    button.set_sensitive(true);
                }
                // The daemon takes a few seconds to mount; look again then.
                let later = refresh.clone();
                glib::timeout_add_seconds_local_once(3, move || later());
                refresh();
            });
        });
    };
    set_mounted(&mount, true, refresh.clone(), window);
    set_mounted(&unmount, false, refresh.clone(), window);
    // The switch writes `mount.enabled` and restarts the service, which mounts the drive or takes it away.
    let reverting = Rc::new(Cell::new(false));
    let (weak_window, weak_group, weak_state, weak_mount) = (window.downgrade(), group.downgrade(), state.downgrade(), mount.downgrade());
    switch.connect_active_notify(move |switch| {
        if reverting.get() {
            return;
        }
        let on = switch.is_active();
        switch.set_sensitive(false);
        if let Some(preferences) = switch.root() {
            show_drive_pages(preferences.upcast_ref(), on);
        }
        let (refresh, weak_window, weak_group, weak_switch, reverting) = (refresh.clone(), weak_window.clone(), weak_group.clone(), switch.downgrade(), reverting.clone());
        let (weak_state, weak_mount) = (weak_state.clone(), weak_mount.clone());
        crate::tasks::run(async move { session::set_drive(on).await }, move |outcome| {
            let Some(switch) = weak_switch.upgrade() else { return };
            switch.set_sensitive(true);
            let now = match outcome {
                Ok(()) => on,
                Err(message) => {
                    if let Some(window) = weak_window.upgrade() {
                        window.toast(&message);
                    }
                    reverting.set(true);
                    switch.set_active(crate::drive_on());
                    reverting.set(false);
                    crate::drive_on()
                }
            };
            if let Some(preferences) = switch.root() {
                show_drive_pages(preferences.upcast_ref(), now);
            }
            if let Some(group) = weak_group.upgrade() {
                group.set_visible(now);
            }
            if !now {
                return refresh();
            }
            // Switched on, the drive mounts within seconds: it reads Mounting until it is up, rather than Not mounted
            // with a Mount button, which read as if switching it on had not been enough.
            if let Some(state) = weak_state.upgrade() {
                // Translators: Under Drive on the drive's Status page in Preferences, just after it was switched on.
                state.set_subtitle(tr("Mounting…"));
            }
            if let Some(mount) = weak_mount.upgrade() {
                mount.set_visible(false);
            }
            // Looked at each second, for up to 20, until it is mounted; then, or at the last look, the page shows it.
            let (tries, done, refresh) = (Rc::new(Cell::new(0)), Rc::new(Cell::new(false)), refresh.clone());
            glib::timeout_add_seconds_local(1, move || {
                if done.get() {
                    return glib::ControlFlow::Break;
                }
                tries.set(tries.get() + 1);
                let (refresh, done, last) = (refresh.clone(), done.clone(), tries.get() >= 20);
                crate::tasks::run(session::current_status(), move |status| {
                    if status.is_some_and(|status| status.mounted) || last {
                        done.set(true);
                        refresh();
                    }
                });
                if last { glib::ControlFlow::Break } else { glib::ControlFlow::Continue }
            });
        });
    });
    let weak_window = window.downgrade();
    open.connect_clicked(move |_| {
        let Some(window) = weak_window.upgrade() else { return };
        let shown = window.clone();
        crate::tasks::run(session::current_status(), move |status| {
            if let Some(status) = status {
                gtk::FileLauncher::new(Some(&gio::File::for_path(status.mount_point))).launch(Some(&shown), gio::Cancellable::NONE, |_| {});
            }
        });
    });
    page
}

fn account_page(window: &Window) -> adw::PreferencesPage {
    let page = adw::PreferencesPage::new();
    let group = adw::PreferencesGroup::builder().title(tr("Account")).build();
    if let Some(session) = window.session() {
        let connection = &session.connection;
        group.add(&adw::ActionRow::builder().title(tr("Server")).subtitle(glib::markup_escape_text(&connection.server)).subtitle_selectable(true).css_classes(["property"]).build());
        if let Some(account) = &connection.account {
            // Translators: A row on the Account page of Preferences, over the account's name and email address.
            group.add(&adw::ActionRow::builder().title(tr("Signed In As")).subtitle(glib::markup_escape_text(&format!("{} ({})", account.name, account.email))).css_classes(["property"]).build());
        }
        let kind = if connection.with_api_key {
            // Translators: Under Signed In With on the Account page of Preferences: the app signed in with an API key.
            tr("An API key")
        } else {
            // Translators: Under Signed In With on the Account page of Preferences: the app signed in with a password or
            // single sign-on, which gave it a session.
            tr("A session, from signing in")
        };
        // Translators: A row on the Account page of Preferences: how the app signed in to the account.
        group.add(&adw::ActionRow::builder().title(tr("Signed In With")).subtitle(kind).css_classes(["property"]).build());
        if let Some(certificate) = connection.client.trusted_certificate() {
            group.add(&trusted_certificate_row(window, certificate));
        }
    }
    page.add(&group);
    page.add(&crate::account_settings::profile_group(window));
    if window.session().is_some_and(|session| !session.connection.with_api_key) {
        page.add(&crate::account_settings::password_group(window));
        page.add(&keys_group(window));
        page.add(&devices_group(window));
    }
    let sign_out_group = adw::PreferencesGroup::new();
    // Without a drive there is none to take away.
    if verso_core::product::current().drive {
        // Translators: Above the button Sign Out… on the Account page of Preferences.
        sign_out_group.set_description(Some(tr("Signing out also takes Verso Drive out of Files.")));
    }
    // Translators: Sign Out…: a button on the Account page of Preferences, an item of the account's menu in the window,
    // and an item of Verso's top bar menu. Each asks before it signs out.
    let sign_out = adw::ButtonRow::builder().title(tr("Sign Out…")).css_classes(["destructive-action"]).build();
    let weak_window = window.downgrade();
    sign_out.connect_activated(move |row| {
        if let Some(preferences) = row.root().and_downcast::<adw::Window>() {
            preferences.close();
        }
        if let Some(window) = weak_window.upgrade() {
            window.confirm_sign_out();
        }
    });
    sign_out_group.add(&sign_out);
    page.add(&sign_out_group);
    page
}

/// The certificate trusted for the server where the system does not trust it (ARCHITECTURE.md, "A certificate of the
/// server's own"), and forgetting it: the next connection asks again, unless the system trusts the server by then.
fn trusted_certificate_row(window: &Window, certificate: immich_api::CertificatePin) -> adw::ActionRow {
    let row = adw::ActionRow::builder()
        // Translators: A row on the Account page of Preferences over the fingerprint of the server's own certificate,
        // which the user chose to trust. SHA-256 is the fingerprint's kind: keep it.
        .title(tr("Trusted Certificate (SHA-256)"))
        .subtitle(verso_desktop::session::fingerprint_lines(certificate, 16))
        .subtitle_selectable(true)
        .css_classes(["property", "monospace"])
        .build();
    // Translators: A button beside the trusted certificate on the Account page of Preferences; it asks before it
    // forgets the certificate.
    let forget = gtk::Button::builder().label(tr("Forget…")).valign(gtk::Align::Center).css_classes(["flat"]).build();
    let weak_window = window.downgrade();
    forget.connect_clicked(move |button| {
        let Some(window) = weak_window.upgrade() else { return };
        let Some(preferences) = button.root().and_downcast::<adw::Window>() else { return };
        let shown = window.clone();
        let closing = preferences.downgrade();
        crate::dialogs::confirm(
            &preferences,
            // Translators: The question asked before the server's trusted certificate is forgotten.
            tr("Forget the Certificate?"),
            // Translators: The text under the question Forget the Certificate?
            tr("Verso stops trusting this certificate and connects again, asking about the server's certificate, unless this computer trusts it."),
            tr("Forget"),
            true,
            move || {
                if let Some(preferences) = closing.upgrade() {
                    preferences.close();
                }
                shown.forget_certificate();
            },
        );
    });
    row.add_suffix(&forget);
    row
}

/// The devices signed in to the account: one row saying how many, which opens them on a level of their own, as an
/// account may be signed in on hundreds.
fn devices_group(window: &Window) -> adw::PreferencesGroup {
    let group = adw::PreferencesGroup::new();
    let row = adw::ActionRow::builder()
        // Translators: Devices: a row on the Account page of Preferences that opens the list of the devices and apps
        // signed in to the account, and the title of that list's page.
        .title(tr("Devices"))
        // Translators: The line under Devices on the Account page of Preferences, and over the list of devices.
        .subtitle(tr("Where this account is signed in."))
        .activatable(true)
        .build();
    row.add_suffix(&gtk::Image::from_icon_name("go-next-symbolic"));
    group.add(&row);
    let weak_window = window.downgrade();
    row.connect_activated(move |row| {
        let (Some(window), Some(levels)) = (weak_window.upgrade(), row.ancestor(adw::NavigationView::static_type()).and_downcast::<adw::NavigationView>()) else { return };
        levels.push(&devices_page(&window, row));
    });
    let Some(session) = window.session() else { return group };
    count_devices(&session.connection.client, &row);
    group
}

/// How many devices are signed in, as the Devices row's subtitle.
fn count_devices(client: &immich_api::Client, row: &adw::ActionRow) {
    let client = client.clone();
    let weak_row = row.downgrade();
    crate::tasks::run(async move { client.sessions().await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| {
        let Some(row) = weak_row.upgrade() else { return };
        match outcome {
            Ok(sessions) => row.set_subtitle(
                // Translators: Under Devices on the Account page of Preferences: how many devices and apps are signed
                // in to the account. {count} is the number, as 3.
                &tr_n("{count} signed in", "{count} signed in", sessions.len() as u64).replace("{count}", &sessions.len().to_string()),
            ),
            // A server without the sessions endpoint has no devices to show.
            Err(_) => row.set_visible(false),
        }
    });
}

/// The devices' own level: each device signed in, the newest first, and signing the others out.
fn devices_page(window: &Window, count_row: &adw::ActionRow) -> adw::NavigationPage {
    let group = adw::PreferencesGroup::builder().description(tr("Where this account is signed in.")).build();
    // Translators: A button over the list of devices signed in to the account, in Preferences; it asks before it signs
    // out every device but this app.
    let others = gtk::Button::builder().label(tr("Sign Out Others…")).valign(gtk::Align::Center).css_classes(["flat"]).build();
    group.set_header_suffix(Some(&others));
    let preferences_page = adw::PreferencesPage::new();
    preferences_page.add(&group);
    let toolbar = adw::ToolbarView::new();
    toolbar.add_top_bar(&adw::HeaderBar::new());
    toolbar.set_content(Some(&preferences_page));
    let level = adw::NavigationPage::builder().title(tr("Devices")).child(&toolbar).build();
    let rows: Rc<std::cell::RefCell<Vec<adw::ActionRow>>> = Rc::default();
    let Some(session) = window.session() else { return level };
    let client = session.connection.client.clone();
    let fill = {
        let (client, weak_group, rows) = (client.clone(), group.downgrade(), rows.clone());
        Rc::new(move || {
            let (client, weak_group, rows) = (client.clone(), weak_group.clone(), rows.clone());
            crate::tasks::run(async move { client.sessions().await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| {
                let Some(group) = weak_group.upgrade() else { return };
                for row in rows.borrow_mut().drain(..) {
                    group.remove(&row);
                }
                let mut sessions = match outcome {
                    Ok(sessions) => sessions,
                    Err(message) => return group.set_description(Some(message.text())),
                };
                sessions.sort_by_key(|session| std::cmp::Reverse(session.updated_at));
                for device in &sessions {
                    let name = [device.device_os.as_str(), device.device_type.as_str()].into_iter().filter(|part| !part.is_empty()).collect::<Vec<_>>().join(" · ");
                    let mut line = verso_desktop::text::taken(device.updated_at.naive_utc());
                    if device.current {
                        // Translators: Before the time a device was last active, in the list of devices signed in to the
                        // account in Preferences: the device is this app itself.
                        line = format!("{} · {line}", tr("This app"));
                    }
                    // Translators: In the list of devices signed in to the account in Preferences: a device whose kind
                    // and system the server does not know.
                    let unnamed = tr("A device");
                    let row = adw::ActionRow::builder().title(glib::markup_escape_text(if name.is_empty() { unnamed } else { &name })).subtitle(line).build();
                    group.add(&row);
                    rows.borrow_mut().push(row);
                }
            });
        })
    };
    fill();
    let (weak_window, weak_count_row) = (window.downgrade(), count_row.downgrade());
    others.connect_clicked(move |_| {
        let Some(window) = weak_window.upgrade() else { return };
        let (shown, fill, weak_count_row) = (window.clone(), fill.clone(), weak_count_row.clone());
        crate::dialogs::confirm(
            &window,
            // Translators: The question asked before every other device signed in to the account is signed out.
            tr("Sign Out the Other Devices?"),
            // Translators: The text under the question Sign Out the Other Devices?
            tr("Every other app and browser signed in to this account signs out. This one stays signed in."),
            // Translators: The button of the question Sign Out the Other Devices? that signs them out.
            tr("Sign Out Others"),
            true,
            move || {
                let Some(session) = shown.session() else { return };
                let (client, done, fill, weak_count_row) = (session.connection.client.clone(), shown.clone(), fill.clone(), weak_count_row.clone());
                crate::tasks::run(async move { client.delete_other_sessions().await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| {
                    let signed_out = outcome.is_ok();
                    // Translators: A brief message after every other device signed in to the account was signed out.
                    done.toast(outcome.map(|()| verso_desktop::errors::Failure::from(tr("The other devices are signed out"))).unwrap_or_else(|message| message));
                    if signed_out {
                        fill();
                        if let (Some(row), Some(session)) = (weak_count_row.upgrade(), done.session()) {
                            count_devices(&session.connection.client, &row);
                        }
                    }
                });
            },
        );
    });
    level
}

/// The account's API keys: deleting one, and making one, whose secret shows once.
fn keys_group(window: &Window) -> adw::PreferencesGroup {
    let group = adw::PreferencesGroup::builder()
        // Translators: A heading on the Account page of Preferences, over the account's API keys (keys that let
        // programs use the account without its password).
        .title(tr("API Keys"))
        // Translators: The line under the heading API Keys on the Account page of Preferences.
        .description(tr("Keys let scripts and other apps use this account."))
        .build();
    // Translators: A button beside the heading API Keys in Preferences; it asks for the new key's name.
    let new_key = gtk::Button::builder().label(tr("New Key…")).valign(gtk::Align::Center).css_classes(["flat"]).build();
    group.set_header_suffix(Some(&new_key));
    let weak_window = window.downgrade();
    new_key.connect_clicked(move |_| {
        let Some(window) = weak_window.upgrade() else { return };
        let shown = window.clone();
        crate::dialogs::ask_text(
            &window,
            // Translators: The title of the dialog that asks for a new API key's name, in Preferences.
            tr("New API Key"),
            // Translators: Name: the title of a field where a name is typed (a new API key's, album's, tag's or
            // person's, a smart album's, or the account's own), in a dialog or a settings row.
            tr("Name"),
            "",
            // Translators: Create: the button of a dialog that makes something new under the name typed in it (an API
            // key, an album, a tag).
            tr("Create"),
            move |name| {
                let Some(session) = shown.session() else { return };
                let (client, done) = (session.connection.client.clone(), shown.clone());
                crate::tasks::run(async move { client.create_api_key(&name, &["all".to_owned()]).await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| match outcome {
                    Ok(created) => show_secret(&done, created.secret.expose()),
                    Err(message) => done.toast(&message),
                });
            },
        );
    });
    let Some(session) = window.session() else { return group };
    let client = session.connection.client.clone();
    let (weak_group, weak_window) = (group.downgrade(), window.downgrade());
    crate::tasks::run(async move { client.api_keys().await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| {
        let Some(group) = weak_group.upgrade() else { return };
        let Ok(keys) = outcome else { return group.set_visible(false) };
        for key in keys {
            let row = adw::ActionRow::builder()
                .title(glib::markup_escape_text(&key.name))
                // Translators: Under an API key's name in Preferences: when the key was made. {date} is a day, as
                // "3 March 2025".
                .subtitle(tr("Made {date}").replace("{date}", &verso_desktop::text::day(key.created_at.date_naive())))
                .build();
            // Translators: The tooltip of the button beside an API key in Preferences that deletes it, after asking.
            let delete = gtk::Button::builder().icon_name("user-trash-symbolic").tooltip_text(tr("Delete the Key")).valign(gtk::Align::Center).css_classes(["flat"]).build();
            let (weak_window, weak_row, id) = (weak_window.clone(), row.downgrade(), key.id.clone());
            delete.connect_clicked(move |_| {
                let Some(window) = weak_window.upgrade() else { return };
                let (shown, weak_row, id) = (window.clone(), weak_row.clone(), id.clone());
                crate::dialogs::confirm(
                    &window,
                    // Translators: The question asked before an API key is deleted, in Preferences.
                    tr("Delete the Key?"),
                    // Translators: The text under the question Delete the Key?
                    tr("Whatever uses it can no longer reach the account. If the drive or this app signed in with it, they sign out."),
                    // Translators: The button of the question Delete the Key? that deletes it.
                    tr("Delete Key"),
                    true,
                    move || {
                        let Some(session) = shown.session() else { return };
                        let (client, id, weak_row, done) = (session.connection.client.clone(), id.clone(), weak_row.clone(), shown.clone());
                        crate::tasks::run(async move { client.delete_api_key(&id).await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| match outcome {
                            Ok(()) => {
                                if let Some(row) = weak_row.upgrade() {
                                    row.set_visible(false);
                                }
                            }
                            Err(message) => done.toast(&message),
                        });
                    },
                );
            });
            row.add_suffix(&delete);
            group.add(&row);
        }
    });
    group
}

/// A new key's secret, shown once, with a button to copy it.
fn show_secret(window: &Window, secret: &str) {
    let dialog = adw::AlertDialog::new(
        // Translators: The title of the dialog that shows a new API key once, just after it was made, in Preferences.
        Some(tr("Your New API Key")),
        // Translators: The text of the dialog Your New API Key, above the key.
        Some(tr("Copy it now: Immich shows it only once.")),
    );
    let label = gtk::Label::builder().label(secret).selectable(true).wrap(true).css_classes(["monospace"]).build();
    dialog.set_extra_child(Some(&label));
    dialog.add_responses(&[
        ("copy", tr("Copy")),
        // Translators: Done: a button that closes a dialog or ends a step (the dialog with a new API key, the last of
        // the welcome pages, editing the window's sidebar).
        ("close", tr("Done")),
    ]);
    dialog.set_response_appearance("copy", adw::ResponseAppearance::Suggested);
    dialog.set_close_response("close");
    let (weak_window, secret) = (window.downgrade(), secret.to_owned());
    dialog.connect_response(Some("copy"), move |_, _| {
        if let Some(window) = weak_window.upgrade() {
            window.clipboard().set_text(&secret);
            // Translators: A brief message after a new API key was copied to the clipboard.
            window.toast(tr("Key copied"));
        }
    });
    dialog.present(Some(window));
}
