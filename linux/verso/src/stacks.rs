//! A stack's own page: its photos, the primary first, read from the server each time it is shown or changed. As in
//! the Mac gallery's stack browser, the photo selected can be made the primary, taken out of the stack, or kept while
//! the others go to Recently Deleted; Unstack shows every photo on its own again.

use std::cell::RefCell;
use std::rc::Rc;

use gtk::gio;
use gtk::prelude::*;
use verso_desktop::library::Source;
use verso_linux::i18n::{tr, tr_n};

use crate::grid::{Grid, WeakGrid};
use crate::pages::{self, Kind, Spec};
use crate::window::Window;

/// What a menu item does: to the window's stack shown in the grid.
type StackAction = fn(&Window, &str, &Grid);

/// Push the stack's page.
pub fn show_stack(window: &Window, stack_id: &str) {
    // Translators: The title of the page that shows the photos of one stack (a noun: photos Immich groups together and
    // shows as one, such as a burst, or a photo's RAW and JPEG).
    let title = tr("Stack");
    // Translators: The heading on a stack's page when no photo is left in the stack.
    let mut spec = Spec::new(title, Source::Stack(stack_id.to_owned()), Kind::Plain).empty(tr("The Stack Is Empty"), "view-paged-symbolic");
    let menu = gio::Menu::new();
    // Translators: An item in a stack page's menu that makes the selected photo the one the stack shows.
    menu.append(Some(tr("Set as Primary")), Some("page.primary"));
    // Translators: An item in a stack page's menu that takes the selected photos out of the stack; they stay in the
    // library.
    menu.append(Some(tr("Remove from Stack")), Some("page.take-out"));
    // Translators: An item in a stack page's menu that keeps the selected photo and moves the stack's other photos to
    // Recently Deleted (the trash), after asking.
    menu.append(Some(tr("Move Others to Recently Deleted…")), Some("page.trash-others"));
    menu.append(Some(tr("Unstack")), Some("page.unstack"));
    spec.menu = Some(menu);
    let shown_grid: Rc<RefCell<Option<WeakGrid>>> = Rc::default();
    let actions: [(&str, StackAction); 4] = [("primary", set_primary), ("take-out", take_out), ("trash-others", trash_others), ("unstack", unstack)];
    for (name, act) in actions {
        let action = gio::SimpleAction::new(name, None);
        let (weak_window, stack_id, shown_grid) = (window.downgrade(), stack_id.to_owned(), shown_grid.clone());
        action.connect_activate(move |_, _| {
            let Some(window) = weak_window.upgrade() else { return };
            let Some(grid) = shown_grid.borrow().as_ref().and_then(WeakGrid::upgrade) else { return };
            act(&window, &stack_id, &grid);
        });
        spec.actions.push(action);
    }
    let (page, grid) = pages::grid_page(window, spec);
    shown_grid.replace(grid.as_ref().map(Grid::downgrade));
    window.push_page(&page);
}

/// The stack's primary: the first photo of its page.
fn primary(grid: &Grid) -> Option<String> {
    grid.tiles().first().map(|tile| tile.id.clone())
}

