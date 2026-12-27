//! Verso's MCP server on Linux (ARCHITECTURE.md, "Verso for AI agents"; the protocol and the tools are the core's,
//! `verso_core::mcp`). While Preferences, AI, has it on (`ai.mcp`), the window's process serves it on a socket of its
//! own, only the user's: `$XDG_RUNTIME_DIR/verso/mcp.sock`, or in the Flatpak the app's own runtime folder, which
//! every process of its sandbox shares. `verso --mcp` is the stdio server an agent starts: it passes each line between
//! the agent and that socket (`pump`). The tools act on the window as a person would; none changes the library.

use std::cell::RefCell;
use std::collections::VecDeque;
use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::rc::Rc;
use std::time::{Duration, Instant};

use adw::prelude::*;
use gtk::{gio, glib};
use serde_json::{json, Value};
use verso_core::mcp::{self, Allowed, Handled};
use verso_core::settings::SETTINGS;

use crate::window::Window;

/// The settings an agent never changes: the AI page's own, where the server is and how one signs in to it, the drive's
/// switch (its page mounts and unmounts as it is turned), and the thumbnailers' safeguard, which no window offers.
const NOT_FOR_AGENTS: &[&str] = &["server.url", verso_core::settings::CERTIFICATE_KEY, "credential.file", "mount.enabled", "thumbnails.safety_net"];

/// How many of GLib's and GTK's messages get_log keeps.
const LOG_LINES: usize = 2000;

thread_local! {
    static SERVER: RefCell<Option<Server>> = const { RefCell::new(None) };
    static APPLICATION: RefCell<Option<glib::WeakRef<adw::Application>>> = const { RefCell::new(None) };
    /// What the AI page shows of the agents connected, told each time one comes or goes.
    static WATCHER: RefCell<Option<Watcher>> = const { RefCell::new(None) };
}

/// What follows the count of agents connected.
type Watcher = Box<dyn Fn(usize)>;

static LOG: std::sync::Mutex<VecDeque<String>> = std::sync::Mutex::new(VecDeque::new());

/// The server while it runs: its socket, and the agents connected.
struct Server {
    service: gio::SocketService,
    path: PathBuf,
    connections: Rc<RefCell<Vec<glib::WeakRef<gio::SocketConnection>>>>,
}

/// Where the window serves MCP, and where `verso --mcp` finds it.
pub fn socket_path() -> PathBuf {
    let runtime = glib::user_runtime_dir();
    let product = verso_core::product::current();
    if product.sandboxed {
        let id = std::env::var("FLATPAK_ID").unwrap_or_else(|_| crate::APP_ID.to_owned());
        runtime.join("app").join(id).join("mcp.sock")
    } else {
        runtime.join(product.folder).join("mcp.sock")
    }
}

/// Whether AI's switch is on (`ai.mcp`), read from `config.toml` as it is now.
pub fn enabled() -> bool {
    switch("ai.mcp")
}

fn switch(key: &str) -> bool {
    SETTINGS.iter().find(|setting| setting.key == key).is_some_and(|setting| verso_desktop::preferences::current_value(setting) == "true")
}

/// The window's command, which the packages put on the path and the tarball beside its `libexec` (the product's
/// `program` is the service's).
const WINDOW_PROGRAM: &str = "verso";

/// The command an agent runs to reach Verso, as this build of it is installed.
pub fn command() -> String {
    let product = verso_core::product::current();
    if product.sandboxed {
        return format!("flatpak run {} --mcp", std::env::var("FLATPAK_ID").unwrap_or_else(|_| crate::APP_ID.to_owned()));
    }
    if let Ok(appimage) = std::env::var("APPIMAGE") {
        return format!("{} --mcp", glib::shell_quote(&appimage).to_string_lossy());
    }
    if glib::find_program_in_path(WINDOW_PROGRAM).is_some() {
        return format!("{WINDOW_PROGRAM} --mcp");
    }
    // The tarball's launcher, beside the folder the window is in (`libexec`), where there is one.
    let window = std::env::current_exe().ok();
    let launcher = window.as_ref().and_then(|window| Some(window.parent()?.parent()?.join(WINDOW_PROGRAM))).filter(|launcher| launcher.is_file());
    let program = launcher.or(window).map(|path| path.to_string_lossy().into_owned()).unwrap_or_else(|| WINDOW_PROGRAM.to_owned());
    format!("{} --mcp", glib::shell_quote(&program).to_string_lossy())
}

