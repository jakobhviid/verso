//! The photo menu's actions beyond the selection bar's, as the Mac gallery's context menu has them: Show in All
//! Photos and Show in Archive, Copy Immich Link, a public link, the date, turning and cropping, tags, and a ZIP;
//! the viewer runs the tags and the ZIP on the photo it shows.

use std::rc::Rc;

use adw::prelude::*;
use gtk::{gio, glib};
use verso_desktop::{actions, text};
use verso_linux::i18n::{tr, tr_n};

use crate::grid::Grid;
use crate::pages::Kind;
use crate::window::Window;

/// Run one of this module's actions on the selection; whether `action` was one of them.
pub fn act(window: &Window, grid: &Grid, kind: &Kind, action: &str, ids: &[String]) -> bool {
    match action {
        "open" => grid.open_selected(),
        "show-in-library" => {
            if let Some(tile) = grid.selected_tiles().into_iter().next() {
                window.show_in_library(&tile);
            }
        }
        "show-in-archive" => {
            if let Some(tile) = grid.selected_tiles().into_iter().next() {
                window.show_in_archive(&tile);
            }
        }
        "copy-link" => window.copy_link(&ids[0], kind.within()),
        "share-link" => crate::links_page::link_editor(window, crate::links_page::LinkTarget::Assets(ids.to_vec()), None),
        "add-to-link" => crate::links_page::add_to_link(window, ids.to_vec()),
        "date" => adjust_dates(window, grid, ids.to_vec()),
        "rotate-left" => rotate(window, grid, ids.to_vec(), -1),
        "rotate-right" => rotate(window, grid, ids.to_vec(), 1),
        "crop" => crop(window, &ids[0]),
        "add-tag" => tag(window, ids.to_vec(), true),
        "remove-tag" => tag(window, ids.to_vec(), false),
        "zip" => zip(window, ids.to_vec()),
        _ => return false,
    }
    true
}

/// The pictures of turned or cropped photos, read again once Immich has made them anew.
fn forget_pictures(window: &Window, ids: &[String]) {
    if let Some(session) = window.session() {
        for id in ids {
            session.textures.forget(id);
        }
        session.textures.cache().forget_pictures(ids);
    }
}

/// Shift or set when the photos selected were taken, then read the grid again.
fn adjust_dates(window: &Window, grid: &Grid, ids: Vec<String>) {
    // The first photo the grid shows of them, for the dialog's preview.
    let first = grid.selected_tiles().into_iter().find(|tile| tile.id == ids[0]).map(|tile| tile.taken);
    let weak_grid = grid.downgrade();
    crate::edit::adjust_dates(window, ids, first, move || {
        // A new date may move photos to other months: read the grid again once Immich has written them.
        let weak_grid = weak_grid.clone();
        glib::timeout_add_local_once(std::time::Duration::from_millis(2500), move || {
            if let Some(grid) = weak_grid.upgrade() {
                grid.reload();
            }
        });
    });
}

/// Turn the photos selected, one after another, then show them turned.
fn rotate(window: &Window, grid: &Grid, ids: Vec<String>, quarter_turns: i32) {
    let Some(session) = window.session() else { return };
    let (client, turning, shown, weak_grid) = (session.connection.client.clone(), ids.clone(), window.clone(), grid.downgrade());
    crate::tasks::run(
        async move {
            for id in turning {
                actions::rotate(&client, id, quarter_turns).await?;
            }
            Ok::<_, verso_desktop::errors::Failure>(())
        },
        move |outcome| {
            if let Err(message) = outcome {
                shown.toast(&message);
            }
            let (weak_window, weak_grid) = (shown.downgrade(), weak_grid.clone());
            glib::timeout_add_local_once(std::time::Duration::from_secs(3), move || {
                let Some(window) = weak_window.upgrade() else { return };
                forget_pictures(&window, &ids);
                if let Some(grid) = weak_grid.upgrade() {
                    for id in &ids {
                        grid.turned(id, quarter_turns);
                    }
                }
            });
        },
    );
}

fn crop(window: &Window, id: &str) {
    let (weak, cropped) = (window.downgrade(), id.to_owned());
    crate::crop::crop_dialog(window, id, move || {
        let (weak, cropped) = (weak.clone(), cropped.clone());
        glib::timeout_add_local_once(std::time::Duration::from_secs(3), move || {
            let Some(window) = weak.upgrade() else { return };
            forget_pictures(&window, std::slice::from_ref(&cropped));
            window.reload_grids();
        });
    });
}