fn set_primary(window: &Window, stack_id: &str, grid: &Grid) {
    let selected = grid.selected_ids();
    // Translators: A toast when Set as Primary is chosen on a stack's page without exactly one photo selected.
    let [id] = selected.as_slice() else { return window.toast(tr("Select the one photo the stack should show")) };
    if primary(grid).as_ref() == Some(id) {
        // Translators: A toast when Set as Primary is chosen for the photo the stack already shows.
        return window.toast(tr("That photo is the primary already"));
    }
    let Some(session) = window.session() else { return };
    let (client, stack_id, id, shown) = (session.connection.client.clone(), stack_id.to_owned(), id.clone(), window.clone());
    crate::tasks::run(async move { client.set_stack_primary(&stack_id, &id).await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| match outcome {
        Ok(_) => {
            // Translators: A toast after Set as Primary: the stack shows the selected photo from then on.
            shown.toast(tr("The stack shows that photo now"));
            // The Library behind shows the stack by its primary: every grid reads again, this page too.
            shown.reload_grids();
        }
        Err(message) => shown.toast(&message),
    });
}

fn take_out(window: &Window, stack_id: &str, grid: &Grid) {
    let selected = grid.selected_ids();
    if selected.is_empty() {
        // Translators: A toast when Remove from Stack is chosen with no photo selected on a stack's page.
        return window.toast(tr("Select the photos to take out of the stack"));
    }
    if primary(grid).is_some_and(|primary| selected.contains(&primary)) {
        // Translators: A toast when Remove from Stack is chosen for the photo the stack shows (its primary), which
        // cannot leave it.
        return window.toast(tr("The primary photo stays: make another one the primary first"));
    }
    if grid.tiles().len() < selected.len() + 2 {
        // Translators: A toast when Remove from Stack would leave fewer than two photos in the stack. Unstack is the
        // menu item that breaks the whole stack up.
        return window.toast(tr("A stack keeps two photos at least: Unstack takes them all apart"));
    }
    let Some(session) = window.session() else { return };
    let (client, stack_id, shown) = (session.connection.client.clone(), stack_id.to_owned(), window.clone());
    let count = selected.len();
    crate::tasks::run(
        async move {
            for id in &selected {
                client.remove_from_stack(&stack_id, id).await.map_err(|error| verso_desktop::errors::said(&error))?;
            }
            Ok::<_, verso_desktop::errors::Failure>(())
        },
        move |outcome| {
            match outcome {
                Ok(()) => shown.toast(
                    // Translators: A toast after photos were taken out of a stack. {count} is how many.
                    tr_n("Took {count} item out of the stack", "Took {count} items out of the stack", count as u64).replace("{count}", &count.to_string()),
                ),
                Err(message) => shown.toast(&message),
            }
            // Some may have gone before a failure: read what is there.
            shown.reload_grids();
        },
    );
}

fn trash_others(window: &Window, stack_id: &str, grid: &Grid) {
    let selected = grid.selected_ids();
    // Translators: A toast when Move Others to Recently Deleted is chosen on a stack's page without exactly one photo
    // selected.
    let [keep] = selected.as_slice() else { return window.toast(tr("Select the one photo to keep")) };
    let others: Vec<String> = grid.tiles().into_iter().map(|tile| tile.id).filter(|id| id != keep).collect();
    if others.is_empty() {
        return;
    }
    // Translators: The heading of the dialog that asks before moving a stack's other photos to Recently Deleted (the
    // trash). {count} is how many.
    let heading = tr_n("Move {count} item to Recently Deleted?", "Move {count} items to Recently Deleted?", others.len() as u64)
        .replace("{count}", &others.len().to_string());
    let is_primary = primary(grid).as_ref() == Some(keep);
    let (weak_window, stack_id, keep) = (window.downgrade(), stack_id.to_owned(), keep.clone());
    crate::dialogs::confirm(
        window,
        &heading,
        // Translators: The body of the dialog that asks before moving a stack's other photos to Recently Deleted.
        tr("The stack keeps only the photo selected. The others can be restored from Recently Deleted until the trash is emptied."),
        tr("Move to Trash"),
        true,
        move || {
            let Some(window) = weak_window.upgrade() else { return };
            let Some(session) = window.session() else { return };
            let (client, stack_id, keep, others, shown) = (session.connection.client.clone(), stack_id.clone(), keep.clone(), others.clone(), window.clone());
            crate::tasks::run(
                async move {
                    // The one kept becomes the primary first, so the stack never shows a photo in the trash.
                    if !is_primary {
                        client.set_stack_primary(&stack_id, &keep).await.map_err(|error| verso_desktop::errors::said(&error))?;
                    }
                    verso_desktop::actions::trash(&client, others).await
                },
                move |outcome| match outcome {
                    Ok(()) => {
                        // Translators: A toast after a stack's other photos were moved to Recently Deleted.
                        shown.toast(tr("Kept one photo; the others are in Recently Deleted"));
                        shown.reopen_section(&shown.shown_section());
                    }
                    Err(message) => {
                        shown.toast(&message);
                        shown.reload_grids();
                    }
                },
            );
        },
    );
}

fn unstack(window: &Window, stack_id: &str, _grid: &Grid) {
    let Some(session) = window.session() else { return };
    let (client, stack_id, shown) = (session.connection.client.clone(), stack_id.to_owned(), window.clone());
    crate::tasks::run(async move { client.delete_stack(&stack_id).await.map_err(|error| verso_desktop::errors::said(&error)) }, move |outcome| match outcome {
        Ok(()) => {
            shown.toast(tr("Unstacked: each photo shows on its own again"));
            shown.reopen_section(&shown.shown_section());
        }
        Err(message) => shown.toast(&message),
    });
}
