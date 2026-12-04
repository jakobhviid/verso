import AppKit
import Sparkle
import SwiftUI

/// Updates on the Mac (ARCHITECTURE.md, "Verso on the Mac"): Sparkle reads the appcast on
/// Verso's page and replaces the app in place, checking the disk image against Verso's own key (`SUPublicEDKey`).
/// Only the release run from Applications updates itself; Verso Dev never does, so no release replaces it.
@MainActor
enum Updates {
    static var enabled: Bool {
        #if DEBUG
        return false
        #else
        let path = Bundle.main.bundleURL.resolvingSymlinksInPath().path
        return path.hasPrefix("/Applications/")
            || path.range(of: "^/Users/[^/]+/Applications/", options: .regularExpression) != nil
        #endif
    }

    static let controller = SPUStandardUpdaterController(startingUpdater: enabled, updaterDelegate: channel,
                                                         userDriverDelegate: nil)
    /// Kept here: the controller holds its delegate weakly.
    private static let channel = UpdateChannel()

    /// Starts the updater at launch, which then checks on Sparkle's schedule once the person has agreed to.
    static func start() { _ = controller }
}

/// The channel a build updates on (AGENTS.md, "Versioning"; PRINCIPLES.md, 15): a beta's build, from `develop`, takes the
/// feed's beta items as well as its releases; a release's takes releases alone, Sparkle's default channel.
final class UpdateChannel: NSObject, SPUUpdaterDelegate {
    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        Bundle.main.object(forInfoDictionaryKey: "VersoUpdateChannel") as? String == "beta" ? ["beta"] : []
    }
}

/// While the menu bar icon is there (Verso Drive on, the icon not hidden), ⌘Q closes Verso's windows and leaves the icon
/// running, Verso Drive's account with it, as Immich Mount's app does; Quit Verso in the icon's menu quits it all.
/// Without the icon, ⌘Q quits Verso as other apps quit, and the drive follows Disconnect When Verso Quits. The system's
/// own quits (logging out, an update) always quit.
struct QuitCommands: Commands {
    @AppStorage(VersoMenuBar.shownKey) private var menuBarShown = true

    var body: some Commands {
        CommandGroup(replacing: .appTermination) {
            if VersoDrive.shared.isOn && menuBarShown {
                Button(tr("Quit Verso Gallery", comment: "The Verso menu's Quit item (Command-Q): closes Verso's windows but leaves the menu bar icon and Verso Drive running.")) {
                    for window in NSApp.windows where window.isVisible && window.styleMask.contains(.titled) { window.close() }
                    // No window left: the Dock icon goes too, until a window opens again (MacIntegrationLifecycle).
                    NSApp.setActivationPolicy(.accessory)
                }
                .keyboardShortcut("q")
            } else {
                Button(tr("Quit Verso", comment: "An item of the menu bar icon's menu: quits Verso, its menu bar icon and Verso Drive's connection with it.")) { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
            }
        }
    }
}

struct UpdateCommands: Commands {
    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button(tr("Check for Updates…", comment: "A menu item that looks for a newer Verso.")) { Updates.controller.checkForUpdates(nil) }
                .disabled(!Updates.enabled)
        }
    }
}
