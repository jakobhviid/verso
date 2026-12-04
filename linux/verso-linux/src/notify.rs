//! Desktop notifications, for what the user cannot otherwise see (ARCHITECTURE.md, "GNOME integration"): a refused
//! or failed upload, a long upload, the mount stopping on a locked keyring, and a state that waits on the person where
//! no tray shows the top bar icon.
//!
//! Sent over the session bus to `org.freedesktop.Notifications`, which GNOME, KDE and most desktops provide. Without
//! a session bus or a notification service the message is only logged, so a headless daemon behaves the same.

use std::collections::HashMap;
use std::sync::Mutex;
use std::time::{Duration, Instant};

/// The name notifications appear under.
fn app_name() -> &'static str {
    verso_core::product::current().name
}
/// Our own symbolic icon, which the package installs (ARCHITECTURE.md, "The icon"), the product's
/// (`verso_core::product`). Never the Immich logo (AGENTS.md, "Hard rules").
fn icon() -> String {
    verso_core::product::current().symbolic_icon()
}

/// The app's own icon, in colour, of the design chosen (`app.icon`): the picture GNOME shows beside the text, as it
/// draws every header icon in one colour (GNOME 50).
fn app_icon() -> String {
    crate::app_icon::shown(&crate::paths::Paths::from_environment())
}

/// How long one kind of notification stays quiet after it was shown, so a folder of refused files gives one
/// notification, not one per file.
const QUIET_PERIOD: Duration = Duration::from_secs(20);

/// Show a notification unless one of the same `kind` was shown within the quiet period.
pub async fn notify_once_in_a_while(kind: &str, summary: &str, body: &str) {
    static LAST_SHOWN: Mutex<Option<HashMap<String, Instant>>> = Mutex::new(None);
    {
        let mut last_shown = LAST_SHOWN.lock().expect("notification lock");
        let shown = last_shown.get_or_insert_with(HashMap::new);
        let now = Instant::now();
        if shown.get(kind).is_some_and(|at| now.duration_since(*at) < QUIET_PERIOD) {
            return;
        }
        shown.insert(kind.to_owned(), now);
    }
    notify_in_background(summary.to_owned(), body.to_owned());
}

/// How long a notification may take to send: a stalled notification service must never hold anything up.
const SEND_LIMIT: Duration = Duration::from_secs(3);

/// Show a notification, waiting at most a few seconds. Failures are logged, never raised: a notification is a
/// courtesy, not part of an operation.
pub async fn notify(summary: &str, body: &str) {
    match tokio::time::timeout(SEND_LIMIT, send(summary, body)).await {
        Ok(Ok(())) => {}
        Ok(Err(error)) => log::debug!("no desktop notification ({error}): {summary}: {body}"),
        Err(_) => log::debug!("no desktop notification (timed out): {summary}: {body}"),
    }
}

/// Whether this outage's "cannot open" notification was shown: one per outage, not one per file.
static OFFLINE_READ_TOLD: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// A program could not read `name` because the server cannot be reached: say so once per outage, naming the first
/// file, where the program itself shows only "Input/output error". Files read before still open from the cache.
pub fn offline_read(name: &str) {
    if OFFLINE_READ_TOLD.swap(true, std::sync::atomic::Ordering::Relaxed) {
        return;
    }
    notify_in_background(
        offline_read_summary(name),
        // Translators: The body of a desktop notification when a program could not open a file on Verso Drive because
        // the Immich server cannot be reached; files opened before are kept on this computer.
        crate::i18n::tr("The Immich server is not reachable, so it cannot be downloaded now. What you opened before still opens.").to_owned(),
    );
}

/// The drive's name and the file, for [`offline_read`].
fn offline_read_summary(name: &str) -> String {
    // Translators: The heading of a desktop notification when a program could not open a file on the drive while the
    // Immich server cannot be reached. {drive} is the drive's name, Verso Drive; {name} the file's, as IMG_1234.jpg.
    crate::i18n::tr("{drive} cannot open “{name}”")
        .replace("{drive}", crate::i18n::tr("Verso Drive"))
        .replace("{name}", name)
}

/// The server answers again: the next outage's first failed read is told again.
pub fn reachable_again() {
    OFFLINE_READ_TOLD.store(false, std::sync::atomic::Ordering::Relaxed);
}

/// Show a notification from a task of its own, so the caller (a file's close, the change poll) never waits on it.
pub fn notify_in_background(summary: String, body: String) {
    tokio::spawn(async move { notify(&summary, &body).await });
}

async fn send(summary: &str, body: &str) -> zbus::Result<()> {
    let connection = zbus::Connection::session().await?;
    show(&connection, summary, body, &[], -1, false).await?;
    Ok(())
}

