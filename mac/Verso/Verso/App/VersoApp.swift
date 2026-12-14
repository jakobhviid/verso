import SwiftUI

/// Verso's start: the app, or with `--mcp` the stdio server an AI agent starts, which passes its lines to the app
/// (AgentBridge) and shows no window.
@main
enum VersoLaunch {
    static func main() {
        if CommandLine.arguments.contains("--mcp") { AgentBridge.run() }
        VersoRestart.waitForThePrevious() // a restart for another language: the Verso before goes first
        VersoApp.main()
    }
}

struct VersoApp: App {
    @NSApplicationDelegateAdaptor(MacIntegrationLifecycle.self) private var lifecycle
    @State private var app = AppModel()
    @Environment(\.openWindow) private var openWindow

    init() {
        ToolbarRepair.run() // before a window shows its toolbar
        GridLooks.keepFromBefore() // before a grid shows: an install from before keeps its months and newest end
        #if DEBUG
        WelcomeModel.answerForScriptedSignIn()
        #endif
        CoreTransport.install() // the endpoint calls through the shared Rust core
        MacTransferCache.prune() // MacIntegration
        SharingTemporaryFiles.sweep() // Sharing
        Task.detached { UploadMultipart.sweepStale() } // Upload
        ViewerState.pruneClipboard() // Viewer
        LockedFolderMedia.sweep() // Explore
        AgentServer.shared.watch() // AI
    }

    var body: some Scene {
        // Untranslated: the app's name
        WindowGroup("Verso", id: "main", for: MacWindowRoute.self) { route in
            MacWindowRoot(app: app, route: route.wrappedValue, photoOpened: { route.wrappedValue?.photoID = nil })
                .environment(app)
                .frame(minWidth: 760, minHeight: 480)
        }
        .defaultSize(width: 1280, height: 820)
        .windowToolbarStyle(.unified)
        .onChange(of: MacIntegrationRouter.shared.pending, initial: true) { openPendingIntents() }
        .onChange(of: MacIntegrationRouter.shared.widgetLinks, initial: true) { openWidgetLinks() } // Widget
        .onChange(of: MacIntegrationRouter.shared.crosslinks, initial: true) { openCrosslinks() } // Crosslink
        .onChange(of: app.services.map(ObjectIdentifier.init)) {
            CrosslinkReceiver.accountChanged() // Crosslink: links of the account before are dropped
            openPendingIntents(); openWidgetLinks(); openCrosslinks()
        }
        .commands { AppCommands(app: app); AdminCommands(app: app); UploadCommands(app: app); ViewerCommands(); MacIntegrationCommands(); AboutCommands(); WelcomeCommands(); UpdateCommands(); QuitCommands() }

        AdminScene(app: app) // Admin

        ExploreMemoryScene(app: app) // Explore

        WidgetPhotoScene(app: app) // Widget

        Settings {
            AccountSettingsTabs() // Account
                .environment(app)
        }

        VersoMenuBar(app: app) // Verso Drive and the menu bar
    }

    private func openPendingIntents() {
        guard app.services != nil else { return }
        let routes = MacIntegrationRouter.shared.pending
        MacIntegrationRouter.shared.pending.removeAll()
        for route in routes { openWindow(id: "main", value: route) }
    }

    // Crosslink: links wait until the app knows whether it is signed in.
    private func openCrosslinks() {
        let router = MacIntegrationRouter.shared
        guard !router.crosslinks.isEmpty else { return }
        if case .launching = app.phase {
            Task { try? await Task.sleep(for: .milliseconds(300)); openCrosslinks() }
            return
        }
        let links = router.crosslinks
        router.crosslinks.removeAll()
        for link in links {
            CrosslinkReceiver.open(link, app: app) { openWindow(id: "main", value: MacWindowRoute()) }
        }
    }

