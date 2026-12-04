import AppKit
import SwiftUI

/// Verso's menu bar item, as its top bar icon on Linux (ARCHITECTURE.md, "Verso on the Mac"): Verso Drive's, there only
/// while the drive is on, with its state at a glance, and Verso, Verso Drive, Settings and Quit in its menu. The icon is
/// the app icon's lens, as Finder's sidebar and Messages show Verso, the same in the Dev build: in one colour, as menu
/// bar icons are, or in its five colours where Settings says so, as Linux offers its top bar icon (`tray.colour`).
struct VersoMenuBar: Scene {
    /// The menu bar icon in colour (Settings, Appearance); off, in the menu bar's own black or white.
    static let colourKey = "menuBar.inColour"
    let app: AppModel

    var body: some Scene {
        // The drive's switch decides; the item is never taken out any other way, so nothing is set back.
        MenuBarExtra(isInserted: Binding(get: { VersoDrive.shared.isOn }, set: { _ in })) {
            VersoMenu(app: app)
        } label: {
            VersoMenuBarIcon(app: app)
        }
    }
}

/// The Linux tray's states: signed out, the server out of reach, Verso Drive waiting to be switched on in Finder. In
/// one colour a template image, which macOS draws in the menu bar's own black or white; in colour, drawn as it is.
private struct VersoMenuBarIcon: View {
    let app: AppModel
    @AppStorage(VersoMenuBar.colourKey) private var inColour = false

    var body: some View {
        if inColour {
            Image(nsImage: NSImage(named: name + "Colour") ?? NSImage())
        } else {
            Image(name)
        }
    }

    private var name: String {
        let drive = VersoDrive.shared
        if case .signedOut = app.phase { return "MenuBarIconSignedOut" }
        if drive.isOn, drive.status?.online == false { return "MenuBarIconOffline" }
        if drive.isOn, drive.locationSwitchedOff { return "MenuBarIconUnmounted" }
        return "MenuBarIcon"
    }
}

private struct VersoMenu: View {
    let app: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let drive = VersoDrive.shared
        Text(statusLine)
        Button(tr("Open Verso", comment: "An item of the menu bar icon's menu: opens Verso's window.")) { openVerso() }
        Divider()
        if app.services != nil {
            Button(tr("Show Verso Drive in Finder", comment: "An item of the menu bar icon's menu: opens a Finder window at Verso Drive.")) { Task { await drive.showInFinder() } }
            Button(tr("Turn Off Verso Drive", comment: "An item of the menu bar icon's menu: switches Verso Drive off.")) { Task { await turnOffDrive() } }
            Divider()
        }
        SettingsLink { Text(tr("Settings…", comment: "An item of the menu bar icon's menu: opens Verso's Settings window.")) }
        Button(tr("Check for Updates…", comment: "A menu item that looks for a newer Verso.")) { Updates.controller.checkForUpdates(nil) }
            .disabled(!Updates.enabled)
        Divider()
        Button(tr("Quit Verso", comment: "An item of the menu bar icon's menu: quits Verso, its menu bar icon and Verso Drive's connection with it.")) { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private var statusLine: String {
        guard let services = app.services else { return tr("Signed out", comment: "A toast after Verso signed out.") }
        let host = services.client.serverURL.host() ?? services.client.serverURL.absoluteString
        guard VersoDrive.shared.isOn, let status = VersoDrive.shared.status else { return tr("Signed in to {server}", ["server": host], comment: "The first line of the menu bar icon's menu while Verso Drive is off. {server} is the server's address, as photos.example.org.") }
        return status.online ? tr("Connected to {server}", ["server": host], comment: "The first line of the top bar icon's menu, a status line, while the Immich server answers. {server} is its address, as photos.example.org.") : tr("{server} is not reachable", ["server": host], comment: "The first line of the top bar icon's menu, a status line, while the Immich server cannot be reached. {server} is its address, as photos.example.org.")
    }

    /// The item goes with the drive. With no window open (⌘Q closed them, `QuitCommands`), nothing of Verso would be
    /// left to see or quit, so Verso quits as well.
    private func turnOffDrive() async {
        await VersoDrive.shared.setOn(false)
        guard !VersoDrive.shared.isOn, NSApp.activationPolicy() == .accessory else { return }
        NSApp.terminate(nil)
    }

    /// The library window in front, or a new one when none is open.
    private func openVerso() {
        NSApp.activate()
        if let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) {
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "main")
        }
    }
}