/// How many agents are connected.
pub fn connected() -> usize {
    SERVER.with(|server| server.borrow().as_ref().map_or(0, |server| server.connections.borrow().iter().filter(|connection| connection.upgrade().is_some()).count()))
}

/// The AI page follows the agents connected while it shows.
pub fn watch(watcher: impl Fn(usize) + 'static) {
    WATCHER.with(|slot| slot.replace(Some(Box::new(watcher))));
}

fn tell_watcher() {
    let count = connected();
    WATCHER.with(|slot| {
        if let Some(watcher) = slot.borrow().as_ref() {
            watcher(count);
        }
    });
}

/// At the application's start: keep GLib's and GTK's messages for get_log, serve while the setting is on, and follow
/// `config.toml`, so `verso-service configure set ai.mcp true` starts it and false stops it.
pub fn follow(application: &adw::Application) {
    APPLICATION.with(|slot| slot.replace(Some(application.downgrade())));
    glib::log_set_writer_func(|level, fields| {
        // Debugging lines, which GLib shows only when asked (G_MESSAGES_DEBUG), would push the rest out.
        if level == glib::LogLevel::Debug {
            return glib::log_writer_default(level, fields);
        }
        let message = fields.iter().find(|field| field.key() == "MESSAGE").and_then(|field| field.value_str()).unwrap_or_default();
        let domain = fields.iter().find(|field| field.key() == "GLIB_DOMAIN").and_then(|field| field.value_str()).unwrap_or_default();
        if let Ok(mut log) = LOG.lock() {
            if log.len() >= LOG_LINES {
                log.pop_front();
            }
            log.push_back(format!("{} {level:?} {domain}: {message}", glib::DateTime::now_local().ok().and_then(|now| now.format("%H:%M:%S").ok()).unwrap_or_default()));
        }
        glib::log_writer_default(level, fields)
    });
    let file = gio::File::for_path(verso_linux::paths::Paths::from_environment().config_file());
    let monitor = file.monitor_file(gio::FileMonitorFlags::NONE, gio::Cancellable::NONE).ok();
    if let Some(monitor) = &monitor {
        monitor.connect_changed(|_, _, _, _| sync());
    }
    MONITOR.with(|slot| slot.replace(monitor));
    sync();
}

thread_local! {
    static MONITOR: RefCell<Option<gio::FileMonitor>> = const { RefCell::new(None) };
}

/// Serve while `ai.mcp` is on, and stop once it is off.
pub fn sync() {
    let on = enabled();
    let running = SERVER.with(|server| server.borrow().is_some());
    if on && !running {
        match start() {
            Ok(server) => SERVER.with(|slot| slot.replace(Some(server))),
            Err(message) => {
                eprintln!("Verso's MCP server did not start: {message}");
                None
            }
        };
    } else if !on && running {
        stop();
    }
    tell_watcher();
}

fn start() -> Result<Server, String> {
    let path = socket_path();
    let folder = path.parent().ok_or("the socket has no folder")?;
    std::fs::create_dir_all(folder).map_err(|error| error.to_string())?;
    if !verso_core::product::current().sandboxed {
        use std::os::unix::fs::PermissionsExt;
        std::fs::set_permissions(folder, std::fs::Permissions::from_mode(0o700)).map_err(|error| error.to_string())?;
    }
    if path.exists() {
        // Another of the user's Verso serves it already, or one that ended left it.
        if UnixStream::connect(&path).is_ok() {
            return Err(format!("another Verso serves {}", path.display()));
        }
        std::fs::remove_file(&path).map_err(|error| error.to_string())?;
    }
    let service = gio::SocketService::new();
    let address = gio::UnixSocketAddress::new(&path);
    service.add_address(&address, gio::SocketType::Stream, gio::SocketProtocol::Default, None::<&glib::Object>).map_err(|error| error.to_string())?;
    {
        // The user's alone, as its folder is: GIO binds it with the umask's mode.
        use std::os::unix::fs::PermissionsExt;
        std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o600)).map_err(|error| error.to_string())?;
    }
    let connections: Rc<RefCell<Vec<glib::WeakRef<gio::SocketConnection>>>> = Rc::default();
    let kept = connections.clone();
    service.connect_incoming(move |_, connection, _| {
        kept.borrow_mut().retain(|kept| kept.upgrade().is_some());
        kept.borrow_mut().push(connection.downgrade());
        glib::spawn_future_local(serve(connection.clone()));
        tell_watcher();
        true
    });
    service.start();
    Ok(Server { service, path, connections })
}

