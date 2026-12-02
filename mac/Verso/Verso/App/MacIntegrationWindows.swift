import SwiftUI
import VersoCore

struct MacWindowRoute: Codable, Hashable {
    static let tabbingIdentifier = "Verso.library"
    var instance = UUID()
    var albumID: String?
    var query: String?
    var asTab: Bool?
    var photoID: String? // Widget: open this photo in All Photos.
}

struct MacWindowRoot: View {
    let app: AppModel
    let route: MacWindowRoute?
    var photoOpened: () -> Void = {} // Widget
    var body: some View {
        Group {
            if let services = app.services {
                MacSignedInWindow(services: services, route: route, photoOpened: photoOpened)
                    .id(ObjectIdentifier(services))
            } else { RootView() }
        }
        .modifier(AccountChrome())
        .background(MacWindowConfiguration(asTab: route?.asTab ?? false))
    }
}

struct MacSignedInWindow: View {
    let services: AccountServices
    let route: MacWindowRoute?
    var photoOpened: () -> Void = {} // Widget
    @State private var session: LibrarySession?
    var body: some View {
        Group {
            if let session {
                MainView(initialAlbumID: route?.albumID, initialSearch: route?.query).environment(session)
                    .modifier(WidgetPhotoOpener(session: session, photoID: route?.photoID, opened: photoOpened)) // Widget
            } else { ProgressView() }
        }
        .task { if session == nil { session = LibrarySession(services: services) } }
    }
}

/// Configure only the scene's actual window; never search NSApp.windows for a new panel.
private struct MacWindowConfiguration: NSViewRepresentable {
    let asTab: Bool
    func makeNSView(context: Context) -> NSView { WindowView(asTab: asTab) }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class WindowView: NSView {
        let asTab: Bool
        init(asTab: Bool) { self.asTab = asTab; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.tabbingIdentifier = MacWindowRoute.tabbingIdentifier
            window?.tabbingMode = asTab ? .preferred : .automatic
        }
    }
}

struct MacAlbumWindowMenu: View {
    @Environment(\.openWindow) private var openWindow
    let albumID: String

    var body: some View {
        Button(tr("Open Album in New Window", comment: "An album's menu item that opens it in a new window.")) { openWindow(id: "main", value: MacWindowRoute(albumID: albumID)) }
        Button(tr("Open in New Tab", comment: "An album's menu item that opens it in a new tab of the window.")) { openWindow(id: "main", value: MacWindowRoute(albumID: albumID, asTab: true)) }
    }
}

struct MacIntegrationCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button(tr("New Window", comment: "A File menu item that opens another Verso window.")) { openWindow(id: "main", value: MacWindowRoute()) }
                .keyboardShortcut("n", modifiers: .command)
            Button(tr("New Tab", comment: "A File menu item that opens another tab in the window.")) { openWindow(id: "main", value: MacWindowRoute(asTab: true)) }
                .keyboardShortcut("t", modifiers: .command)
        }
        CommandGroup(after: .windowArrangement) {
            Button(tr("Show Tab Bar", comment: "A Window menu item that shows the window's tab bar.")) { NSApp.keyWindow?.toggleTabBar(nil) }
        }
    }
}

final class MacIntegrationLifecycle: NSObject, NSApplicationDelegate {
    private var cleanupTimer: Timer?

    /// Clicks on the desktop widget arrive as `verso://` URLs. Handling the Apple event
    /// directly stops SwiftUI from opening an extra library window for every click.
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleURL(_:reply:)),
                                                     forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    @objc private func handleURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let text = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue else { return }
        // Finder's Show in Another App…, which Verso Drive's extension hands over by a token in the app's own scheme.
        if let own = Bundle.main.bundleIdentifier?.lowercased(), text.lowercased().hasPrefix(own + "://"), let url = URL(string: text) {
            MainActor.assumeIsolated { FinderShowIn.perform(url) }
            return
        }
        // Crosslink: links from other Immich apps, read and checked when the app shows them.
        if text.lowercased().hasPrefix(Crosslink.scheme + ":") {
            MainActor.assumeIsolated { MacIntegrationRouter.shared.crosslinks.append(text) }
            return
        }
        guard let url = URL(string: text), let link = WidgetFeed.Link(url) else { return }
        MainActor.assumeIsolated { MacIntegrationRouter.shared.widgetLinks.append(link) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        MacSelectAll.install()
        DriveCore.removeStaleRequests() // Finder's Show in Another App… requests no app took
        _ = CrosslinkDirectory.shared // the other apps, found now, so Finder's Show in Another App… has them
        Updates.start()
        // A window opening after Quit Verso Gallery brings the Dock icon and the menus back.
        NotificationCenter.default.addObserver(self, selector: #selector(windowBecameKey(_:)),
                                               name: NSWindow.didBecomeKeyNotification, object: nil)
        AppIconChoice.applyAtLaunch() // the app icon's looks chosen in Settings, in the Dock
        cleanupTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in MacTransferCache.prune() }
        // A widget click can launch the app without a library window, whose view would restore the account.
        Task { await MacIntegrationRouter.shared.app?.restore() } // Widget
        #if DEBUG
        Task { await MacIntegrationRouter.shared.app?.followLaunchArguments() }
        #endif
    }
    /// Quitting disconnects Verso Drive first, unless switched off in Settings (`VersoDrive.disconnectOnQuit`).
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // A drag still under way holds promised originals, which AppKit delivers before quitting and, with no
        // receiver, waits for for ever (issue #2): the drag's pasteboard is emptied first.
        NSPasteboard(name: .drag).clearContents()
        Task {
            await VersoDrive.shared.disconnectForQuit()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    @objc private func windowBecameKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window.styleMask.contains(.titled),
              NSApp.activationPolicy() != .regular else { return }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationWillTerminate(_ notification: Notification) {
        MacQuickLook.shared.dismiss()
        MacTransferCache.prune()
        LockedFolderMedia.sweep()
        MainActor.assumeIsolated { VersoRestart.openAgainIfRequested() } // Settings, General, Language
    }
}
