// The tools an AI agent runs in Verso (AgentServer; the names and what each does are the shared core's,
// `verso_core::mcp::TOOLS`). Each does what a person does in the window, through the same paths: choosing a page in the
// sidebar, opening a photo as a double click does, the zoom keys' motion. None changes the library.

import AppKit
import OSLog
import ScreenCaptureKit
import SwiftUI
import VersoCore

/// What the tools reach: the main window that last showed (its page and how to choose another, its session, and
/// Settings), and the photo grid it shows.
@MainActor final class AgentControl {
    static let shared = AgentControl()

    struct MainWindow {
        let selection: Binding<SidebarItem?>
        weak var session: LibrarySession?
        let openSettings: OpenSettingsAction
    }

    private(set) var main: MainWindow?
    private(set) weak var grid: AssetGridModel?
    private(set) weak var cellFrames: ViewerCellFrames?

    func shown(selection: Binding<SidebarItem?>, session: LibrarySession, openSettings: OpenSettingsAction) {
        main = MainWindow(selection: selection, session: session, openSettings: openSettings)
    }

    func shown(grid: AssetGridModel, cellFrames: ViewerCellFrames) {
        self.grid = grid
        self.cellFrames = cellFrames
    }

    /// A page without a grid of photos shows now, unless another grid showed meanwhile. By the view's own cell frames,
    /// not its model: a grid shown again has the same model, and its view before goes after the next one came.
    func hidden(cellFrames: ViewerCellFrames) {
        guard self.cellFrames === cellFrames else { return }
        self.grid = nil
        self.cellFrames = nil
    }
}

/// A setting an agent reads and, where allowed, changes: Verso's own, on this Mac.
private struct AgentSetting {
    enum Kind: String { case bool, number, choice }
    let key: String
    let title: String
    let kind: Kind
    let standard: Any
    var changeable = true
    /// What a number may be, as its control in Settings allows; a value outside it is refused.
    var range: ClosedRange<Double>? = nil
    /// What a choice may be.
    var choices: [String] = []
}

@MainActor enum AgentTools {
    private static var settings: [AgentSetting] {
        [
            AgentSetting(key: TaggedPhotos.shownKey, title: "Show Tags on Photos", kind: .bool, standard: false), // Untranslated: AI agents' tools answer in English
            AgentSetting(key: HDRPhotos.enabledKey, title: "Show Photos in High Dynamic Range", kind: .bool, standard: true), // Untranslated: AI agents' tools answer in English
            AgentSetting(key: GridSpaceKey.opensPhotoKey, title: "Space Opens the Photo", kind: .bool, standard: true), // Untranslated: AI agents' tools answer in English
            AgentSetting(key: WheelScroll.multiplierKey, title: "Mouse Wheel Speed", kind: .number, standard: WheelScroll.defaultMultiplier, // Untranslated: AI agents' tools answer in English
                         range: 1...8),
            AgentSetting(key: SmartAlbums.enabledKey, title: "Smart Albums", kind: .bool, standard: false), // Untranslated: AI agents' tools answer in English
            AgentSetting(key: VersoMenuBar.shownKey, title: "Show the Menu Bar Icon", kind: .bool, standard: true), // Untranslated: AI agents' tools answer in English
            AgentSetting(key: VersoMenuBar.colourKey, title: "Show the Menu Bar Icon in Color", kind: .bool, standard: false), // Untranslated: AI agents' tools answer in English
            AgentSetting(key: MacGridZoom.storageKey, title: "Grid Zoom Level", kind: .choice, standard: MacGridZoom.defaultLevel.rawValue, // Untranslated: AI agents' tools answer in English
                         choices: MacGridZoom.all.map(\.rawValue)),
            AgentSetting(key: AgentServer.enabledKey, title: "Let AI Agents Use Verso", kind: .bool, standard: false, changeable: false), // Untranslated: AI agents' tools answer in English
            AgentSetting(key: AgentServer.picturesKey, title: "Allow Pictures of Verso's Windows", kind: .bool, standard: true, changeable: false), // Untranslated: AI agents' tools answer in English
            AgentSetting(key: AgentServer.settingsKey, title: "Allow Changing Verso's Settings", kind: .bool, standard: false, changeable: false), // Untranslated: AI agents' tools answer in English
        ]
    }

    private static var control: AgentControl { .shared }