fn stop() {
    let Some(server) = SERVER.with(|slot| slot.take()) else { return };
    server.service.stop();
    server.service.close();
    // Shut, not closed: a connection waiting for its next line cannot be closed, and shutting it ends that wait and
    // tells the agent's `verso --mcp` it is over.
    for connection in server.connections.borrow().iter().filter_map(|connection| connection.upgrade()) {
        let _ = connection.socket().shutdown(true, true);
    }
    let _ = std::fs::remove_file(&server.path);
}

/// At the application's end: the socket goes with it.
pub fn shut_down() {
    stop();
}

/// A line longer than this ends the connection: no request of the protocol's comes near it.
const LONGEST_LINE: usize = 1 << 20;

/// The next line the agent sends, without its end; none once it closes its end or sends a line too long.
async fn next_line(input: &gio::InputStream, pending: &mut Vec<u8>) -> Option<String> {
    loop {
        if let Some(end) = pending.iter().position(|byte| *byte == b'\n') {
            let line: Vec<u8> = pending.drain(..=end).collect();
            return Some(String::from_utf8_lossy(&line[..end]).into_owned());
        }
        if pending.len() > LONGEST_LINE {
            return None;
        }
        match input.read_bytes_future(65_536, glib::Priority::DEFAULT).await {
            Ok(bytes) if !bytes.is_empty() => pending.extend_from_slice(&bytes),
            _ => return None,
        }
    }
}

/// One agent: each line it sends answered in turn, a tool's once it is done.
async fn serve(connection: gio::SocketConnection) {
    let input = connection.input_stream();
    let output = connection.output_stream();
    let mut pending = Vec::new();
    while let Some(line) = next_line(&input, &mut pending).await {
        let line = line.trim();
        if line.is_empty() {
            continue;
        }
        let allowed = Allowed { pictures: switch("ai.pictures"), settings: switch("ai.settings") };
        let answer = match mcp::handle(line, allowed, verso_core::product::VERSION) {
            Handled::Reply(reply) => reply,
            Handled::Call { id, tool, arguments } => {
                let arguments: Value = serde_json::from_str(&arguments).unwrap_or_else(|_| json!({}));
                match run(&tool, &arguments).await {
                    Answer::Words(words) => mcp::text_result(&id, &words, false),
                    Answer::Failed(words) => mcp::text_result(&id, &words, true),
                    Answer::Picture(png, words) => mcp::picture_result(&id, &png, &words),
                }
            }
            Handled::Nothing => continue,
        };
        if output.write_all_future(format!("{answer}\n").into_bytes(), glib::Priority::DEFAULT).await.is_err() {
            break;
        }
    }
    let _ = connection.close_future(glib::Priority::DEFAULT).await;
    // Told once the connection is gone, so the count is the agents still there.
    glib::idle_add_local_once(tell_watcher);
}

/// A tool's result.
enum Answer {
    Words(String),
    Failed(String),
    Picture(Vec<u8>, String),
}

fn failed(words: impl Into<String>) -> Answer {
    Answer::Failed(words.into())
}

fn data(value: Value) -> Answer {
    Answer::Words(serde_json::to_string_pretty(&value).unwrap_or_default())
}

/// The main window the tools act on: the one in front, or the application's first; one is opened where none is.
fn window() -> Option<Window> {
    let application = APPLICATION.with(|slot| slot.borrow().as_ref().and_then(|weak| weak.upgrade()))?;
    if let Some(window) = application.active_window().and_downcast::<Window>() {
        return Some(window);
    }
    if let Some(window) = application.windows().into_iter().find_map(|window| window.downcast::<Window>().ok()) {
        return Some(window);
    }
    let window = Window::new(&application);
    window.present();
    Some(window)
}

