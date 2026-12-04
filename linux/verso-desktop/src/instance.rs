//! Verso as a Flatpak (`verso_core::product::VERSO_FLATPAK`) and as an AppImage (`VERSO_APPIMAGE`) has no drive, so it
//! runs no service (ARCHITECTURE.md, "The service runs while Verso Drive is on"). What is here stops a service such a
//! build still has running, and takes away the AppImage's entry that started one at login, as it signs out.

use std::time::Duration;

use verso_linux::dbus;
use verso_linux::paths::Paths;

/// Run `work` on a runtime and a thread of its own: callers may be on the app's runtime already.
pub(crate) fn run<T: Send + 'static>(work: impl std::future::Future<Output = T> + Send + 'static) -> Option<T> {
    std::thread::spawn(move || tokio::runtime::Builder::new_current_thread().enable_all().build().ok().map(|runtime| runtime.block_on(work)))
        .join()
        .ok()
        .flatten()
}

/// Stop the service, and wait for its name to go, up to three seconds.
pub fn stop() {
    run(dbus::stop_daemon(Duration::from_secs(3)));
}

/// Take the AppImage's autostart entry away, so no service starts at login.
pub fn stop_at_login() {
    verso_linux::autostart::remove(&Paths::from_environment());
}
