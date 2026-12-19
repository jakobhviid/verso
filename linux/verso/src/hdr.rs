//! HDR photos on a screen in HDR (ARCHITECTURE.md, "HDR photos on Linux"). GTK draws HDR only with its colour
//! management on, which GTK 4.22 leaves to the app (`GDK_DEBUG=color-mgmt`, read once as GTK starts), and then only
//! on a monitor the compositor runs in HDR. So the window turns it on as it starts when a monitor is in HDR then, and
//! the viewer asks for an HDR picture only while its window is on such a monitor (`verso_linux::displays`).

use std::cell::RefCell;
use std::rc::Rc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;
use std::time::Duration;

use gtk::{gdk, glib, prelude::*};

/// GTK's colour management is on in this window.
static MANAGED: AtomicBool = AtomicBool::new(false);
/// The monitors in HDR, by connector.
static IN_HDR: Mutex<Vec<String>> = Mutex::new(Vec::new());
/// `GDK_DEBUG` as it was given, where this added colour management to it, to put back once GTK has read it.
static GIVEN: Mutex<Option<Option<String>>> = Mutex::new(None);

const FLAG: &str = "color-mgmt";

/// Before GTK starts, on the one thread there is: turn GTK's colour management on when a monitor is in HDR.
pub fn prepare() {
    let given = std::env::var("GDK_DEBUG").ok();
    let flags = given.clone().unwrap_or_default();
    let already = flags.split([':', ';', ',', ' ', '\t']).any(|flag| flag.eq_ignore_ascii_case(FLAG));
    // A runtime of its own, gone before the environment changes; Mutter answers at once, or nothing does.
    let in_hdr = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .ok()
        .and_then(|runtime| runtime.block_on(async { tokio::time::timeout(Duration::from_millis(500), verso_linux::displays::in_hdr_now()).await.ok().flatten() }))
        .unwrap_or_default();
    if in_hdr.is_empty() && !already {
        return;
    }
    if !already {
        let flags = if flags.trim().is_empty() { FLAG.to_owned() } else { format!("{flags},{FLAG}") };
        std::env::set_var("GDK_DEBUG", flags);
        *GIVEN.lock().unwrap_or_else(|poisoned| poisoned.into_inner()) = Some(given);
    }
    MANAGED.store(true, Ordering::Relaxed);
    *IN_HDR.lock().unwrap_or_else(|poisoned| poisoned.into_inner()) = in_hdr;
}

/// Once GTK has started: put `GDK_DEBUG` back as it was given, so what the window starts does not inherit it, and
/// follow the monitors as they change.
pub fn started() {
    if let Some(given) = GIVEN.lock().unwrap_or_else(|poisoned| poisoned.into_inner()).take() {
        match given {
            Some(flags) => std::env::set_var("GDK_DEBUG", flags),
            None => std::env::remove_var("GDK_DEBUG"),
        }
    }
    if MANAGED.load(Ordering::Relaxed) {
        crate::tasks::runtime().spawn(verso_linux::displays::follow(|in_hdr| {
            *IN_HDR.lock().unwrap_or_else(|poisoned| poisoned.into_inner()) = in_hdr;
        }));
    }
}

/// Whether the widget's window is on a monitor in HDR, where GTK draws it in HDR.
pub fn shows_hdr(widget: &impl IsA<gtk::Widget>) -> bool {
    if !MANAGED.load(Ordering::Relaxed) {
        return false;
    }
    let Some(surface) = widget.native().and_then(|native| native.surface()) else { return false };
    let Some(monitor) = surface.display().monitor_at_surface(&surface) else { return false };
    let Some(connector) = monitor.connector() else { return false };
    IN_HDR.lock().unwrap_or_else(|poisoned| poisoned.into_inner()).iter().any(|in_hdr| *in_hdr == connector)
}

/// Call `changed` when the widget is shown and each time its window moves onto another monitor, while it is shown:
/// where HDR is drawn may have changed.
pub fn on_monitor_change(widget: &impl IsA<gtk::Widget>, changed: impl Fn() + 'static) {
    if !MANAGED.load(Ordering::Relaxed) {
        return;
    }
    let changed = Rc::new(changed);
    let handler: Rc<RefCell<Option<(gdk::Surface, glib::SignalHandlerId)>>> = Rc::default();
    widget.connect_map({
        let handler = handler.clone();
        move |widget| {
            if let Some((surface, id)) = handler.take() {
                surface.disconnect(id);
            }
            let Some(surface) = widget.native().and_then(|native| native.surface()) else { return };
            let on_enter = changed.clone();
            let id = surface.connect_enter_monitor(move |_, _| on_enter());
            handler.replace(Some((surface, id)));
            changed();
        }
    });
    widget.connect_unmap(move |_| {
        if let Some((surface, id)) = handler.take() {
            surface.disconnect(id);
        }
    });
}