    /// Runs `tool` with its `arguments` (a JSON object) and answers the request `id` with its result.
    static func run(_ tool: String, arguments: String, id: String) async -> String {
        let arguments = (try? JSONSerialization.jsonObject(with: Data(arguments.utf8))) as? [String: Any] ?? [:]
        do {
            switch tool {
            case "screenshot":
                let (png, words) = try await screenshot(window: arguments["window"] as? String ?? "main")
                return mcpPictureResult(id: id, png: png, words: words)
            default:
                return mcpTextResult(id: id, words: try await words(for: tool, arguments), failed: false)
            }
        } catch {
            return mcpTextResult(id: id, words: (error as? AgentRefusal)?.reason ?? error.localizedDescription, failed: true)
        }
    }

    private static func words(for tool: String, _ arguments: [String: Any]) async throws -> String {
        switch tool {
        case "get_state": return json(state())
        case "navigate": return try await navigate(page: arguments["page"] as? String ?? "", id: arguments["id"] as? String)
        case "list_items": return try json(items(limit: arguments["limit"] as? Int ?? 50, offset: arguments["offset"] as? Int ?? 0))
        case "open_photo": return try await openPhoto(id: arguments["id"] as? String, index: arguments["index"] as? Int)
        case "close_photo": return try await closePhoto()
        case "zoom_grid": return try await zoom(step: arguments["step"] as? Int ?? 0)
        case "open_settings": return try await openSettings(page: arguments["page"] as? String ?? "")
        case "get_settings": return json(settings.map(describe))
        case "set_setting": return try setSetting(arguments["key"] as? String ?? "", to: arguments["value"] as? String ?? "")
        case "get_log": return try log(lines: arguments["lines"] as? Int ?? 100)
        default: throw AgentRefusal("Verso on the Mac has no tool \(tool).")
        }
    }

    // MARK: Looking

    private static func state() -> [String: Any] {
        let session = control.main?.session
        // Verso's windows, not the menu bar's item or panels.
        let windows = NSApp.windows.filter { $0.isVisible && $0.styleMask.contains(.titled) }.map { window -> [String: Any] in
            ["kind": kind(of: window), "title": window.title, "width": Int(window.frame.width), "height": Int(window.frame.height),
             "key": window.isKeyWindow, "fullScreen": window.styleMask.contains(.fullScreen)]
        }
        var state: [String: Any] = [
            "version": AgentServer.version,
            "platform": "macOS " + ProcessInfo.processInfo.operatingSystemVersionString,
            "signedIn": session != nil,
            "windows": windows,
            "gridLevel": gridLevel.rawValue,
        ]
        if let session {
            state["server"] = session.client.serverURL.host() ?? session.client.serverURL.absoluteString
            state["user"] = session.user?.name ?? ""
        }
        if let selection = control.main?.selection.wrappedValue { state["page"] = name(of: selection) }
        if let grid = control.grid {
            state["viewer"] = grid.viewerID ?? NSNull()
            state["selected"] = grid.selection.count
        }
        return state
    }

    private static func kind(of window: NSWindow) -> String {
        let identifier = window.identifier?.rawValue ?? ""
        if identifier.hasPrefix("main") { return "main" }
        if identifier.localizedCaseInsensitiveContains("settings") { return "settings" }
        return identifier.isEmpty ? "other" : identifier
    }

    private static func name(of item: SidebarItem) -> String {
        switch item {
        case .library: "library"
        case .favorites: "favorites"
        case .videos: "videos"
        case .people: "people"
        case .albums: "albums"
        case .archive: "archive"
        case .trash: "trash"
        case .album(let id): "album:\(id)"
        case .search: "search"
        case .sharedLinks: "shared-links"
        case .partners: "partners"
        case .partner(let id): "partner:\(id)"
        case .duplicates: "duplicates"
        case .largeFiles: "large-files"
        case .geolocation: "geolocation"
        case .explore(let page): String(describing: page)
        }
    }

    private static func items(limit: Int, offset: Int) throws -> [[String: Any]] {
        guard let main = control.main else { throw AgentRefusal("No main window shows.") }
        let selection = main.selection.wrappedValue ?? .library
        if selection == .albums, let session = main.session {
            return session.albums.dropFirst(offset).prefix(limit).enumerated().map { place, album in
                ["index": offset + place, "id": album.id, "name": album.albumName, "items": album.assetCount, "shared": album.shared]
            }
        }
        guard let grid = control.grid else { throw AgentRefusal("This page lists nothing list_items reads: open a page of photos, or Albums.") }
        let formatter = ISO8601DateFormatter()
        let photos = grid.sections.flatMap { $0.assets ?? [] }
        return photos.dropFirst(offset).prefix(limit).enumerated().map { place, photo in
            ["index": offset + place, "id": photo.id, "date": photo.date.map(formatter.string) ?? "", "video": photo.isVideo,
             "favorite": photo.isFavorite]
        }
    }