/// Waits for a motion to end, as the window's own take at most this long.
async fn settle(milliseconds: u64) {
    glib::timeout_future(Duration::from_millis(milliseconds)).await;
}

async fn run(tool: &str, arguments: &Value) -> Answer {
    let Some(window) = window() else { return failed("Verso's window is not open.") };
    match tool {
        "get_state" => data(state(&window)),
        "navigate" => navigate(&window, arguments).await,
        "list_items" => list_items(&window, arguments).await,
        "open_photo" => open_photo(&window, arguments).await,
        "close_photo" => {
            if !viewer_shown(&window) {
                return failed("No photo is open.");
            }
            window.close_viewer();
            settle(700).await;
            Answer::Words(format!("The viewer closed: {} shows.", page_title(&window)))
        }
        "zoom_grid" => {
            let step = arguments.get("step").and_then(Value::as_i64).unwrap_or(0);
            if step != 1 && step != -1 {
                return failed("step is 1 (larger squares) or -1 (smaller).");
            }
            let before = crate::grid::shared_size_step();
            WidgetExt::activate_action(&window, if step == 1 { "win.zoom-in" } else { "win.zoom-out" }, None).ok();
            settle(600).await;
            let after = crate::grid::shared_size_step();
            Answer::Words(if after == before {
                format!("The grid is at its last level that way: level {after}.")
            } else {
                format!("The grid zoomed from level {before} to level {after}.")
            })
        }
        "open_settings" => {
            let page = arguments.get("page").and_then(Value::as_str).unwrap_or_default();
            let Some(id) = preferences_page(page) else {
                return failed("page is one of general, appearance, account, immich-features, verso-drive, other-apps, ai.");
            };
            window.show_preferences(Some(id));
            settle(400).await;
            Answer::Words(format!("Preferences shows {page}."))
        }
        "get_settings" => data(Value::Array(
            SETTINGS
                .iter()
                .filter(|setting| !verso_core::product::current().hidden_settings.contains(&setting.key))
                .map(|setting| json!({ "key": setting.key, "value": verso_desktop::preferences::current_value(setting), "description": setting.description, "changeable": changeable(setting.key) }))
                .collect(),
        )),
        "set_setting" => {
            let key = arguments.get("key").and_then(Value::as_str).unwrap_or_default();
            let value = arguments.get("value").and_then(Value::as_str).unwrap_or_default();
            if !changeable(key) {
                return failed(format!("{key} is not one an agent changes."));
            }
            match verso_desktop::preferences::change(key, value) {
                Ok(restart) => {
                    if restart {
                        verso_desktop::preferences::restart_daemon();
                    }
                    if key == "grid.tags" {
                        window.gather_tag_marks();
                    }
                    Answer::Words(format!("{key} is {value}."))
                }
                Err(message) => failed(message),
            }
        }
        "get_log" => {
            let lines = arguments.get("lines").and_then(Value::as_u64).unwrap_or(100).clamp(1, 2000) as usize;
            let log = LOG.lock().map(|log| log.iter().skip(log.len().saturating_sub(lines)).cloned().collect::<Vec<_>>()).unwrap_or_default();
            Answer::Words(format!(
                "GLib's and GTK's messages in this run, the newest last ({} lines). Verso's own lines go to its standard error, which the journal keeps when the desktop started it: journalctl --user --since today | grep verso.\n{}",
                log.len(),
                log.join("\n")
            ))
        }
        "screenshot" => {
            let which = arguments.get("window").and_then(Value::as_str).unwrap_or("main");
            let shown: Option<gtk::Widget> = match which {
                "main" => Some(window.clone().upcast()),
                "settings" => window.preferences_window().map(|preferences| preferences.upcast()),
                _ => return failed("window is main or settings."),
            };
            let Some(shown) = shown else { return failed("Preferences is not open: open_settings opens it.") };
            match picture(&shown) {
                Some(png) => Answer::Picture(png, format!("Verso's {which} window, {} by {} points.", shown.width(), shown.height())),
                None => failed("The window could not be drawn: it may not be shown yet."),
            }
        }
        other => failed(format!("Linux's Verso has no tool {other}.")),
    }
}

fn changeable(key: &str) -> bool {
    !key.starts_with("ai.") && !NOT_FOR_AGENTS.contains(&key) && SETTINGS.iter().any(|setting| setting.key == key) && !verso_core::product::current().hidden_settings.contains(&key)
}

