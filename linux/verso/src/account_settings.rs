//! The account in Preferences, as the Mac gallery's Settings: the profile (picture and name) and storage used, Change
//! Password, and a Features page with the account's preferences in Immich (`account_preferences`), each saved as it
//! changes, and its Apprise notifications where the server sends them (Immich v4).

use std::cell::RefCell;
use std::rc::Rc;

use adw::prelude::*;
use gtk::{gdk, gio, glib};
use immich_api::{AccountChanges, AppriseTags};
use verso_desktop::account_preferences::{self, Control, GIBIBYTE};
use verso_desktop::text;
use verso_linux::i18n::tr;
use serde_json::Value;

use crate::window::Window;

/// The profile: the picture (Choose Picture, Remove), the name, and the storage used.
pub fn profile_group(window: &Window) -> adw::PreferencesGroup {
    // Translators: A heading on the Account page of Preferences, over the account's picture, name and storage used.
    let group = adw::PreferencesGroup::builder().title(tr("Profile")).build();
    let Some(session) = window.session() else { return group };
    let Some(account) = session.connection.account.clone() else { return group };
    let avatar = adw::Avatar::new(64, Some(&account.name), true);
    // Translators: A button beside the account's profile picture in Preferences; it opens a file chooser.
    let choose = gtk::Button::builder().label(tr("Choose Picture…")).valign(gtk::Align::Center).build();
    // Translators: A button beside the account's profile picture in Preferences that removes the picture.
    let remove = gtk::Button::builder().label(tr("Remove")).valign(gtk::Align::Center).css_classes(["flat"]).build();
    let picture_row = adw::ActionRow::builder().title(tr("Picture")).build();
    picture_row.add_prefix(&avatar);
    picture_row.add_suffix(&choose);
    picture_row.add_suffix(&remove);
    group.add(&picture_row);
    let name = adw::EntryRow::builder().title(tr("Name")).text(&account.name).show_apply_button(true).build();
    group.add(&name);
    let storage = adw::ActionRow::builder().title(tr("Storage")).css_classes(["property"]).build();
    group.add(&storage);
    // The picture and the storage, read now.
    let client = session.connection.client.clone();
    let (user_id, weak_avatar, weak_storage, weak_remove) = (account.id.clone(), avatar.downgrade(), storage.downgrade(), remove.downgrade());
    crate::tasks::run(
        async move {
            let me = client.me().await.ok();
            let picture = client.profile_image(&user_id).await.ok().map(|media| media.bytes.to_vec());
            (me, picture)
        },
        move |(me, picture)| {
            if let (Some(avatar), Some(bytes)) = (weak_avatar.upgrade(), picture.as_ref()) {
                if let Ok(texture) = gdk::Texture::from_bytes(&glib::Bytes::from(bytes)) {
                    avatar.set_custom_image(Some(&texture));
                }
            }
            if let Some(remove) = weak_remove.upgrade() {
                remove.set_visible(picture.is_some());
            }
            if let (Some(storage), Some(me)) = (weak_storage.upgrade(), me) {
                let used = me.quota_usage_in_bytes.map(text::size);
                let subtitle = match (used, me.quota_size_in_bytes.filter(|quota| *quota > 0)) {
                    // Translators: Under Storage in the account's profile in Preferences: the space the account's photos
                    // take on the server, of its quota. {used} and {quota} are sizes, as "12 GB" and "100 GB".
                    (Some(used), Some(quota)) => tr("{used} of {quota}").replace("{used}", &used).replace("{quota}", &text::size(quota)),
                    // Translators: Under Storage in the account's profile in Preferences, for an account without a
                    // quota: the space its photos take on the server. {used} is a size, as "12 GB".
                    (Some(used), None) => tr("{used} used").replace("{used}", &used),
                    // Translators: Under Storage in the account's profile in Preferences, when the server does not say
                    // how much space the account uses.
                    (None, _) => tr("Not known").to_owned(),
                };
                storage.set_subtitle(&subtitle);
            }
        },
    );
    let weak_window = window.downgrade();
    name.connect_apply(move |row| {
        let Some(window) = weak_window.upgrade() else { return };
        let Some(session) = window.session() else { return };
        let chosen = row.text().trim().to_owned();
        if chosen.is_empty() {
            return;
        }
        let changes = AccountChanges { name: Some(chosen), ..AccountChanges::default() };
        let (client, shown) = (session.connection.client.clone(), window.clone());
        crate::tasks::run(async move { client.update_me(&changes).await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| match outcome {
            Ok(_) => {
                // Translators: A brief message after the account's name was changed in Preferences.
                shown.toast(tr("Name saved"));
                shown.fill_account_footer();
            }
            Err(message) => shown.toast(&message),
        });
    });
    let (weak_window, weak_avatar, weak_remove) = (window.downgrade(), avatar.downgrade(), remove.downgrade());
    choose.connect_clicked(move |_| {
        let Some(window) = weak_window.upgrade() else { return };
        let filter = gtk::FileFilter::new();
        // Translators: Pictures: the name of the file chooser's filter for picture files, when choosing a profile
        // picture; also the Pictures folder in the sidebar of a drawn picture of Files on the welcome pages, named as
        // Files names it.
        filter.set_name(Some(tr("Pictures")));
        filter.add_mime_type("image/jpeg");
        filter.add_mime_type("image/png");
        filter.add_mime_type("image/webp");
        let filters = gio::ListStore::new::<gtk::FileFilter>();
        filters.append(&filter);
        // Translators: The title of the file chooser that picks the account's profile picture, from Preferences.
        let dialog = gtk::FileDialog::builder().title(tr("Choose a Profile Picture")).filters(&filters).build();
        let (weak_window, weak_avatar, weak_remove) = (window.downgrade(), weak_avatar.clone(), weak_remove.clone());
        dialog.open(Some(&window), gio::Cancellable::NONE, move |chosen| {
            let Some(path) = chosen.ok().and_then(|file| file.path()) else { return };
            let Some(window) = weak_window.upgrade() else { return };
            let Some(session) = window.session() else { return };
            let name = path.file_name().map(|name| name.to_string_lossy().into_owned()).unwrap_or_else(|| "picture".to_owned());
            let mime = match path.extension().map(|extension| extension.to_string_lossy().to_lowercase()).as_deref() {
                Some("png") => "image/png",
                Some("webp") => "image/webp",
                _ => "image/jpeg",
            };
            let (client, shown, weak_avatar, weak_remove) = (session.connection.client.clone(), window.clone(), weak_avatar.clone(), weak_remove.clone());
            crate::tasks::run(
                async move {
                    let bytes = tokio::fs::read(&path).await.map_err(|error| error.to_string())?;
                    client.set_profile_image(bytes.clone().into(), &name, mime).await.map_err(|error| verso_desktop::errors::said(&error))?;
                    Ok::<_, verso_desktop::errors::Failure>(bytes)
                },
                move |outcome| match outcome {
                    Ok(bytes) => {
                        if let (Some(avatar), Ok(texture)) = (weak_avatar.upgrade(), gdk::Texture::from_bytes(&glib::Bytes::from_owned(bytes))) {
                            avatar.set_custom_image(Some(&texture));
                        }
                        if let Some(remove) = weak_remove.upgrade() {
                            remove.set_visible(true);
                        }
                        // Translators: A brief message after the account's profile picture was changed in Preferences.
                        shown.toast(tr("Picture changed"));
                        shown.fill_account_footer();
                    }
                    Err(message) => shown.toast(&message),
                },
            );
        });
    });
    let (weak_window, weak_avatar) = (window.downgrade(), avatar.downgrade());
    remove.connect_clicked(move |button| {
        let Some(window) = weak_window.upgrade() else { return };
        let Some(session) = window.session() else { return };
        let (client, shown, weak_avatar, weak_button) = (session.connection.client.clone(), window.clone(), weak_avatar.clone(), button.downgrade());
        crate::tasks::run(async move { client.delete_profile_image().await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| match outcome {
            Ok(()) => {
                if let Some(avatar) = weak_avatar.upgrade() {
                    avatar.set_custom_image(gdk::Paintable::NONE);
                }
                if let Some(button) = weak_button.upgrade() {
                    button.set_visible(false);
                }
                shown.fill_account_footer();
            }
            Err(message) => shown.toast(&message),
        });
    });
    group
}

/// Change Password, for an account that has one (single sign-on alone has none).
pub fn password_group(window: &Window) -> adw::PreferencesGroup {
    // Translators: A heading on the Account page of Preferences, over the button that changes the account's password.
    let group = adw::PreferencesGroup::builder().title(tr("Password")).visible(false).build();
    // Translators: A button on the Account page of Preferences; it opens a dialog to change the account's password.
    let change = adw::ButtonRow::builder().title(tr("Change Password…")).build();
    group.add(&change);
    let Some(session) = window.session() else { return group };
    let (client, weak_group) = (session.connection.client.clone(), group.downgrade());
    crate::tasks::run(async move { client.auth_status().await.map(|status| status.password).unwrap_or(false) }, move |has_password| {
        if let Some(group) = weak_group.upgrade() {
            group.set_visible(has_password);
        }
    });
    let weak_window = window.downgrade();
    change.connect_activated(move |_| {
        if let Some(window) = weak_window.upgrade() {
            change_password(&window);
        }
    });
    group
}

fn change_password(window: &Window) {
    // Translators: A field of the dialog Change Password, for the account's password as it is now.
    let current = adw::PasswordEntryRow::builder().title(tr("Current Password")).build();
    // Translators: A field of the dialog Change Password, for the password to change to.
    let new = adw::PasswordEntryRow::builder().title(tr("New Password")).build();
    // Translators: A field of the dialog Change Password, for the new password typed again.
    let confirm = adw::PasswordEntryRow::builder().title(tr("Confirm New Password")).activates_default(true).build();
    // Translators: A switch in the dialog Change Password: also sign out every other device signed in to the account.
    let others = adw::SwitchRow::builder().title(tr("Sign Out Other Devices")).build();
    let list = gtk::ListBox::builder().selection_mode(gtk::SelectionMode::None).css_classes(["boxed-list"]).build();
    for row in [current.upcast_ref::<gtk::Widget>(), new.upcast_ref(), confirm.upcast_ref(), others.upcast_ref()] {
        list.append(row);
    }
    let dialog = adw::AlertDialog::new(
        // Translators: Change Password: the title of the dialog that changes the account's password, from Preferences,
        // and its button that changes it.
        Some(tr("Change Password")),
        // Translators: The text of the dialog Change Password: the new password's least length.
        Some(tr("Use at least 8 characters.")),
    );
    dialog.set_extra_child(Some(&list));
    dialog.add_responses(&[
        // Translators: Cancel: the button that closes a dialog or stops an action without doing anything, in every
        // dialog that asks (change the password, save, confirm, crop, choose photos and more).
        ("cancel", tr("Cancel")),
        ("change", tr("Change Password")),
    ]);
    dialog.set_response_appearance("change", adw::ResponseAppearance::Suggested);
    dialog.set_default_response(Some("change"));
    dialog.set_close_response("cancel");
    dialog.set_response_enabled("change", false);
    let check = {
        let (weak_dialog, current, new, confirm) = (dialog.downgrade(), current.downgrade(), new.downgrade(), confirm.downgrade());
        move || {
            let (Some(dialog), Some(current), Some(new), Some(confirm)) = (weak_dialog.upgrade(), current.upgrade(), new.upgrade(), confirm.upgrade()) else { return };
            dialog.set_response_enabled("change", !current.text().is_empty() && new.text().chars().count() >= 8 && new.text() == confirm.text());
        }
    };
    for row in [&current, &new, &confirm] {
        let check = check.clone();
        row.connect_changed(move |_| check());
    }
    let weak_window = window.downgrade();
    dialog.connect_response(Some("change"), move |_, _| {
        let Some(window) = weak_window.upgrade() else { return };
        let Some(session) = window.session() else { return };
        let (old, chosen, sign_out) = (current.text().to_string(), new.text().to_string(), others.is_active());
        let (client, shown) = (session.connection.client.clone(), window.clone());
        crate::tasks::run(async move { client.change_password(&old, &chosen, sign_out).await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| match outcome {
            // Translators: A brief message after the account's password was changed in Preferences.
            Ok(_) => shown.toast(tr("Password changed")),
            Err(message) => shown.toast(&message),
        });
    });
    dialog.present(Some(window));
}

/// Features: the account's preferences in Immich, saved as each changes.
pub fn features_page(window: &Window) -> adw::PreferencesPage {
    let page = adw::PreferencesPage::builder().title(tr("Immich Features")).icon_name("application-x-addon-symbolic").name("features").build();
    // Translators: At the top of the Immich Features page of Preferences: these settings are kept in the account on the
    // Immich server, so they apply in every app that uses the account.
    let note = adw::PreferencesGroup::builder().description(tr("Your account's settings in Immich, for every app that uses it.")).build();
    page.add(&note);
    let Some(session) = window.session() else { return page };
    let client = session.connection.client.clone();
    let (weak_window, weak_page) = (window.downgrade(), page.downgrade());
    let gather = async move {
        let raw = client.preferences().await?.raw;
        // Apprise shows where the account has its settings (Immich v4) and the admin turned it on, as in the web app.
        let apprise = if raw.get("appriseNotifications").is_some() && client.apprise_available().await.unwrap_or(false) {
            Some(client.apprise_tags().await.unwrap_or_default())
        } else {
            None
        };
        Ok::<_, immich_api::ApiError>((raw, apprise))
    };
    crate::tasks::run(async move { gather.await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| {
        let (Some(window), Some(page)) = (weak_window.upgrade(), weak_page.upgrade()) else { return };
        let (raw, apprise) = match outcome {
            Ok(found) => found,
            Err(message) => return window.toast(&message),
        };
        for (group, rows) in account_preferences::shown(&raw) {
            let shown = adw::PreferencesGroup::builder().title(tr(group.title)).build();
            for row in rows {
                if let Some(widget) = preference_row(&window, row, account_preferences::value(&raw, row.path)) {
                    shown.add(&widget);
                }
            }
            page.add(&shown);
            if let (Some(tags), true) = (&apprise, group.rows.first().is_some_and(|row| row.path[0] == "emailNotifications")) {
                page.add(&apprise_group(&window, &raw, tags));
            }
        }
    });
    page
}

const APPRISE_ENABLED: &[&str] = &["appriseNotifications", "enabled"];
const APPRISE_INVITE: &[&str] = &["appriseNotifications", "albumInvite"];
const APPRISE_UPDATE: &[&str] = &["appriseNotifications", "albumUpdate"];
const APPRISE_SERVER: &[&str] = &["appriseNotifications", "useServerConfig"];
const APPRISE_TAG: &[&str] = &["appriseNotifications", "tag"];
const APPRISE_URLS: &[&str] = &["appriseNotifications", "urls"];

/// Apprise notifications, as the web app has them: on or off, for album invitations and updates, sent to the account's
/// own Apprise URLs, or to a tag of the admin's Apprise configuration where accounts may use it (Send To). The URLs
/// hold their services' secrets, so they show as passwords do.
fn apprise_group(window: &Window, raw: &Value, tags: &AppriseTags) -> adw::PreferencesGroup {
    let read = |path: &[&str]| account_preferences::value(raw, path).cloned();
    let flag = |path: &[&str]| read(path).and_then(|value| value.as_bool()).unwrap_or(false);
    // Translators: A heading on the Immich Features page of Preferences: the notifications the Immich server sends
    // through Apprise, a service that passes them on to chat apps and the like. Apprise is a name.
    let group = adw::PreferencesGroup::builder().title(tr("Apprise Notifications")).build();
    let switch_row = |title: &str, path: &'static [&'static str]| {
        let row = adw::SwitchRow::builder().title(title).active(flag(path)).build();
        let (weak_window, pending): (_, Rc<RefCell<Option<glib::SourceId>>>) = (window.downgrade(), Rc::default());
        row.connect_active_notify(move |row| {
            if let Some(window) = weak_window.upgrade() {
                save_later(&window, path, Value::Bool(row.is_active()), &pending);
            }
        });
        group.add(&row);
        row
    };
    // Translators: A switch under Apprise Notifications in Preferences, Immich Features: whether the server sends the
    // account's notifications through Apprise at all.
    let enabled = switch_row(tr("Enable Apprise Notifications"), APPRISE_ENABLED);
    let mut dependent: Vec<gtk::Widget> = vec![
        switch_row(tr("Album Invitations"), APPRISE_INVITE).upcast(),
        switch_row(tr("Album Updates"), APPRISE_UPDATE).upcast(),
    ];

    // Where they go: a tag of the admin's configuration, or the account's own URLs.
    let use_server = tags.enabled && flag(APPRISE_SERVER);
    let tag_row: gtk::Widget = if tags.tags.is_empty() {
        // Translators: A field under Apprise Notifications in Preferences, Immich Features: the tag of the server's
        // Apprise configuration the notifications go to.
        let entry = adw::EntryRow::builder().title(tr("Tag")).text(read(APPRISE_TAG).and_then(|value| value.as_str().map(str::to_owned)).unwrap_or_default()).show_apply_button(true).build();
        let (weak_window, pending): (_, Rc<RefCell<Option<glib::SourceId>>>) = (window.downgrade(), Rc::default());
        entry.connect_apply(move |entry| {
            if let Some(window) = weak_window.upgrade() {
                save_later(&window, APPRISE_TAG, Value::from(entry.text().trim()), &pending);
            }
        });
        entry.upcast()
    } else {
        let current = read(APPRISE_TAG).and_then(|value| value.as_str().map(str::to_owned)).unwrap_or_default();
        let mut choices = tags.tags.clone();
        // No tag sends nothing, as on the web; shown as such, never as the first tag, which a list selects by itself.
        if !choices.contains(&current) {
            choices.insert(0, current.clone());
        }
        let labels: Vec<&str> = choices
            .iter()
            .map(|tag| {
                if tag.is_empty() {
                    // Translators: In Immich Features, Apprise Notifications: the Tag choice while none is chosen, so nothing is sent.
                    tr("No Tag")
                } else {
                    tag.as_str()
                }
            })
            .collect();
        let combo = adw::ComboRow::builder().title(tr("Tag")).model(&gtk::StringList::new(&labels)).build();
        combo.set_selected(choices.iter().position(|tag| *tag == current).unwrap_or(0) as u32);
        let (weak_window, pending): (_, Rc<RefCell<Option<glib::SourceId>>>) = (window.downgrade(), Rc::default());
        combo.connect_selected_notify(move |combo| {
            let Some(tag) = choices.get(combo.selected() as usize) else { return };
            if let Some(window) = weak_window.upgrade() {
                save_later(&window, APPRISE_TAG, Value::from(tag.as_str()), &pending);
            }
        });
        combo.upcast()
    };
    let urls = apprise_urls(window, read(APPRISE_URLS));
    if tags.enabled {
        let labels = [
            // Translators: A choice of Send To under Apprise Notifications in Preferences: the Apprise addresses the
            // account lists itself, below.
            tr("Apprise URLs"),
            // Translators: A choice of Send To under Apprise Notifications in Preferences: a tag of the Apprise
            // configuration the server's admin set up.
            tr("A Tag of the Server's"),
        ];
        // Translators: A choice under Apprise Notifications in Preferences, Immich Features: where the notifications go.
        let send_to = adw::ComboRow::builder().title(tr("Send To")).model(&gtk::StringList::new(&labels)).selected(u32::from(use_server)).build();
        let (weak_window, pending, shown_tag, shown_urls): (_, Rc<RefCell<Option<glib::SourceId>>>, _, _) = (window.downgrade(), Rc::default(), tag_row.clone(), urls.clone());
        send_to.connect_selected_notify(move |send_to| {
            let server = send_to.selected() == 1;
            shown_tag.set_visible(server);
            shown_urls.set_visible(!server);
            if let Some(window) = weak_window.upgrade() {
                save_later(&window, APPRISE_SERVER, Value::Bool(server), &pending);
            }
        });
        group.add(&send_to);
        dependent.push(send_to.upcast());
    }
    tag_row.set_visible(use_server);
    urls.set_visible(!use_server);
    group.add(&tag_row);
    group.add(&urls);
    dependent.extend([tag_row, urls.upcast()]);
    for widget in &dependent {
        widget.set_sensitive(enabled.is_active());
    }
    enabled.connect_active_notify(move |enabled| {
        for widget in &dependent {
            widget.set_sensitive(enabled.is_active());
        }
    });
    group
}

/// The account's own Apprise URLs, one row each, hidden as passwords: a URL is saved as Enter or the apply button
/// takes it, and the remove button beside it takes it away; Add URL adds an empty row to fill in.
fn apprise_urls(window: &Window, current: Option<Value>) -> adw::ExpanderRow {
    let listed: Vec<String> = current.and_then(|value| serde_json::from_value(value).ok()).unwrap_or_default();
    // Translators: A row under Apprise Notifications in Preferences, Immich Features, that opens the list of the
    // Apprise addresses the notifications go to, as "discord://…".
    let expander = adw::ExpanderRow::builder().title(tr("Apprise URLs")).expanded(!listed.is_empty()).build();
    let rows: Rc<RefCell<Vec<adw::PasswordEntryRow>>> = Rc::default();
    let pending: Rc<RefCell<Option<glib::SourceId>>> = Rc::default();
    let save: Rc<dyn Fn()> = {
        let (weak_window, rows, pending) = (window.downgrade(), rows.clone(), pending.clone());
        Rc::new(move || {
            let urls: Vec<String> = rows.borrow().iter().map(|row| row.text().trim().to_owned()).filter(|url| !url.is_empty()).collect();
            if let Some(window) = weak_window.upgrade() {
                save_later(&window, APPRISE_URLS, Value::from(urls), &pending);
            }
        })
    };
    let add_row: Rc<dyn Fn(&str)> = {
        let (expander, rows, save) = (expander.clone(), rows.clone(), save.clone());
        Rc::new(move |url: &str| {
            // Translators: The title of each Apprise address under Apprise URLs in Preferences, Immich Features.
            let row = adw::PasswordEntryRow::builder().title(tr("URL")).text(url).show_apply_button(true).build();
            // Translators: The tooltip of the button that removes an Apprise address under Apprise URLs in Preferences.
            let remove = gtk::Button::builder().icon_name("user-trash-symbolic").tooltip_text(tr("Remove URL")).valign(gtk::Align::Center).css_classes(["flat"]).build();
            row.add_suffix(&remove);
            let saved = save.clone();
            row.connect_apply(move |_| saved());
            let (weak_expander, weak_row, kept, saved) = (expander.downgrade(), row.downgrade(), rows.clone(), save.clone());
            remove.connect_clicked(move |_| {
                let (Some(expander), Some(row)) = (weak_expander.upgrade(), weak_row.upgrade()) else { return };
                expander.remove(&row);
                kept.borrow_mut().retain(|listed| *listed != row);
                saved();
            });
            expander.add_row(&row);
            rows.borrow_mut().push(row);
        })
    };
    for url in &listed {
        add_row(url);
    }
    // Translators: A button under Apprise URLs in Preferences, Immich Features, that adds a field for another address.
    let add = adw::ButtonRow::builder().title(tr("Add URL")).start_icon_name("list-add-symbolic").build();
    let (adding, added) = (add_row.clone(), rows.clone());
    let (weak_expander, weak_add) = (expander.downgrade(), add.downgrade());
    add.connect_activated(move |_| {
        adding("");
        // The button stays last.
        if let (Some(expander), Some(add)) = (weak_expander.upgrade(), weak_add.upgrade()) {
            expander.remove(&add);
            expander.add_row(&add);
        }
        // The new field is where the typing goes.
        if let Some(row) = added.borrow().last() {
            row.grab_focus();
        }
    });
    expander.add_row(&add);
    expander
}

/// Save one preference, a moment after its last change, so a spin sends its final number only.
pub(crate) fn save_later(window: &Window, path: &'static [&'static str], value: Value, pending: &Rc<RefCell<Option<glib::SourceId>>>) {
    if let Some(waiting) = pending.borrow_mut().take() {
        waiting.remove();
    }
    let (weak_window, holder) = (window.downgrade(), pending.clone());
    let id = glib::timeout_add_local_once(std::time::Duration::from_millis(400), move || {
        holder.replace(None);
        let Some(window) = weak_window.upgrade() else { return };
        let Some(session) = window.session() else { return };
        let (client, shown, patch) = (session.connection.client.clone(), window.clone(), account_preferences::patch(path, value));
        crate::tasks::run(async move { client.update_preferences(&patch).await.map(|_| ()).map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| {
            if let Err(message) = outcome {
                // Translators: A brief message when a setting on the Immich Features page of Preferences could not be
                // saved on the server. {error} is why, as the server or the connection says it.
                shown.toast(message.within(tr("The setting could not be saved: {error}")));
            }
        });
    });
    pending.replace(Some(id));
}

fn preference_row(window: &Window, row: &'static account_preferences::Row, value: Option<&Value>) -> Option<gtk::Widget> {
    let pending: Rc<RefCell<Option<glib::SourceId>>> = Rc::default();
    let weak_window = window.downgrade();
    let widget: gtk::Widget = match row.control {
        Control::Switch => {
            let switch = adw::SwitchRow::builder().title(tr(row.title)).active(value?.as_bool()?).build();
            switch.connect_active_notify(move |switch| {
                if let Some(window) = weak_window.upgrade() {
                    save_later(&window, row.path, Value::Bool(switch.is_active()), &pending);
                }
            });
            switch.upcast()
        }
        Control::Number { min, max } => {
            let current = value?.as_u64()? as f64;
            let spin = adw::SpinRow::with_range(f64::from(min), f64::from(max), 1.0);
            spin.set_title(tr(row.title));
            spin.set_value(current);
            spin.connect_value_notify(move |spin| {
                if let Some(window) = weak_window.upgrade() {
                    save_later(&window, row.path, Value::from(spin.value() as u64), &pending);
                }
            });
            spin.upcast()
        }
        Control::GibiBytes => {
            let current = value?.as_u64()? as f64 / GIBIBYTE as f64;
            let spin = adw::SpinRow::with_range(1.0, 1024.0, 1.0);
            spin.set_title(tr(row.title));
            spin.set_value(current.round());
            spin.connect_value_notify(move |spin| {
                if let Some(window) = weak_window.upgrade() {
                    save_later(&window, row.path, Value::from(spin.value() as u64 * GIBIBYTE), &pending);
                }
            });
            spin.upcast()
        }
        Control::Choice(choices) => {
            let current = value?.as_str()?;
            let labels: Vec<&str> = choices.iter().map(|(_, label)| tr(label)).collect();
            let combo = adw::ComboRow::builder().title(tr(row.title)).model(&gtk::StringList::new(&labels)).build();
            combo.set_selected(choices.iter().position(|(code, _)| *code == current).unwrap_or(0) as u32);
            combo.connect_selected_notify(move |combo| {
                let Some((code, _)) = choices.get(combo.selected() as usize) else { return };
                if let Some(window) = weak_window.upgrade() {
                    save_later(&window, row.path, Value::from(*code), &pending);
                }
            });
            combo.upcast()
        }
    };
    Some(widget)
}
