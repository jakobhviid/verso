import AppKit
import os
import Sparkle
import SwiftUI

private let updatesLog = Logger(subsystem: "dev.hviid.Verso", category: "updates")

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

    static let controller = SPUStandardUpdaterController(startingUpdater: enabled, updaterDelegate: delegate,
                                                         userDriverDelegate: nil)
    /// Kept here: the controller holds its delegate weakly.
    private static let delegate = UpdateDelegate()

    /// Starts the updater at launch, which then checks on Sparkle's schedule once the person has agreed to. Where Get
    /// Beta Versions has no value yet and the person has agreed to checks, the feed is read at once, so its default is
    /// decided while the build just installed is what the feed has (`UpdateChannel`).
    static func start() {
        _ = controller
        guard enabled, controller.updater.automaticallyChecksForUpdates else { return }
        readFeedForDefault()
    }

    /// Reads the feed without a window, where Get Beta Versions has no value yet, so Settings shows its default; the
    /// delegate decides it as the feed is read.
    static func readFeedForDefault() {
        guard enabled, UpdateChannel.chosen == nil, !controller.updater.sessionInProgress else { return }
        controller.updater.checkForUpdateInformation()
    }

    /// Sparkle's order of two build numbers: whether `build` comes after `other`.
    nonisolated static func newer(_ build: String, than other: String) -> Bool {
        SUStandardVersionComparator.default.compareVersion(build, toVersion: other) == .orderedDescending
    }
}

/// The channels a build updates on: the releases, and the betas where Get Beta Versions is on (`UpdateChannel`).
final class UpdateDelegate: NSObject, SPUUpdaterDelegate {
    /// Sparkle calls this with the whole feed before it filters the items by channel (`allowedChannels`), so the
    /// default is decided in time for the check that read it.
    func updater(_ updater: SPUUpdater, didFinishLoading appcast: SUAppcast) {
        guard UpdateChannel.chosen == nil else { return }
        let running = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        let newest = UpdateChannel.newestRelease(appcast.items.map { (build: $0.versionString, channel: $0.channel) },
                                                 newer: Updates.newer)
        let on = UpdateChannel.defaultOn(running: running, newestRelease: newest, newer: Updates.newer)
        UpdateChannel.choose(on)
        updatesLog.info("Get Beta Versions \(on ? "on" : "off", privacy: .public) by default: build \(running, privacy: .public), newest release \(newest ?? "none", privacy: .public)")
    }

    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        UpdateChannel.chosen == true ? ["beta"] : []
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