/// The window's Preferences page for a page an agent names.
fn preferences_page(page: &str) -> Option<&'static str> {
    Some(match page {
        "general" => "verso-general",
        "appearance" => "appearance",
        "account" => "account",
        "immich-features" => "features",
        "verso-drive" => "drive",
        "other-apps" => "crosslink",
        "ai" => "ai",
        _ => return None,
    })
}

fn viewer_shown(window: &Window) -> bool {
    window.shown_page().and_then(|page| page.tag()).is_some_and(|tag| tag == "viewer")
}

fn page_title(window: &Window) -> String {
    window.shown_page().map(|page| page.title().to_string()).unwrap_or_default()
}

fn rect(rect: &gtk::graphene::Rect) -> Value {
    json!({ "x": rect.x().round(), "y": rect.y().round(), "width": rect.width().round(), "height": rect.height().round() })
}

fn state(window: &Window) -> Value {
    let session = window.session();
    let account = session.as_ref().and_then(|session| session.connection.account.as_ref());
    let viewer = window.shown_page().filter(|_| viewer_shown(window)).and_then(|page| crate::viewer::photo_shown(&page, window));
    // The main windows, each with its Preferences where open, which is not the application's own.
    let windows: Vec<Value> = APPLICATION
        .with(|slot| slot.borrow().as_ref().and_then(|weak| weak.upgrade()))
        .map(|application| application.windows())
        .unwrap_or_default()
        .iter()
        .filter_map(|shown| shown.downcast_ref::<Window>())
        .flat_map(|main| {
            let preferences = main.preferences_window().filter(|preferences| preferences.is_visible());
            [Some((main.clone().upcast::<gtk::Window>(), "main")), preferences.map(|preferences| (preferences.upcast(), "settings"))].into_iter().flatten()
        })
        .map(|(shown, kind)| json!({ "kind": kind, "title": shown.title().map(|title| title.to_string()), "width": shown.width(), "height": shown.height(), "active": shown.is_active() }))
        .collect();
    json!({
        "version": verso_core::product::VERSION,
        "build": verso_core::product::BUILD,
        "platform": "linux",
        "signedIn": session.is_some(),
        "server": session.as_ref().map(|session| session.connection.server.clone()),
        "user": account.map(|account| account.name.clone()),
        "section": window.shown_section(),
        "page": page_title(window),
        "pageTag": window.shown_page().and_then(|page| page.tag()).map(|tag| tag.to_string()),
        "viewer": viewer.map(|(id, place)| json!({ "photo": id, "photoFrame": place.as_ref().map(rect) })),
        "selected": window.current_grid().map_or(0, |grid| grid.selected_ids().len()),
        "gridZoomLevel": crate::grid::shared_size_step(),
        "windows": windows,
        "mcpAgents": connected(),
    })
}

async fn navigate(window: &Window, arguments: &Value) -> Answer {
    let page = arguments.get("page").and_then(Value::as_str).unwrap_or_default();
    let id = arguments.get("id").and_then(Value::as_str).unwrap_or_default();
    if window.session().is_none() {
        return failed("Verso is not signed in.");
    }
    const SECTIONS: &[&str] = &["library", "favorites", "videos", "albums", "people", "places", "map", "memories", "tags", "folders", "archive", "trash", "shared-links", "partners", "search"];
    match page {
        "album" | "person" if id.is_empty() => return failed(format!("{page} needs its id, from list_items.")),
        "album" => {
            let name = window.albums().into_iter().find(|album| album.id == id).map(|album| album.name);
            let Some(name) = name else { return failed(format!("No album has the id {id}.")) };
            window.select_section("albums");
            window.open_album(id, &name);
        }
        "person" => {
            let Some(session) = window.session() else { return failed("Verso is not signed in.") };
            let client = session.connection.client.clone();
            let person_id = id.to_owned();
            let found = crate::tasks::runtime().spawn(async move { client.person(&person_id).await.map(|person| person.name).map_err(|error| error.to_string()) });
            let name = match found.await {
                Ok(Ok(name)) => name,
                Ok(Err(message)) => return failed(format!("No person with the id {id}: {message}")),
                Err(_) => return failed("The server did not answer."),
            };
            window.select_section("people");
            window.open_person(id, &name);
        }
        section if SECTIONS.contains(&section) => window.select_section(section),
        _ => return failed(format!("Verso has no page {page}; the tool's description lists them.")),
    }
    settle(800).await;
    Answer::Words(format!("{} shows.", page_title(window)))
}