/// Add a tag to the photos, or take one away, chosen from the account's tags.
pub(crate) fn tag(window: &Window, ids: Vec<String>, adding: bool) {
    let Some(session) = window.session() else { return };
    let (client, shown, asked) = (session.connection.client.clone(), window.clone(), ids.clone());
    let gather = async move {
        let mut tags = client.tags().await?;
        // Remove Tag offers the tags the photos carry, where the server says which (Immich v4); an older one, all.
        let mut carried_only = false;
        if !adding && !tags.is_empty() {
            match client.tags_on_assets(&asked).await {
                Ok(carried) => {
                    tags.retain(|tag| carried.iter().any(|on| on.tag_id == tag.id && !on.asset_ids.is_empty()));
                    carried_only = true;
                }
                Err(immich_api::ApiError::NotFound) => {}
                Err(error) => return Err(error),
            }
        }
        Ok((tags, carried_only))
    };
    let selected = ids.len() as u64;
    crate::tasks::run(async move { gather.await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| {
        let (tags, carried_only) = match outcome {
            Ok(found) => found,
            Err(message) => return shown.toast(&message),
        };
        if tags.is_empty() && carried_only {
            // Translators: A toast when Remove Tag is chosen for photos that have no tags.
            return shown.toast(tr_n("This item has no tags", "These items have no tags", selected));
        }
        if tags.is_empty() {
            // Translators: A toast when Add Tag or Remove Tag is chosen and the account has no tags. Tags is the page in
            // the sidebar.
            return shown.toast(tr("No tags yet: make one on the Tags page"));
        }
        let mut choices: Vec<(String, String)> = tags.iter().map(|tag| (tag.id.clone(), tag.value.clone())).collect();
        choices.sort_by_key(|(_, name)| name.to_lowercase());
        let weak = shown.downgrade();
        let title = if adding {
            // Translators: The title of the dialog that picks a tag to give the photos selected.
            tr("Add Tag")
        } else {
            // Translators: The title of the dialog that picks a tag to take off the photos selected.
            tr("Remove Tag")
        };
        // Translators: The placeholder in the search field of the Add Tag and Remove Tag dialogs.
        let placeholder = tr("Search tags");
        crate::dialogs::choose_item(&shown, title, placeholder, choices, move |tag_id, tag_name| {
            let Some(window) = weak.upgrade() else { return };
            let Some(session) = window.session() else { return };
            let (client, ids, changed, shown) = (session.connection.client.clone(), ids.clone(), ids.clone(), window.clone());
            let count = ids.len() as u64;
            crate::tasks::run(
                async move {
                    if adding { client.tag_assets(&tag_id, &ids).await } else { client.untag_assets(&tag_id, &ids).await }.map(|_| ()).map_err(|error| verso_desktop::errors::said(&error))
                },
                move |outcome| {
                    // The tag mark: photos tagged wear it at once; one tag off may leave others, which the server knows.
                    if outcome.is_ok() {
                        if adding {
                            if let Some(session) = shown.session() {
                                session.tag_marks.add(&changed);
                            }
                            shown.redraw_grids();
                        } else {
                            shown.gather_tag_marks();
                        }
                    }
                    shown.toast(&match outcome {
                        // Translators: A toast after a tag was given to photos. {count} is how many, {tag} the tag's name.
                        Ok(()) if adding => tr_n("Tagged {count} item “{tag}”", "Tagged {count} items “{tag}”", count)
                            .replace("{count}", &count.to_string())
                            .replace("{tag}", &tag_name),
                        // Translators: A toast after a tag was taken off photos. {tag} is the tag's name, {count} how
                        // many photos.
                        Ok(()) => tr_n("Took “{tag}” off {count} item", "Took “{tag}” off {count} items", count)
                            .replace("{count}", &count.to_string())
                            .replace("{tag}", &tag_name),
                        Err(message) => return shown.toast(message),
                    });
                },
            );
        });
    });
}

/// Download the originals as one ZIP file, saved where the user picks.
pub(crate) fn zip(window: &Window, ids: Vec<String>) {
    let Some(session) = window.session() else { return };
    let dialog = gtk::FileDialog::builder()
        // Translators: The title of the file dialog that chooses where to save the photos selected, as one ZIP file.
        .title(tr("Download as ZIP"))
        .accept_label(tr("Download"))
        .initial_name("Immich.zip")
        .build();
    let (client, shown) = (session.connection.client.clone(), Rc::new(window.clone()));
    dialog.save(Some(window), gio::Cancellable::NONE, move |chosen| {
        let Some(path) = chosen.ok().and_then(|file| file.path()) else { return };
        shown.toast(tr("Downloading…"));
        let (client, ids, shown) = (client.clone(), ids.clone(), shown.clone());
        crate::tasks::run(async move { client.download_archive(&ids, false, &path).await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| {
            shown.toast(&match outcome {
                Ok(bytes) => tr("Downloaded {size}").replace("{size}", &text::size(bytes)),
                Err(message) => return shown.toast(message),
            });
        });
    });
}