    // Widget
    private func openWidgetLinks() {
        let router = MacIntegrationRouter.shared
        if router.widgetLinks.contains(.open) {
            router.widgetLinks.removeAll { $0 == .open }
            // Let a window SwiftUI opens at launch appear first, so we don't add a second one.
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                let hasLibrary = NSApp.windows.contains { $0.isVisible && $0.tabbingIdentifier == MacWindowRoute.tabbingIdentifier }
                if !hasLibrary { openWindow(id: "main", value: MacWindowRoute()) }
            }
        }
        guard app.services != nil, !router.widgetLinks.isEmpty else { return }
        let links = router.widgetLinks
        router.widgetLinks.removeAll()
        for link in links {
            switch link {
            case .memory(let id): openWindow(id: "explore-memory", value: id)
            case .photo(let id): openWidgetPhoto(id)
            case .open: break
            }
        }
    }

    /// Opens the photo in All Photos, in the frontmost library window or a new one.
    private func openWidgetPhoto(_ id: String) {
        Task {
            // At launch, the first library window may still be setting up its session.
            for attempt in 0..<10 {
                let window = NSApp.orderedWindows.first {
                    ($0.isVisible || $0.isMiniaturized) && $0.tabbingIdentifier == MacWindowRoute.tabbingIdentifier
                }
                if let window, let session = app.services?.windows.allObjects.first(where: { $0.macWindow === window }) {
                    if window.isMiniaturized { window.deminiaturize(nil) }
                    window.makeKeyAndOrderFront(nil)
                    session.openFromWidget(id) { openWindow(id: "widget-photo", value: id) }
                    return
                }
                if window == nil && attempt >= 4 { break }
                try? await Task.sleep(for: .milliseconds(100))
            }
            openWindow(id: "main", value: MacWindowRoute(photoID: id))
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        Group {
            switch app.phase {
            case .launching: ProgressView().controlSize(.large)
            case .signedOut: LoginView()
            case .signedIn: ProgressView()
            }
        }
        .task { await app.restore() }
    }
}

/// Kept inside the split view's detail column so native sidebar safe areas stay intact.
struct AccountPasswordBanner: ViewModifier {
    @Environment(AppModel.self) private var app
    @State private var changingPassword = false

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) {
            if app.services?.requiresPasswordChange == true {
                HStack {
                    Text(tr("Your server asks you to change your password.", comment: "A banner over the library when the Immich server requires a new password."))
                    Button(tr("Change Password…", comment: "A button or menu item that opens the sheet to change the account's password.")) { changingPassword = true }
                }.padding(8).frame(maxWidth: .infinity).background(.bar)
            }
        }
        .onChange(of: app.services.map(ObjectIdentifier.init)) { changingPassword = false }
        .sheet(isPresented: $changingPassword, onDismiss: { changingPassword = false }) {
            if let services = app.services {
                VStack {
                    AccountSecurityView(session: services)
                    Button(tr("Done", comment: "A button that closes a sheet or ends editing, keeping what was done.")) { changingPassword = false }.padding()
                }.frame(width: 640, height: 650)
            }
        }
    }
}

/// When the server cannot be reached, a banner under each page's header says so, with Try Now, as on Linux
/// (ARCHITECTURE.md, "Verso on the Mac"). What is shown stays, and the page reads itself again once the server answers.
/// When its certificate is refused, the banner says that instead, with Check Certificate…, and the question about it
/// comes by itself once for each certificate (ARCHITECTURE.md, "A certificate of the server's own").
struct ServerUnreachableBanner: ViewModifier {
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) {
            if let services = app.services, let refused = services.refusedCertificate {
                HStack(spacing: 10) {
                    Image(systemName: "lock.trianglebadge.exclamationmark").foregroundStyle(.secondary)
                    Text(tr("{server}'s certificate is not trusted, so Verso does not connect to it.", ["server": refused.host], comment: "A banner over the library when the server's certificate was turned down. {server} is the server's address, as photos.example.org."))
                    Button(tr("Check Certificate…", comment: "A button on the banner about an untrusted certificate: shows the question about it again.")) { services.certificateRefused(asked: true) }
                }
                .padding(8).frame(maxWidth: .infinity).background(.bar)
            } else if let services = app.services, let reason = services.unreachable {
                HStack(spacing: 10) {
                    Image(systemName: "wifi.exclamationmark").foregroundStyle(.secondary)
                    Text(tr("Can't reach {server}. What's shown may be out of date.", ["server": services.client.serverURL.host() ?? services.client.serverURL.absoluteString], comment: "A banner over the library while the Immich server does not answer. {server} is the server's address, as photos.example.org."))
                        .help(reason)
                    if services.checkingReach { ProgressView().controlSize(.small) }
                    Button(tr("Try Now", comment: "A button on the banner while the server does not answer: tries to reach it again at once.")) { Task { await services.checkReach() } }
                        .disabled(services.checkingReach)
                }
                .padding(8).frame(maxWidth: .infinity).background(.bar)
            }
        }
        .sheet(item: question) { question in
            CertificateQuestionSheet(question: question) {
                app.services?.trustCertificate(question)
            }
        }
    }

    private var question: Binding<CertificateQuestion?> {
        Binding(get: { app.services?.certificateQuestion }, set: { app.services?.certificateQuestion = $0 })
    }
}

