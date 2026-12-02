//! Administration, for the server's admins: the server and its storage, what each user keeps, the job queues
//! (run, pause, resume), external libraries (scan), and the users. Changing users and the server's settings stays in
//! Immich's web app, which the page links to.

use std::rc::Rc;
use std::time::Duration;

use adw::prelude::*;
use gtk::{gio, glib};
use immich_api::{QueueCommand, QueueName};
use verso_desktop::text;
use verso_core::links::server_address;
use verso_linux::i18n::{tr, tr_n};

use crate::window::Window;

/// A queue's name as people read it: `thumbnailGeneration` as "Thumbnail Generation".
fn queue_title(name: &QueueName) -> String {
    let raw = name.as_str();
    let mut title = String::new();
    for (index, character) in raw.chars().enumerate() {
        if index == 0 {
            title.extend(character.to_uppercase());
        } else if character.is_uppercase() {
            title.push(' ');
            title.push(character);
        } else {
            title.push(character);
        }
    }
    title
}

/// Photos, videos and the space they take, as "1234 photos, 56 videos, 12 GB": each a whole text, joined by commas that
/// carry no grammar.
fn library_line(photos: u64, videos: u64, size: u64) -> String {
    [
        // Translators: A count of photos, on the Administration page of Preferences: in the server's library, or a
        // user's. {count} is the number, as 1234.
        tr_n("{count} photo", "{count} photos", photos).replace("{count}", &photos.to_string()),
        // Translators: A count of videos, on the Administration page of Preferences: in the server's library, or a
        // user's. {count} is the number, as 56.
        tr_n("{count} video", "{count} videos", videos).replace("{count}", &videos.to_string()),
        text::size(size),
    ]
    .join(", ")
}