async fn list_items(window: &Window, arguments: &Value) -> Answer {
    let limit = arguments.get("limit").and_then(Value::as_u64).unwrap_or(50).clamp(1, 500) as usize;
    let offset = arguments.get("offset").and_then(Value::as_u64).unwrap_or(0) as usize;
    if viewer_shown(window) {
        return failed("The viewer shows a photo: close_photo goes back to the page it came from.");
    }
    if let Some(grid) = window.current_grid() {
        let tiles = grid.tiles();
        let items: Vec<Value> = tiles
            .iter()
            .enumerate()
            .skip(offset)
            .take(limit)
            .map(|(index, tile)| json!({ "index": index, "id": tile.id, "taken": tile.taken.format("%Y-%m-%d %H:%M").to_string(), "video": tile.is_video, "favorite": tile.is_favorite }))
            .collect();
        return data(json!({ "page": page_title(window), "kind": "photos", "read": tiles.len(), "total": grid.total(), "items": items, "note": "Photos are read a month at a time as the grid scrolls: read is how many have been read so far. File names are not in the grid." }));
    }
    match window.shown_section().as_str() {
        "albums" if window.shown_page().and_then(|page| page.tag()).is_none_or(|tag| !tag.starts_with("album:")) => {
            let albums = window.albums();
            let items: Vec<Value> = albums.iter().skip(offset).take(limit).map(|album| json!({ "id": album.id, "name": album.name, "items": album.asset_count })).collect();
            data(json!({ "page": page_title(window), "kind": "albums", "total": albums.len(), "items": items }))
        }
        "people" => {
            let Some(session) = window.session() else { return failed("Verso is not signed in.") };
            let client = session.connection.client.clone();
            let found = crate::tasks::runtime().spawn(async move { client.people().await.map_err(|error| error.to_string()) });
            match found.await {
                Ok(Ok(people)) => {
                    let items: Vec<Value> = people.iter().skip(offset).take(limit).map(|person| json!({ "id": person.id, "name": person.name })).collect();
                    data(json!({ "page": page_title(window), "kind": "people", "total": people.len(), "items": items }))
                }
                Ok(Err(message)) => failed(message),
                Err(_) => failed("The server did not answer."),
            }
        }
        _ => failed(format!("{} lists nothing list_items reads: a screenshot shows it.", page_title(window))),
    }
}

async fn open_photo(window: &Window, arguments: &Value) -> Answer {
    if viewer_shown(window) {
        return failed("A photo is open already: close_photo first.");
    }
    let Some(grid) = window.current_grid() else { return failed("The page shown has no photos to open.") };
    let tiles = grid.tiles();
    let id = match (arguments.get("id").and_then(Value::as_str), arguments.get("index").and_then(Value::as_u64)) {
        (Some(id), _) => id.to_owned(),
        (None, Some(index)) => match tiles.get(index as usize) {
            Some(tile) => tile.id.clone(),
            None => return failed(format!("The grid has read {} photos; index {index} is beyond them.", tiles.len())),
        },
        (None, None) => return failed("Give the photo's id or index."),
    };
    if !tiles.iter().any(|tile| tile.id == id) {
        return failed(format!("The grid has not read a photo with the id {id}."));
    }
    grid.bring_into_view(&id);
    settle(300).await;
    let square = grid.tile_picture(&id).and_then(|picture| picture.compute_bounds(window));
    let started = Instant::now();
    if !grid.open_tile(&id) {
        return failed("The photo could not be opened.");
    }
    // The viewer comes once its frame is drawn; its motion takes about half a second.
    while !viewer_shown(window) && started.elapsed() < Duration::from_secs(2) {
        settle(50).await;
    }
    settle(700).await;
    let shown = window.shown_page().filter(|_| viewer_shown(window)).and_then(|page| crate::viewer::photo_shown(&page, window));
    data(json!({
        "opened": shown.as_ref().map(|(id, _)| id.clone()),
        "squareFrame": square.as_ref().map(rect),
        "photoFrame": shown.and_then(|(_, place)| place).as_ref().map(rect),
        "note": "Frames are in the window's points from its top left.",
    }))
}