/// Add Photos… for an empty album or link, the same as long as it is for the same one, so the grid that reads it is
/// not drawn again on every update of its page.
struct GridAddPhotos: Equatable {
    let id: String
    let perform: () -> Void
    static func == (first: GridAddPhotos, second: GridAddPhotos) -> Bool { first.id == second.id }
}

/// A page's own top bar items for its grid, the same while `key` is, so the grid is not drawn again on every update of
/// its page.
struct GridPageControls: Equatable {
    let key: String
    let view: AnyView
    static func == (first: GridPageControls, second: GridPageControls) -> Bool { first.key == second.key }
}

struct AccountChrome: ViewModifier {
    @Environment(AppModel.self) private var app
    func body(content: Content) -> some View {
        content
            .alert(tr("Account Error", comment: "The title of a message when something about the account failed (signing in or out, say)."), isPresented: Binding(get: { app.accountError != nil }, set: { if !$0 { app.accountError = nil } })) {
                Button(tr("OK", comment: "A button that closes a message once it is read.")) { app.accountError = nil }
            } message: { Text(app.accountError ?? "") }
    }
}

// MARK: - Menu commands

struct SearchActions {
    var find: () -> Void
    var filters: () -> Void
}

struct SidebarActions {
    var editing: Binding<Bool>
}

extension EnvironmentValues {
    /// Replaces a grid's empty-page message with a quieter note (a folder that holds only subfolders).
    @Entry var gridEmptyNote: String?
    /// An empty album's or link's page offers Add Photos… under it, for those who may add, as on Linux.
    @Entry var gridEmptyAddPhotos: GridAddPhotos?
    /// The page's own top bar items (an album's Sort and Album menu, say), which the grid shows after its zoom, in a
    /// box of their own (DESIGN.md, "The toolbar's places").
    @Entry var gridPageControls: GridPageControls?
}

extension FocusedValues {
    @Entry var searchActions: SearchActions?
    @Entry var sidebarActions: SidebarActions?
    @Entry var librarySession: LibrarySession?
    @Entry var gridModel: AssetGridModel?
    /// Library's Years, Months and All Photos, while Library is shown.
    @Entry var libraryMode: Binding<LibraryMode>?
    /// While a photo is open, on a server that finds faces.
    @Entry var faceNamesAvailable: Bool?
    /// While a photo is open: ⌘+ and ⌘− zoom it rather than the grid behind it.
    @Entry var photoZoom: PhotoZoomAction?
    /// On a page of cards (Albums, Places, People, Memories, Shared Links): ⌘+ and ⌘− size its cards.
    @Entry var cardSize: CardSizeControl?
    /// On the page of an album the account may add to: File > Import… adds what it imports to the album too.
    @Entry var importAlbum: ImportAlbum?
}

struct AppCommands: Commands {
    let app: AppModel
    @FocusedValue(\.searchActions) private var searchActions
    @FocusedValue(\.sidebarActions) private var sidebarActions
    @FocusedValue(\.gridModel) private var grid
    @FocusedValue(\.libraryMode) private var libraryMode
    @FocusedValue(\.faceNamesAvailable) private var faceNamesAvailable
    @FocusedValue(\.photoZoom) private var photoZoom
    @FocusedValue(\.cardSize) private var cardSize
    @AppStorage(PhotoFaces.shownKey) private var faceNamesShown = false
    @FocusedValue(\.librarySession) private var session
    @AppStorage(MacGridZoom.storageKey) private var gridLevel = MacGridZoom.defaultLevel
    @AppStorage(GridMetrics.aspectRatioKey) private var aspectRatio = false
    @AppStorage("showInspector") private var showInspector = false
    @AppStorage(TimelineRail.shownKey) private var showsDateScroller = true
    @AppStorage(GridMonthHeadings.storageKey) private var monthHeadings = false

    private var overviewShown: Bool { libraryMode.map { $0.wrappedValue != .all } ?? false }

    /// Library's Years, Months or All Photos, with Photos' ⌘1, ⌘2 and ⌘3.
    private func libraryModeItem(_ mode: LibraryMode, key: KeyEquivalent) -> some View {
        Toggle(isOn: Binding(get: { libraryMode?.wrappedValue == mode }, set: { _ in libraryMode?.wrappedValue = mode })) {
            Text(mode.title)
        }
        .keyboardShortcut(key, modifiers: .command)
        .disabled(libraryMode == nil || grid?.viewerID != nil)
    }