    // MARK: Moving about

    private static func navigate(page: String, id: String?) async throws -> String {
        guard let main = control.main else { throw AgentRefusal("No main window shows. Is Verso signed in?") }
        let simple: [String: SidebarItem] = [
            "library": .library, "favorites": .favorites, "videos": .videos, "albums": .albums, "people": .people,
            "archive": .archive, "trash": .trash, "shared-links": .sharedLinks, "partners": .partners, "search": .search,
            "map": .explore(.map), "places": .explore(.places), "memories": .explore(.memories), "tags": .explore(.tags),
            "folders": .explore(.folders),
        ]
        if let item = simple[page] {
            main.selection.wrappedValue = item
        } else if page == "album", let id {
            main.selection.wrappedValue = .album(id)
        } else if page == "person", let id, let session = main.session {
            NotificationCenter.default.post(name: .crosslinkShow, object: session, userInfo: ["item": Crosslink.Item.person(id)])
        } else {
            throw AgentRefusal("Verso has no page \(page)\(id == nil ? "" : " with id \(id!)"): see navigate's description.")
        }
        try await settle()
        if let grid = control.grid, grid.state == .loaded {
            return "\(page) shows, with \(grid.sections.flatMap { $0.assets ?? [] }.count) photos loaded."
        }
        return "\(page) shows."
    }

    /// Waits for the window to show what was chosen, and for a grid's photos to load, up to ten seconds.
    private static func settle() async throws {
        try await Task.sleep(for: .milliseconds(400))
        for _ in 0..<40 {
            guard let grid = control.grid, grid.state == .loading else { return }
            try await Task.sleep(for: .milliseconds(250))
        }
    }

    private static func openPhoto(id: String?, index: Int?) async throws -> String {
        guard let grid = control.grid else { throw AgentRefusal("No grid of photos shows.") }
        let photos = grid.sections.flatMap { $0.assets ?? [] }
        guard let photo = id.flatMap({ id in photos.first { $0.id == id } }) ?? index.flatMap({ photos.indices.contains($0) ? photos[$0] : nil }) else {
            throw AgentRefusal("No such photo on the page shown: give an id or an index from list_items.")
        }
        let square = control.cellFrames?.frame(of: photo.id)
        let content = control.cellFrames?.content
        grid.open(photo.id)
        // The photo's motion out of its square, then the viewer at rest.
        try await Task.sleep(for: .milliseconds(900))
        var answer: [String: Any] = ["opened": photo.id, "viewer": grid.viewerID ?? NSNull()]
        if let square {
            answer["squareFrame"] = ["x": square.minX, "y": square.minY, "width": square.width, "height": square.height,
                                "space": "the page's content, from its top left, in points"]
        }
        if let content {
            // Where the viewer's photo, and the motion out of the square, lie in the same space.
            answer["contentFrame"] = ["x": content.minX, "y": content.minY, "width": content.width, "height": content.height]
        }
        return json(answer)
    }

    private static func closePhoto() async throws -> String {
        guard let grid = control.grid, grid.viewerID != nil else { throw AgentRefusal("No photo is open.") }
        grid.viewerID = nil
        try await Task.sleep(for: .milliseconds(900))
        return "The viewer closed." // Untranslated: AI agents' tools answer in English
    }

    /// The grid's zoom level kept: 3, 5, 7 or 9 a row, dense or densest.
    private static var gridLevel: GridLevel {
        UserDefaults.standard.string(forKey: MacGridZoom.storageKey).flatMap(GridLevel.init(rawValue:)) ?? MacGridZoom.defaultLevel
    }

    /// One level in (1, larger photos) or out (-1), as ⌘+ and ⌘− step, through the levels the grid shown offers.
    private static func zoom(step: Int) async throws -> String {
        guard step == 1 || step == -1 else { throw AgentRefusal("step is 1 or -1.") }
        let level = gridLevel
        let levels = control.grid.map(\.zoomLevels).flatMap { $0.isEmpty ? nil : $0 } ?? MacGridZoom.all
        guard let next = MacGridZoom.step(from: level, by: -step, in: levels) else {
            return "The grid is at its \(step > 0 ? "largest" : "smallest") photos already." // Untranslated: AI agents' tools answer in English
        }
        UserDefaults.standard.set(next.rawValue, forKey: MacGridZoom.storageKey)
        try await Task.sleep(for: .milliseconds(900))
        return "The grid is at level \(next.rawValue) now (from \(level.rawValue)): 3, 5, 7 and 9 are photos a row, dense and densest the two smallest." // Untranslated: AI agents' tools answer in English
    }