/// A picture of `shown` as it is drawn now, as a PNG.
fn picture(shown: &gtk::Widget) -> Option<Vec<u8>> {
    let (width, height) = (shown.width(), shown.height());
    if width <= 0 || height <= 0 {
        return None;
    }
    let paintable = gtk::WidgetPaintable::new(Some(shown));
    let snapshot = gtk::Snapshot::new();
    paintable.snapshot(&snapshot, width as f64, height as f64);
    let node = snapshot.to_node()?;
    let renderer = shown.native()?.renderer()?;
    let texture = renderer.render_texture(&node, Some(&gtk::graphene::Rect::new(0.0, 0.0, width as f32, height as f32)));
    Some(texture.save_to_png_bytes().to_vec())
}

/// `verso --mcp`: the stdio server an agent starts. Each line from the agent goes to the window's socket and each line
/// from it back, until either side ends. Where nothing serves, the window is started if AI's switch is on.
pub fn pump() -> glib::ExitCode {
    let path = socket_path();
    let stream = match UnixStream::connect(&path) {
        Ok(stream) => stream,
        Err(_) if !enabled() => {
            eprintln!(
                "Verso's MCP server is off. Turn on Let AI Agents Use Verso in Verso's Preferences, AI, or run: verso-service configure set ai.mcp true"
            );
            return glib::ExitCode::FAILURE;
        }
        // In the Flatpak a window started here would run in this command's sandbox, and end with it.
        Err(_) if verso_core::product::current().sandboxed => {
            eprintln!("Verso is not running: open Verso first, then start this command again.");
            return glib::ExitCode::FAILURE;
        }
        Err(_) => match start_window_and_wait(&path) {
            Some(stream) => stream,
            None => {
                eprintln!("Verso's window did not start serving {} within 15 seconds.", path.display());
                return glib::ExitCode::FAILURE;
            }
        },
    };
    let Ok(mut to_window) = stream.try_clone() else { return glib::ExitCode::FAILURE };
    std::thread::spawn(move || {
        let stdin = std::io::stdin();
        for line in stdin.lock().lines() {
            let Ok(line) = line else { break };
            if writeln!(to_window, "{line}").is_err() {
                break;
            }
        }
        // The agent is done: the window sees the end and closes its side.
        let _ = to_window.shutdown(std::net::Shutdown::Write);
    });
    let mut stdout = std::io::stdout();
    for line in BufReader::new(stream).lines() {
        let Ok(line) = line else { break };
        if writeln!(stdout, "{line}").and_then(|_| stdout.flush()).is_err() {
            break;
        }
    }
    glib::ExitCode::SUCCESS
}

/// Starts Verso's window, apart from this process, and waits for its socket.
fn start_window_and_wait(path: &std::path::Path) -> Option<UnixStream> {
    let program = std::env::var_os("APPIMAGE").map(PathBuf::from).or_else(|| std::env::current_exe().ok())?;
    let mut command = std::process::Command::new(program);
    command.stdin(std::process::Stdio::null()).stdout(std::process::Stdio::null()).stderr(std::process::Stdio::null());
    {
        use std::os::unix::process::CommandExt;
        // A process group of its own, so it stays when the agent's ends.
        command.process_group(0);
    }
    command.spawn().ok()?;
    let started = Instant::now();
    while started.elapsed() < Duration::from_secs(15) {
        if let Ok(stream) = UnixStream::connect(path) {
            return Some(stream);
        }
        std::thread::sleep(Duration::from_millis(200));
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_agent_changes_no_setting_of_the_ai_page_nor_how_verso_signs_in() {
        for key in ["ai.mcp", "ai.pictures", "ai.settings", "server.url", "credential.file", "mount.enabled"] {
            assert!(!changeable(key), "{key}");
        }
        assert!(changeable("grid.tags") && changeable("smart_albums.enabled"));
        assert!(!changeable("no.such.key"));
        assert_eq!(preferences_page("immich-features"), Some("features"));
        assert_eq!(preferences_page("other-apps"), Some("crosslink"));
        assert_eq!(preferences_page("elsewhere"), None);
    }
}