    var body: some Commands {
        CommandGroup(after: .appSettings) {
            if session != nil {
                Button(tr("Sign Out…", comment: "A menu item that signs out of the Immich server, after asking.")) { SignOutQuestion.ask(app) }
            }
        }

        CommandGroup(after: .newItem) {
            Button(tr("New Album…", comment: "A File menu item and button that makes a new album, asking for its name.")) { session?.albumActions.newAlbum() }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(session == nil)
        } // Albums

        CommandGroup(after: .importExport) {
            Button(tr("Export Unmodified Original…", comment: "A menu item or tooltip: saves the selected photos' original files in a folder chosen on the Mac.")) {
                if let grid { Exporter.exportOriginals(grid.selectedItems.map(\.id), session: grid.session ?? session) }
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(grid?.selection.isEmpty ?? true)
            Button(tr("Export as JPEG…", comment: "A menu item in the Export submenu of photos and in the File menu: saves the selected photos in a folder chosen on the Mac, HEIC and AVIF photos as JPEG and the others as their original files.")) {
                if let grid { Exporter.exportAsJPEG(grid.selectedItems.map(\.id), session: grid.session ?? session) }
            }
            .disabled(grid?.selection.isEmpty ?? true)
        }

        CommandGroup(after: .textEditing) {
            Button(tr("Find", comment: "An Edit menu item (Command-F) that goes to the search field.")) { searchActions?.find() }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(searchActions == nil)
            Button(tr("Search Filters…", comment: "An Edit menu item that opens the sheet of search filters.")) { searchActions?.filters() }
                .keyboardShortcut("f", modifiers: [.command, .option])
                .disabled(searchActions == nil)
        }

        CommandGroup(after: .pasteboard) {
            Button(tr("Select All Photos", comment: "An Edit menu item that selects every photo in the grid.")) { grid?.selectAll() }
                .keyboardShortcut("a", modifiers: .command)
                .disabled(grid == nil || grid?.viewerID != nil || overviewShown)
            Button(tr("Deselect All", comment: "An Edit menu item that clears the selection.")) { grid?.selection = [] }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(overviewShown || (grid.map { $0.selection.isEmpty || $0.viewerID != nil } ?? true))
        }

        CommandGroup(after: .sidebar) {
            Toggle(tr("Edit Sidebar", comment: "A button or menu item that starts editing the sidebar: which items and sections show, and their order."), isOn: sidebarActions?.editing ?? .constant(false))
                .disabled(sidebarActions == nil)
        }

        CommandGroup(before: .sidebar) {
            libraryModeItem(.years, key: "1")
            libraryModeItem(.months, key: "2")
            libraryModeItem(.all, key: "3")
            Divider()
            // The grid's size, so not while a photo hides the grid; the photo has its own buttons.
            // With a photo open, the photo zooms, as in Photos; the grid behind it doesn't. Not with a video open.
            // On a card page, the next size that changes how many cards fit in a line, as its − and + (`CardSize`).
            // On a photo grid one level a press (`MacGridZoom`), none past either end, and none in Years and Months.
            let cards = grid == nil && photoZoom == nil ? cardSize : nil
            let levels = grid?.viewerID == nil && photoZoom == nil && cards == nil && !overviewShown ? grid?.zoomLevels ?? [] : []
            let larger = MacGridZoom.step(from: gridLevel, by: -1, in: levels)
            let smaller = MacGridZoom.step(from: gridLevel, by: 1, in: levels)
            Button(tr("Zoom In", comment: "In a photo grid's toolbar: shows larger photos, fewer of them.")) {
                if let photoZoom { photoZoom.zoom(.zoomIn) }
                else if let cards { if let larger = cards.larger { cards.size.wrappedValue = larger } }
                else if larger != nil { MacGridZoom.stepKept(by: -1, in: grid?.zoomLevels ?? []) }
            }
                .keyboardShortcut("+", modifiers: .command)
                .disabled(photoZoom == nil && (cards.map { $0.larger == nil } ?? (larger == nil)))
            Button(tr("Zoom Out", comment: "In a photo grid's toolbar: shows smaller photos, more of them.")) {
                if let photoZoom { photoZoom.zoom(.zoomOut) }
                else if let cards { if let smaller = cards.smaller { cards.size.wrappedValue = smaller } }
                else if smaller != nil { MacGridZoom.stepKept(by: 1, in: grid?.zoomLevels ?? []) }
            }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(photoZoom == nil && (cards.map { $0.smaller == nil } ?? (smaller == nil)))
            Button(aspectRatio ? tr("Show Square Photos", comment: "A toolbar button and its tooltip: shows the grid's photos as squares, cropped.") : tr("Show Aspect Ratio", comment: "A toolbar button and its tooltip: shows the grid's photos whole, in their own shapes.")) { aspectRatio.toggle() }
            Button(monthHeadings ? tr("Hide Month Headings", comment: "A View menu item that stops starting each month on a row of its own.") : tr("Show Month Headings", comment: "A View menu item that starts each month of a photo grid on a row of its own under its name.")) { monthHeadings.toggle() }
            Button(showsDateScroller ? tr("Hide Date Scroller", comment: "The tooltip of the Date Scroller switch while it is on.") : tr("Show Date Scroller", comment: "The tooltip of the Date Scroller switch while it is off; also a menu item in the View menu.")) { showsDateScroller.toggle() }
            Divider()
            Button(tr("Refresh", comment: "A View menu item that reads the page again from the server.")) {
                if let session = session {
                    session.metadata.revision += 1
                    session.invalidateGrids()
                    Task { await session.services.taggedPhotos.refresh() }
                }
                if let grid { Task { await grid.reload() } }
            }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(grid == nil)
            Divider()
            Button(faceNamesShown ? tr("Hide Face Names", comment: "A View menu item that hides the names on the faces in the viewer.") : tr("Show Face Names", comment: "A View menu item that shows names on the faces in the viewer, as Photos has it.")) { faceNamesShown.toggle() } // Photos' View menu
                .disabled(faceNamesAvailable != true)
            Button(showInspector ? tr("Hide Info", comment: "A View menu item that hides the panel of the photo's details.") : tr("Show Info", comment: "A View menu item that shows the panel of the photo's details.")) { showInspector.toggle() }
                .keyboardShortcut("i", modifiers: .command)
            Divider()
        }

        CommandMenu(tr("Image", comment: "The name of a menu in the menu bar with what can be done to the selected photos, as Photos has an Image menu.")) {
            // A Locked Folder grid has its own session, with its own client.
            if let session = grid?.session ?? session {
                let metadataIDs = grid?.viewerID.map { [$0] } ?? Array(grid?.selection ?? [])
                MetadataMenuItems(ids: metadataIDs, canEditImage: true, menuBarShortcuts: true)
                    .environment(session)
                    .disabled(grid?.canMutate(metadataIDs) != true || session.metadata.busy)
                Divider()
            }
            let ids = grid?.viewerID.map { [$0] } ?? grid?.selectedItems.map(\.id) ?? []
            if grid?.source == .locked {
                Button(tr("Remove from Locked Folder", comment: "A menu item that moves photos out of Immich's Locked Folder, back into the library.")) { if let grid { Task { await grid.removeFromLockedFolder(ids) } } }
                    .disabled(grid?.canMutate(ids) != true) // Explore
            } else {
                if let session = session { AlbumSelectionMenu(session: session, model: grid, ids: ids, menuBarShortcuts: true) } // Albums
                if session != nil, grid?.source != .trash { WidgetChosenMenuItem(ids: ids) } // Widget
                Button(tr("Move to Locked Folder", comment: "A menu item that moves the photo into Immich's Locked Folder, which only a PIN code opens.")) { if let grid { Task { await grid.moveToLockedFolder(ids) } } }
                    .disabled(grid?.canMoveToLockedFolder(ids) != true) // Explore
            }
            // "." and ⌘⌫ are handled by the grid/viewer so they don't steal keys from text fields.
            Button(tr("Favorite (.)", comment: "An Image menu item that marks the selected photos as favorites, or unmarks them. Keep (.), the key that does it.")) { if let grid { Task { await grid.toggleFavorite(ids) } } }
                .disabled(grid?.canMutate(ids) != true)
            if grid?.source != .locked {
                // By the photos chosen, as in the right-click: an archived photo in an album or a search comes out of the
                // Archive, and some of each have both, ⌘L archiving the rest. With none chosen, by the page.
                let archived = grid?.archivedCount(ids) ?? 0
                let allArchived = ids.isEmpty ? grid?.source == .archive : archived == ids.count
                if !allArchived {
                    Button(tr("Archive Selected Photos", comment: "A menu item that moves the selected photos into Immich's Archive, hidden from the library.")) { if let grid { Task { await grid.setArchived(ids, true) } } }
                        .keyboardShortcut("l", modifiers: .command) // Photos' Hide
                        .disabled(ids.isEmpty || grid?.canMutate(ids) != true)
                }
                if allArchived || archived > 0 {
                    let unarchive = Button(tr("Unarchive", comment: "A menu item that takes photos out of Immich's Archive, back into the library.")) { if let grid { Task { await grid.setArchived(ids, false) } } }
                        .disabled(ids.isEmpty || grid?.canMutate(ids) != true)
                    if allArchived { unarchive.keyboardShortcut("l", modifiers: .command) } else { unarchive }
                }
            }
        }
    }
}