/// Show a notification on `connection`, with `actions` as buttons (key and label), and return its id. `expire` is in
/// milliseconds: -1 for the desktop's default, 0 for never. An `urgent` one stays on screen until it is answered or
/// dismissed, where a normal one slides into the desktop's list, or never shows while another is up (GNOME 50).
async fn show(
    connection: &zbus::Connection,
    summary: &str,
    body: &str,
    actions: &[(&str, &str)],
    expire: i32,
    urgent: bool,
) -> zbus::Result<u32> {
    // GNOME drops a notification whose `desktop-entry` names an app it did not come from, and the daemon is not the
    // app, so it carries our symbolic icon and no entry, and the app's icon in colour as its picture (`image-path`
    // takes an icon's name or a file's path), so it is known as the app's.
    let icon = icon();
    let mut hints: HashMap<&str, zbus::zvariant::Value<'_>> = HashMap::from([("image-path", app_icon().into())]);
    if urgent {
        /// The specification's "critical" urgency.
        const CRITICAL: u8 = 2;
        hints.insert("urgency", CRITICAL.into());
    }
    let actions: Vec<&str> = actions.iter().flat_map(|(key, label)| [*key, *label]).collect();
    let reply = connection
        .call_method(
            Some("org.freedesktop.Notifications"),
            "/org/freedesktop/Notifications",
            Some("org.freedesktop.Notifications"),
            "Notify",
            &(app_name(), 0u32, icon, summary, body, actions, hints, expire),
        )
        .await?;
    reply.body().deserialize::<u32>()
}

/// Whether the desktop's notifications can carry buttons (GNOME's and Plasma's can).
pub async fn has_buttons(connection: &zbus::Connection) -> bool {
    let capabilities = async {
        let reply = connection
            .call_method(
                Some("org.freedesktop.Notifications"),
                "/org/freedesktop/Notifications",
                Some("org.freedesktop.Notifications"),
                "GetCapabilities",
                &(),
            )
            .await?;
        reply.body().deserialize::<Vec<String>>()
    };
    match tokio::time::timeout(SEND_LIMIT, capabilities).await {
        Ok(Ok(capabilities)) => capabilities.iter().any(|capability| capability == "actions"),
        _ => false,
    }
}

/// Ask a question with buttons on `connection`, which is where the desktop sends the answer (`ActionInvoked`), and
/// return the notification's id. It is urgent, so it stays on screen until answered or dismissed: a question in the
/// desktop's list was easy to miss (GNOME 50 put it there at once while another notification was up).
pub async fn ask(connection: &zbus::Connection, summary: &str, body: &str, buttons: &[(&str, &str)]) -> Option<u32> {
    match tokio::time::timeout(SEND_LIMIT, show(connection, summary, body, buttons, 0, true)).await {
        Ok(Ok(id)) => Some(id),
        Ok(Err(error)) => {
            log::info!("could not ask ({error}): {summary}");
            None
        }
        Err(_) => None,
    }
}

/// Close a notification shown earlier: a question a restarted daemon asks again.
pub async fn close(connection: &zbus::Connection, id: u32) {
    let body = (id,);
    let closing = connection.call_method(
        Some("org.freedesktop.Notifications"),
        "/org/freedesktop/Notifications",
        Some("org.freedesktop.Notifications"),
        "CloseNotification",
        &body,
    );
    if let Ok(Err(error)) = tokio::time::timeout(SEND_LIMIT, closing).await {
        log::debug!("could not close notification {id}: {error}");
    }
}

/// What became of a question: a button pressed (its key), or dismissed (`None`).
pub type Answer = (u32, Option<String>);

/// Pass on the answers to questions asked on `connection` until it closes: a button pressed, or a notification the
/// user dismissed. One that only expired, or was replaced, is no answer.
pub async fn answers(connection: zbus::Connection, sender: tokio::sync::mpsc::UnboundedSender<Answer>) {
    use futures_util::StreamExt;
    let rule = zbus::MatchRule::builder()
        .msg_type(zbus::message::Type::Signal)
        .interface("org.freedesktop.Notifications")
        .and_then(|rule| rule.path("/org/freedesktop/Notifications"))
        .map(|rule| rule.build());
    let stream = match rule {
        Ok(rule) => zbus::MessageStream::for_match_rule(rule, &connection, None).await,
        Err(error) => Err(error),
    };
    let mut stream = match stream {
        Ok(stream) => stream,
        Err(error) => {
            log::info!("cannot hear answers to notifications: {error}");
            return;
        }
    };
    /// `NotificationClosed`'s reason when the user dismissed it.
    const DISMISSED: u32 = 2;
    while let Some(Ok(message)) = stream.next().await {
        let header = message.header();
        let answer = match header.member().map(|member| member.as_str()) {
            Some("ActionInvoked") => message.body().deserialize::<(u32, String)>().ok().map(|(id, key)| (id, Some(key))),
            Some("NotificationClosed") => match message.body().deserialize::<(u32, u32)>() {
                Ok((id, DISMISSED)) => Some((id, None)),
                _ => None,
            },
            _ => None,
        };
        if let Some(answer) = answer {
            if sender.send(answer).is_err() {
                return;
            }
        }
    }
}
