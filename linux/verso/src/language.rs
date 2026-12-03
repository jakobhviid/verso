//! The window's language (ARCHITECTURE.md, "Translations"): the one chosen in Preferences (`app.language`) or the
//! system's, set before GTK starts, and the catalogs' place, where GTK looks the Blueprint's texts up through the C
//! library's gettext. Preferences' Language row, on Verso's General page, offers System and each language offered.

use std::ffi::{c_char, CString};
use std::os::unix::ffi::OsStrExt;

use adw::prelude::*;
use verso_linux::i18n::{self, tr, tr_in};

extern "C" {
    // The C library's gettext, which GTK's builder looks the Blueprint's `_()` texts up through, in the domain its
    // `translation-domain` names.
    fn bindtextdomain(domain: *const c_char, directory: *const c_char) -> *mut c_char;
    fn bind_textdomain_codeset(domain: *const c_char, codeset: *const c_char) -> *mut c_char;
}

/// The value `app.language` takes for the system's language.
const SYSTEM: &str = "system";

/// Before GTK starts and before a text is looked up: the language chosen in Preferences in place of the system's, and
/// the catalogs where they are, beside the program (`share/locale` in the tarball's folder, `/usr/share/locale`, a
/// Flatpak's `/app/share/locale`), for GTK, which would otherwise look only where the C library was built to.
pub fn prepare() {
    i18n::use_chosen_language(&verso_linux::paths::Paths::from_environment());
    let Some(directory) = i18n::locale_directory() else { return };
    let (Ok(domain), Ok(directory)) = (CString::new(i18n::DOMAIN), CString::new(directory.as_os_str().as_bytes())) else { return };
    // SAFETY: both are NUL-terminated strings that live through the calls, which copy them; called before GTK starts,
    // on the one thread there is.
    unsafe {
        bindtextdomain(domain.as_ptr(), directory.as_ptr());
        bind_textdomain_codeset(domain.as_ptr(), c"UTF-8".as_ptr());
    }
}

/// What the Language row offers: System, then English and each language offered (`verso-languages`), by its own name,
/// and the language chosen where it is none of them (set with `configure`, or offered no longer), so the row shows it.
fn choices() -> Vec<&'static str> {
    let mut languages: Vec<&'static str> = i18n::offered_languages().into_iter().filter(|language| *language != "en").collect();
    let chosen = chosen();
    if let Some((known, _)) = i18n::LANGUAGE_NAMES.iter().find(|(known, _)| *known == chosen && *known != "en" && !languages.contains(known)) {
        languages.push(known);
    }
    languages.sort_by_key(|language| i18n::language_name(language).unwrap_or(language).to_lowercase());
    [SYSTEM, "en"].into_iter().chain(languages).collect()
}

/// Whether the Language row has a choice to offer: a language offered besides English, a system in a language of
/// Verso's other than English (so English is a choice), or a language chosen already (so System is one).
pub fn shown() -> bool {
    choices().len() > 2 || i18n::system_language().is_some_and(|language| language != "en") || chosen() != SYSTEM
}

/// The language chosen in Preferences, `system` when none is.
fn chosen() -> String {
    verso_desktop::preferences::current_value(verso_desktop::preferences::setting("app.language"))
}

/// How a choice reads in the row: a language by its own name, never translated, so a person who reads only that
/// language finds it; System with the system's language beside it.
fn label(choice: &str) -> String {
    if choice != SYSTEM {
        return i18n::language_name(choice).unwrap_or(choice).to_owned();
    }
    match i18n::system_language().and_then(i18n::language_name) {
        // Translators: The first choice of the Language row in Preferences, General: the language the system is set
        // to, which Verso follows unless another is chosen. {language} is that language's name in itself (English,
        // Dansk), shown so a person sees what System means.
        Some(name) => tr("System ({language})").replace("{language}", name),
        // Translators: The first choice of the Language row in Preferences, General, when the system's language is
        // none Verso has: the system's language, which Verso follows unless another is chosen.
        None => tr("System").to_owned(),
    }
}

/// The Language row: a choice stored in `app.language`, which asks to restart Verso, as its texts are read once, as it
/// starts. `report` says why a choice could not be stored.
pub fn row(report: std::rc::Rc<dyn Fn(&str)>) -> adw::ComboRow {
    let choices = choices();
    let labels: Vec<String> = choices.iter().map(|choice| label(choice)).collect();
    let labels: Vec<&str> = labels.iter().map(String::as_str).collect();
    let combo = adw::ComboRow::builder()
        // Translators: The row in Preferences, General, that chooses the language Verso's window, its top bar icon
        // and its notifications show their texts in.
        .title(tr("Language"))
        .model(&gtk::StringList::new(&labels))
        .build();
    let current = chosen();
    combo.set_selected(choices.iter().position(|choice| *choice == current).unwrap_or(0) as u32);
    combo.connect_selected_notify(move |combo| {
        let Some(choice) = choices.get(combo.selected() as usize) else { return };
        if *choice == chosen() {
            return;
        }
        match verso_desktop::preferences::change("app.language", choice) {
            Ok(_) => ask_to_restart(combo.upcast_ref()),
            Err(message) => report(&message),
        }
    });
    combo
}

/// Ask to restart Verso, its window and its service, so they show their texts in the language chosen. A Flatpak's
/// window cannot start itself again from inside its sandbox, so there it asks to be opened again.
fn ask_to_restart(shown_from: &gtk::Widget) {
    let can_restart = crate::upgrade::can_restart();
    let dialog = adw::AlertDialog::new(
        // Translators: The heading of the question after a language is chosen in Preferences, General.
        Some(tr("Restart Verso?")),
        Some(if can_restart {
            // Translators: The text of the question after a language is chosen in Preferences, General, above its
            // Later and Restart buttons.
            tr("Verso and its top bar icon show the language chosen once they start again.")
        } else {
            // Translators: The text of the question after a language is chosen in Preferences, General, in a version
            // of Verso that cannot start itself again (the Flatpak), above its Close button.
            tr("Verso shows the language chosen once you close it and open it again.")
        }),
    );
    if can_restart {
        // Translators: A button of the question after a language is chosen in Preferences: Verso stays as it is, and
        // shows the language chosen from its next start.
        dialog.add_response("later", tr_in("restart", "Later"));
        // Translators: A button of the question after a language is chosen in Preferences: Verso closes and starts
        // again at once, its top bar icon too, in the language chosen.
        dialog.add_response("restart", tr("Restart"));
        dialog.set_response_appearance("restart", adw::ResponseAppearance::Suggested);
        dialog.set_default_response(Some("restart"));
    } else {
        verso_desktop::preferences::restart_daemon();
        // Translators: The button that closes the question after a language is chosen in a version of Verso that
        // cannot start itself again (the Flatpak).
        dialog.add_response("close", tr("Close"));
    }
    dialog.connect_response(None, |_, response| {
        if response != "restart" {
            return;
        }
        verso_desktop::preferences::restart_daemon();
        if let Some(application) = gtk::gio::Application::default().and_then(|application| application.downcast::<adw::Application>().ok()) {
            crate::upgrade::restart(&application);
        }
    });
    dialog.present(Some(shown_from));
}