/// Administration, a page of Preferences for the server's admins.
pub fn admin_preferences(window: &Window) -> adw::PreferencesPage {
    let preferences = adw::PreferencesPage::new();
    let Some(session) = window.session() else { return preferences };
    if !session.connection.is_admin() {
        return preferences;
    }
    // Translators: At the top of the Administration page of Preferences: users and the server's settings are changed in
    // Immich's own app in the web browser, not here.
    let web_group = adw::PreferencesGroup::builder().description(tr("Changing users and the server's settings stays in Immich's web app.")).build();
    // Translators: A button on the Administration page of Preferences that opens the administration pages of Immich's
    // web app in the browser.
    let web = adw::ButtonRow::builder().title(tr("Open Administration in Immich")).end_icon_name("adw-external-link-symbolic").build();
    let weak_window = window.downgrade();
    web.connect_activated(move |_| {
        let Some(window) = weak_window.upgrade() else { return };
        let Some(session) = window.session() else { return };
        gtk::UriLauncher::new(&format!("{}/admin", server_address(&session.connection.server))).launch(Some(&window), gio::Cancellable::NONE, |_| {});
    });
    web_group.add(&web);
    preferences.add(&web_group);

    let server = adw::PreferencesGroup::builder().title(tr("Server")).build();
    // Translators: A heading on the Administration page of Preferences, over each user's photos, videos and the space
    // they take on the server.
    let usage = adw::PreferencesGroup::builder().title(tr("Use by User")).build();
    let jobs = adw::PreferencesGroup::builder()
        // Translators: A heading on the Administration page of Preferences, over the server's queues of background
        // work (making thumbnails, finding faces and so on), each with Run and Pause buttons.
        .title(tr("Jobs"))
        // Translators: The line under the heading Jobs on the Administration page of Preferences. Run and Pause are the
        // buttons beside each queue.
        .description(tr("Immich's background work. Run starts a queue on what is missing; Pause holds it."))
        .build();
    // Translators: A heading on the Administration page of Preferences, over the server's external libraries (folders
    // on the server that Immich reads photos from), each with a Scan button.
    let libraries = adw::PreferencesGroup::builder().title(tr("External Libraries")).build();
    // Translators: A heading on the Administration page of Preferences, over the server's users.
    let users = adw::PreferencesGroup::builder().title(tr("Users")).build();
    for group in [&server, &usage, &jobs, &libraries, &users] {
        preferences.add(group);
    }

    // The server, its storage and use, the users and the libraries: read once.
    let client = session.connection.client.clone();
    let (weak_server, weak_usage, weak_libraries, weak_users, weak_window) = (server.downgrade(), usage.downgrade(), libraries.downgrade(), users.downgrade(), window.downgrade());
    crate::tasks::run(
        async move {
            let about = client.server_about().await.ok();
            let storage = client.server_storage().await.ok();
            let statistics = client.server_statistics().await.ok();
            let libraries = client.libraries().await.unwrap_or_default();
            let users = client.admin_users(false).await.unwrap_or_default();
            (about, storage, statistics, libraries, users)
        },
        move |(about, storage, statistics, libraries, users)| {
            let (Some(server), Some(usage), Some(library_group), Some(user_group)) = (weak_server.upgrade(), weak_usage.upgrade(), weak_libraries.upgrade(), weak_users.upgrade()) else { return };
            let row = |title: &str, value: &str| adw::ActionRow::builder().title(glib::markup_escape_text(title)).subtitle(glib::markup_escape_text(value)).css_classes(["property"]).build();
            if let Some(about) = about {
                server.add(&row(tr("Immich"), &about.version));
            }
            if let Some(storage) = storage {
                // Translators: Under Storage on the Administration page of Preferences: the space used on the server's disk.
                // {used} and {size} are sizes, as "1.2 TB" and "4 TB"; {percent} the share used, as 30.
                let used = tr("{used} of {size} used ({percent} %)")
                    .replace("{used}", &text::size(storage.disk_use))
                    .replace("{size}", &text::size(storage.disk_size))
                    .replace("{percent}", &format!("{:.0}", storage.disk_usage_percentage));
                server.add(&row(tr("Storage"), &used));
            }
            if let Some(statistics) = &statistics {
                // Translators: Library: a row on the Administration page of Preferences over how many photos and videos
                // the server holds and the space they take; also the gallery's page of every photo, its sidebar entry
                // and title.
                server.add(&row(tr("Library"), &library_line(statistics.photos, statistics.videos, statistics.usage)));
                for user in &statistics.usage_by_user {
                    let mut line = library_line(user.photos, user.videos, user.usage);
                    if let Some(quota) = user.quota_size_in_bytes.filter(|quota| *quota > 0) {
                        // Translators: After a user's photos, videos and space used on the Administration page of
                        // Preferences: the most space the user may take. {size} is a size, as "100 GB".
                        line.push_str(&format!(" · {}", tr("quota {size}").replace("{size}", &text::size(quota))));
                    }
                    usage.add(&row(&user.user_name, &line));
                }
            }
            usage.set_visible(statistics.is_some_and(|statistics| !statistics.usage_by_user.is_empty()));
            library_group.set_visible(!libraries.is_empty());
            for library in libraries {
                let line = format!("{} · {}", text::items(library.asset_count), library.import_paths.join(", "));
                let library_row = row(&library.name, &line);
                // Translators: A button beside an external library on the Administration page of Preferences: the server
                // looks through the library's folders for new and changed files.
                let scan = gtk::Button::builder().label(tr("Scan")).valign(gtk::Align::Center).build();
                let (weak_window, id) = (weak_window.clone(), library.id.clone());
                scan.connect_clicked(move |_| {
                    let Some(window) = weak_window.upgrade() else { return };
                    let Some(session) = window.session() else { return };
                    let (client, id, shown) = (session.connection.client.clone(), id.clone(), window.clone());
                    crate::tasks::run(async move { client.scan_library(&id).await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| {
                        // Translators: A brief message after Scan was pressed for an external library: the server has
                        // started looking through it.
                        shown.toast(outcome.map(|()| verso_desktop::errors::Failure::from(tr("Scanning the library"))).unwrap_or_else(|message| message));
                    });
                });
                library_row.add_suffix(&scan);
                library_group.add(&library_row);
            }
            for user in users {
                let mut line = user.email.clone();
                if user.is_admin {
                    // Translators: After a user's email address on the Administration page of Preferences: the user is
                    // one of the server's administrators.
                    line.push_str(&format!(" · {}", tr("Admin")));
                }
                user_group.add(&row(&user.name, &line));
            }
        },
    );

    // The queues, read again every few seconds while the page is on screen.
    let queue_rows: Rc<std::cell::RefCell<Vec<gtk::Widget>>> = Rc::default();
    let refresh: Rc<dyn Fn()> = {
        let (weak_jobs, weak_window, rows) = (jobs.downgrade(), window.downgrade(), queue_rows.clone());
        Rc::new(move || {
            let Some(window) = weak_window.upgrade() else { return };
            let Some(session) = window.session() else { return };
            let client = session.connection.client.clone();
            let (weak_jobs, weak_window, rows) = (weak_jobs.clone(), weak_window.clone(), rows.clone());
            crate::tasks::run(async move { client.queues().await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| {
                let Some(jobs) = weak_jobs.upgrade() else { return };
                for row in rows.borrow_mut().drain(..) {
                    jobs.remove(&row);
                }
                let Ok(queues) = outcome else { return };
                for queue in queues {
                    let statistics = &queue.statistics;
                    // Each count a whole text, joined by commas that carry no grammar.
                    let mut counts = vec![
                        // Translators: Under a queue of background work on the Administration page of Preferences: how
                        // many of its tasks are running now. {count} is the number, as 2.
                        tr_n("{count} running", "{count} running", statistics.active).replace("{count}", &statistics.active.to_string()),
                        // Translators: Under a queue of background work on the Administration page of Preferences: how
                        // many of its tasks wait their turn. {count} is the number, as 120.
                        tr_n("{count} waiting", "{count} waiting", statistics.waiting).replace("{count}", &statistics.waiting.to_string()),
                    ];
                    if statistics.failed > 0 {
                        // Translators: Under a queue of background work on the Administration page of Preferences: how
                        // many of its tasks failed. {count} is the number, as 3.
                        counts.push(tr_n("{count} failed", "{count} failed", statistics.failed).replace("{count}", &statistics.failed.to_string()));
                    }
                    let mut line = counts.join(", ");
                    if queue.is_paused {
                        // Translators: After the counts under a queue of background work on the Administration page of
                        // Preferences: the queue is paused. In lower case, as it follows other words.
                        line.push_str(&format!(" · {}", tr("paused")));
                    }
                    let row = adw::ActionRow::builder().title(queue_title(&queue.name)).subtitle(line).build();
                    let command = |label: &str, command: QueueCommand| {
                        let button = gtk::Button::builder().label(label).valign(gtk::Align::Center).css_classes(["flat"]).build();
                        let (weak_window, name) = (weak_window.clone(), queue.name.clone());
                        button.connect_clicked(move |_| {
                            let Some(window) = weak_window.upgrade() else { return };
                            let Some(session) = window.session() else { return };
                            let (client, name, command, shown) = (session.connection.client.clone(), name.clone(), command.clone(), window.clone());
                            crate::tasks::run(async move { client.command_queue(&name, &command, false).await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| {
                                if let Err(message) = outcome {
                                    shown.toast(&message);
                                }
                            });
                        });
                        button
                    };
                    // Translators: A button beside a queue of background work on the Administration page of Preferences:
                    // start the queue's work on what is missing.
                    row.add_suffix(&command(tr("Run"), QueueCommand::Start));
                    row.add_suffix(&if queue.is_paused {
                        // Translators: A button beside a paused queue of background work on the Administration page of
                        // Preferences: go on with its work.
                        command(tr("Resume"), QueueCommand::Resume)
                    } else {
                        // Translators: Pause: a button beside a queue of background work on the Administration page of
                        // Preferences that holds its work; also the tooltip of the button that pauses a slideshow or
                        // memories.
                        command(tr("Pause"), QueueCommand::Pause)
                    });
                    jobs.add(&row);
                    rows.borrow_mut().push(row.upcast());
                }
            });
        })
    };
    refresh();
    let (weak_page, again) = (preferences.downgrade(), refresh.clone());
    glib::timeout_add_local(Duration::from_secs(5), move || {
        let Some(page) = weak_page.upgrade() else { return glib::ControlFlow::Break };
        if page.is_mapped() {
            again();
        }
        glib::ControlFlow::Continue
    });
    preferences
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn queues_read_as_words() {
        assert_eq!(queue_title(&QueueName::ThumbnailGeneration), "Thumbnail Generation");
        assert_eq!(queue_title(&QueueName::Ocr), "Ocr");
    }
}