    private static func openSettings(page: String) async throws -> String {
        let tabs = ["general": "general", "appearance": "appearance", "account": "account", "immich-features": "preferences",
                    "verso-drive": "drive", "other-apps": "crosslink", "ai": "ai"]
        guard let tab = tabs[page] else { throw AgentRefusal("Settings has no page \(page): \(tabs.keys.sorted().joined(separator: ", ")).") }
        guard let main = control.main else { throw AgentRefusal("No main window shows.") }
        UserDefaults.standard.set(tab, forKey: AccountSettingsTabs.selectionKey)
        main.openSettings()
        try await Task.sleep(for: .milliseconds(600))
        return "Settings shows \(page)." // Untranslated: AI agents' tools answer in English
    }

    // MARK: Settings

    private static func describe(_ setting: AgentSetting) -> [String: Any] {
        var described: [String: Any] = ["key": setting.key, "title": setting.title, "kind": setting.kind.rawValue,
                                        "value": UserDefaults.standard.object(forKey: setting.key) ?? setting.standard,
                                        "changeable": setting.changeable]
        if !setting.choices.isEmpty { described["choices"] = setting.choices }
        return described
    }

    private static func setSetting(_ key: String, to value: String) throws -> String {
        guard let setting = settings.first(where: { $0.key == key }) else { throw AgentRefusal("No setting \(key): see get_settings.") }
        guard setting.changeable else { throw AgentRefusal("AI's own settings are the person's to change, in Settings, AI.") }
        switch setting.kind {
        case .bool:
            guard let on = ["true": true, "false": false, "1": true, "0": false, "on": true, "off": false][value.lowercased()] else {
                throw AgentRefusal("\(key) is true or false.")
            }
            UserDefaults.standard.set(on, forKey: key)
        case .number:
            // A number the grid or the wheel cannot take (not finite, or out of the control's range) is refused, as a
            // kept one would break them at every launch.
            guard let number = Double(value), number.isFinite, setting.range.map({ $0.contains(number) }) ?? true else {
                let range = setting.range.map { " from \($0.lowerBound.formatted()) to \($0.upperBound.formatted())" } ?? ""
                throw AgentRefusal("\(key) is a number\(range).")
            }
            UserDefaults.standard.set(number, forKey: key)
        case .choice:
            guard setting.choices.contains(value) else {
                throw AgentRefusal("\(key) is one of \(setting.choices.joined(separator: ", ")).")
            }
            UserDefaults.standard.set(value, forKey: key)
        }
        return json(describe(setting))
    }

    // MARK: The log

    private static func log(lines: Int) throws -> String {
        // The store of this process alone: this run's lines.
        let store = try OSLogStore(scope: .currentProcessIdentifier)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withTime, .withColonSeparatorInTime, .withFractionalSeconds]
        let entries = try store.getEntries().compactMap { $0 as? OSLogEntryLog }
            .filter { $0.subsystem.hasPrefix("dev.hviid.Verso") }
            .suffix(lines)
            .map { "\(formatter.string(from: $0.date)) \($0.category): \($0.composedMessage)" }
        return entries.isEmpty ? "Verso has logged nothing in this run." : entries.joined(separator: "\n") // Untranslated: AI agents' tools answer in English
    }

    // MARK: Pictures

    /// A picture of one of Verso's windows as it shows, at its size in points: ScreenCaptureKit's content of the app
    /// itself, which needs no permission.
    private static func screenshot(window name: String) async throws -> (Data, String) {
        guard let window = NSApp.windows.first(where: { $0.isVisible && kind(of: $0) == name }) else {
            throw AgentRefusal("No \(name) window shows\(name == "settings" ? ": open_settings opens it" : "").")
        }
        let content = try await SCShareableContent.currentProcess
        guard let shown = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else {
            throw AgentRefusal("The \(name) window is not on the screen (minimised, or on another Space).")
        }
        let configuration = SCStreamConfiguration()
        configuration.width = Int(shown.frame.width)
        configuration.height = Int(shown.frame.height)
        configuration.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: shown),
                                                               configuration: configuration)
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw AgentRefusal("The picture could not be made.")
        }
        return (png, "Verso's \(name) window, \(image.width) by \(image.height) points.")
    }

    private static func json(_ value: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}

/// A tool that cannot do what it was asked, and why, as the agent reads it.
struct AgentRefusal: Error {
    let reason: String
    init(_ reason: String) { self.reason = reason }
}
