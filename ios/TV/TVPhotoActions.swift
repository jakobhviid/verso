import DeviceDiscoveryUI
import Network
import SwiftUI
import UIKit

// Manage Photos on the Apple TV (ARCHITECTURE.md, "Verso on the Apple TV"), off until Settings turns it on through the
// iPhone: a press and hold on a photo, in a grid or the viewer, opens its menu in the iPhone's order (PhotoActionsMenu):
// Favorite, Add to Album (the albums as Albums orders them, TVAlbumPicker), Archive (Move to Library in the Archive),
// Move to Locked Folder, and Delete at the foot; in the Locked
// Folder, Move Out of the Locked Folder and Delete. Moving to the Locked Folder and deleting ask first. The actions go
// through the TV's second key, which may change and delete photos alone, and in the Locked Folder through its session,
// which the iPhone unlocked; without Manage Photos there is no menu.

/// What a photo's menu does.
enum TVPhotoAction: Hashable {
    case favorite(Bool)
    case addToAlbum(String)
    case archive, unarchive, lock, unlock, delete

    /// Asked first: what takes the photo out of the TV's reach, or towards being gone.
    var asks: Bool { self == .lock || self == .delete }

    var addsToAlbum: Bool {
        if case .addToAlbum = self { true } else { false }
    }
}

/// What a page, and the viewer over it, do once a photo's menu changed it.
enum TVPhotoChange {
    case favorite(String, Bool)
    case removed(String)

    var id: String {
        switch self {
        case .favorite(let id, _), .removed(let id): id
        }
    }
}

/// Where the photos of a page are, which decides their menu.
enum TVPhotoPlace {
    case library, archive, lockedFolder
}

/// A page's photos, which a photo's menu tells of its change: a timeline or a list of results.
@MainActor
protocol TVPhotoPage: AnyObject {
    func apply(_ change: TVPhotoChange)
}

extension EnvironmentValues {
    @Entry var tvPhotoPlace = TVPhotoPlace.library
    /// The page whose photos a menu changes.
    @Entry var tvPhotoPage: (any TVPhotoPage)?
}

/// The change requests, through the second key, or the Locked Folder's session there.
@MainActor
enum TVPhotoActions {
    private struct Update: Encodable {
        let ids: [String]
        var isFavorite: Bool?
        var visibility: String?
    }

    private struct Removal: Encodable {
        let ids: [String]
        let force = false
    }

    /// The change a page and the viewer take, or nil where the photo stays as it was (added to an album).
    static func perform(_ action: TVPhotoAction, on id: String, model: TVModel, place: TVPhotoPlace) async throws -> TVPhotoChange? {
        let client = place == .lockedFolder ? model.client : model.root.changes
        guard let client else {
            throw ImmichError.http(403, tr("Manage Photos is off on this Apple TV.",
                                           comment: "An error shown on the Apple TV when a photo was to be changed with Manage Photos turned off."))
        }
        switch action {
        case .favorite(let on):
            try await client.send("PATCH", "assets", body: Update(ids: [id], isFavorite: on))
            return .favorite(id, on)
        case .addToAlbum(let album):
            try await client.changeAlbumAssets(album, ids: [id])
            return nil
        case .archive: try await client.send("PATCH", "assets", body: Update(ids: [id], visibility: "archive"))
        case .unarchive, .unlock: try await client.send("PATCH", "assets", body: Update(ids: [id], visibility: "timeline"))
        case .lock: try await client.send("PATCH", "assets", body: Update(ids: [id], visibility: "locked"))
        case .delete: try await client.send("DELETE", "assets", body: Removal(ids: [id]))
        }
        return .removed(id)
    }
}

/// One entry of a photo's menu: its title and symbol, what it does, and whether it is in red.
struct TVPhotoMenuEntry {
    let title: String
    let systemImage: String
    /// What it does; nil for Add to Album, which asks for the album first.
    let action: TVPhotoAction?
    var destructive = false

    /// A photo's menu where Manage Photos is on, in the iPhone's order (PhotoActionsMenu); none where it is off.
    @MainActor
    static func entries(for item: TVItem, place: TVPhotoPlace, model: TVModel) -> [TVPhotoMenuEntry] {
        guard model.root.changes != nil else { return [] }
        var entries: [TVPhotoMenuEntry] = []
        switch place {
        case .lockedFolder:
            entries.append(.init(title: tr("Move Out of the Locked Folder", comment: "A menu item on a photo in the Locked Folder that moves it back to the library."),
                                 systemImage: "lock.open", action: .unlock))
        case .library, .archive:
            entries.append(.init(title: item.isFavorite
                                    ? tr("Unfavorite", comment: "A menu item on a photo that takes away its favorite mark.")
                                    : tr("Favorite", context: "verb", comment: "A menu item on a photo that marks it as a favorite."),
                                 systemImage: item.isFavorite ? "heart.slash" : "heart", action: .favorite(!item.isFavorite)))
            entries.append(.init(title: tr("Add to Album\u{2026}", comment: "A menu item on a photo that opens the list of albums to add it to."),
                                 systemImage: "rectangle.stack.badge.plus", action: nil))
            entries.append(place == .archive
                ? .init(title: tr("Move to Library", comment: "A menu item on a photo in the Archive that moves it back to the library."),
                        systemImage: "archivebox", action: .unarchive)
                : .init(title: tr("Archive", context: "verb", comment: "A menu item on a photo that moves it to Immich's Archive, out of the library's view."),
                        systemImage: "archivebox", action: .archive))
            entries.append(.init(title: tr("Move to Locked Folder", comment: "A menu item, and the button that confirms it, that moves the photo into Immich's Locked Folder."), systemImage: "lock", action: .lock))
        }
        entries.append(.init(title: tr("Delete", comment: "A button or menu item that deletes the chosen item or photos; it may ask first."), systemImage: "trash", action: .delete, destructive: true))
        return entries
    }
}

/// What a photo's menu asked for, which its host (TVPhotoRequestsHost) asks about, runs and reports: the grid's menu,
/// from UIKit, and the viewer's, from SwiftUI, alike.
@MainActor @Observable
final class TVPhotoRequests {
    /// An action that asks first, and the photo it is for.
    var asking: (action: TVPhotoAction, item: TVItem)?
    /// The photo Add to Album is choosing an album for.
    var choosingAlbum: TVItem?
    var failure: String?
    /// The album a photo was just added to, said once.
    var added: String?
    /// Runs an action, set by the host from where it stands (the TV's model, the page's photos).
    @ObservationIgnored var run: (TVPhotoAction, TVItem, String?) -> Void = { _, _, _ in }

    /// An entry chosen: asked about first where it takes the photo away, the album chosen first for Add to Album.
    func choose(_ entry: TVPhotoMenuEntry, for item: TVItem) {
        guard let action = entry.action else { return choosingAlbum = item }
        if action.asks { asking = (action, item) } else { run(action, item, nil) }
    }
}

extension EnvironmentValues {
    /// The page's photo menu requests, which its grid's menu sends (TVPhotoGrid).
    @Entry var tvPhotoRequests: TVPhotoRequests?
}

/// The questions, the album sheet and the answers of a photo's menu, and the actions it runs, with the TV's model, the
/// page's place and photos from the environment. `changed` tells the viewer, which keeps its own list of photos.
struct TVPhotoRequestsHost: ViewModifier {
    let requests: TVPhotoRequests
    var changed: (TVPhotoChange) -> Void = { _ in }
    @Environment(TVModel.self) private var model
    @Environment(\.tvPhotoPlace) private var place
    @Environment(\.tvPhotoPage) private var page

    func body(content: Content) -> some View {
        @Bindable var requests = requests
        let asking = requests.asking?.action
        return content
            .onAppear { requests.run = run }
            .onChange(of: place) { requests.run = run }
            .confirmationDialog(asking == .lock
                                ? tr("Move to the Locked Folder?", comment: "The question asked on the Apple TV before a photo is moved to the Locked Folder.")
                                : tr("Delete this photo?", comment: "The question asked on the Apple TV before a photo is deleted."),
                                isPresented: Binding(get: { requests.asking != nil }, set: { if !$0 { requests.asking = nil } }),
                                titleVisibility: .visible) {
                Button(asking == .lock ? tr("Move to Locked Folder", comment: "A menu item, and the button that confirms it, that moves the photo into Immich's Locked Folder.")
                                       : tr("Delete", comment: "A button or menu item that deletes the chosen item or photos; it may ask first."),
                       role: .destructive) {
                    if let (action, item) = requests.asking { run(action, item, nil) }
                }
            } message: {
                Text(asking == .lock
                     ? tr("It leaves this Apple TV, and shows again only in the Locked Folder, opened from your iPhone.",
                          comment: "The message under the question before a photo is moved to the Locked Folder on the Apple TV.")
                     : tr("It goes to Recently Deleted in Immich for 30 days, where your iPhone can restore it.",
                          comment: "The message under the question before a photo is deleted on the Apple TV. Recently Deleted is Immich's trash."))
            }
            .alert(tr("Could Not Change the Photo", comment: "The title of an alert on the Apple TV when a photo's menu action failed; the reason is under it."),
                   isPresented: Binding(get: { requests.failure != nil }, set: { if !$0 { requests.failure = nil } })) {
                Button(tr("OK", comment: "A button that closes a message after it has been read.")) {}
            } message: {
                Text(requests.failure ?? "")
            }
            .alert(requests.added.map {
                       tr("Added to \u{201C}{album}\u{201D}", ["album": $0],
                          comment: "The title of an alert on the Apple TV once a photo was added to an album. {album} is the album's name; keep the quotation marks or use the language's own.")
                   } ?? "",
                   isPresented: Binding(get: { requests.added != nil }, set: { if !$0 { requests.added = nil } })) {
                Button(tr("OK", comment: "A button that closes a message after it has been read.")) {}
            }
            .sheet(item: Binding(get: { requests.choosingAlbum }, set: { requests.choosingAlbum = $0 })) { item in
                TVAlbumPicker { album in run(.addToAlbum(album.id), item, album.albumName) }
            }
    }

    private func run(_ action: TVPhotoAction, _ item: TVItem, _ album: String?) {
        let model = model, place = place, page = page, changed = changed, requests = requests
        Task {
            do {
                if let change = try await TVPhotoActions.perform(action, on: item.id, model: model, place: place) {
                    changed(change)
                    page?.apply(change)
                } else {
                    requests.added = album
                }
            } catch ImmichError.http(403, _) where action.addsToAlbum {
                // A key made before Add to Album may change photos but not albums: turned off and on again, it may.
                requests.failure = tr("This Apple TV may not do that yet. Turn Manage Photos off and on again in Settings to allow it.",
                                      comment: "An alert's message on the Apple TV when its key may change photos but not albums.")
            } catch ImmichError.unauthorized where place != .lockedFolder {
                // The second key was made read-only, or forgotten, on the iPhone: Manage Photos turns itself off. In the
                // Locked Folder a 401 is its session ending, which locks the folder (TVLockedFolderVisit).
                let reason = tr("Manage Photos was turned off on your iPhone.",
                                 comment: "Shown on the Apple TV when the iPhone made its key read-only or forgot it, so photos can no longer be changed here.")
                model.root.stopChanges(reason: reason)
                requests.failure = reason
            } catch {
                requests.failure = error.localizedDescription
            }
        }
    }
}

/// A photo's menu, from a press and hold, where Manage Photos is on, for a SwiftUI view: the viewer's. The grid's comes
/// from UIKit's context menu, with the same entries and its page's host (TVPhotoGrid, TVViewerCover).
struct TVPhotoMenu: ViewModifier {
    let item: TVItem?
    var changed: (TVPhotoChange) -> Void = { _ in }
    @Environment(TVModel.self) private var model
    @Environment(\.tvPhotoPlace) private var place
    @State private var requests = TVPhotoRequests()

    func body(content: Content) -> some View {
        content
            .contextMenu {
                if let item {
                    ForEach(Array(TVPhotoMenuEntry.entries(for: item, place: place, model: model).enumerated()), id: \.offset) { _, entry in
                        Button(entry.title, systemImage: entry.systemImage, role: entry.destructive ? .destructive : nil) {
                            requests.choose(entry, for: item)
                        }
                    }
                }
            }
            .modifier(TVPhotoRequestsHost(requests: requests, changed: changed))
    }
}

/// A request to the iPhone the person chose in the system's picker: the TV's name, what it asks for and its server, and
/// the iPhone's answer (AppleTVSetup on the iPhone).
@MainActor
enum TVPhone {
    static func ask(_ endpoint: NWEndpoint, purpose: String, server: URL) async -> (fields: [String: String]?, error: String?) {
        let connection = NWConnection(to: endpoint, using: .applicationService)
        connection.start(queue: .main)
        let hello = ["name": UIDevice.current.name, "purpose": purpose, "server": server.absoluteString]
        connection.send(content: (try? JSONEncoder().encode(hello)) ?? Data(), completion: .contentProcessed { _ in })
        return await withCheckedContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, _, error in
                connection.cancel()
                let fields = data.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }
                continuation.resume(returning: (fields, error?.localizedDescription))
            }
        }
    }
}

/// Manage Photos in Settings: off, a line on what it allows and Turn On with iPhone, the system's picker; on, how to
/// use it and Turn Off, which asks nothing.
struct TVManagePhotos: View {
    @Environment(TVModel.self) private var tv
    @State private var waiting = false

    var body: some View {
        VStack(spacing: 32) {
            Image(systemName: tv.changes == nil ? "hand.tap" : "checkmark.circle.fill")
                .font(.system(size: 80))
                .foregroundStyle(tv.changes == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
            Text(tr("Manage Photos", comment: "The Apple TV's setting that lets a photo's menu favorite, archive, move or delete it, as a settings row and a page's title.")).font(.title2)
            Text(tv.changes == nil
                 ? tr("Press and hold a photo to favorite, archive or delete it, or move it to the Locked Folder. Your iPhone allows it, with Face ID, and keeps it in Immich until you turn it off.",
                      comment: "The explanation on the Apple TV's Manage Photos page while it is off. Keep Face ID's name.")
                 : tr("On. Press and hold a photo, in a grid or full screen, for its menu.",
                      comment: "The explanation on the Apple TV's Manage Photos page while it is on."))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 1100)
            if tv.changes == nil {
                DevicePicker(.applicationService(name: "verso-tv-setup")) { endpoint in
                    Task { await turnOn(endpoint) }
                } label: {
                    Label(tr("Turn On with iPhone", comment: "The button on the Apple TV that asks a nearby iPhone to turn Manage Photos on."),
                          systemImage: "iphone")
                } fallback: {
                    Text(tr("This Apple TV cannot look for iPhones.", comment: "Shown in place of the button that finds a nearby iPhone, when this Apple TV cannot."))
                } parameters: {
                    .applicationService
                }
                .disabled(waiting)
                if waiting {
                    ProgressView(tr("Waiting for your iPhone", comment: "Shown under a spinner on the Apple TV while it waits for the chosen iPhone to answer."))
                } else if let reason = tv.changesReason {
                    Text(reason).foregroundStyle(.orange).multilineTextAlignment(.center).frame(maxWidth: 1100)
                }
            } else {
                Button(tr("Turn Off", comment: "The button on the Apple TV's Manage Photos page that turns it off."), role: .destructive) {
                    tv.stopChanges()
                }
                Text(tr("Turned off, this Apple TV forgets its key at once. Read Only on your iPhone (Account, Apple TV) deletes it in Immich.",
                        comment: "The line under Turn Off on the Apple TV's Manage Photos page. Read Only, Account and Apple TV name the iPhone's setting and pages."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 1100)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(tr("Manage Photos", comment: "The Apple TV's setting that lets a photo's menu favorite, archive, move or delete it, as a settings row and a page's title."))
    }

    private func turnOn(_ endpoint: NWEndpoint) async {
        guard let server = tv.client?.serverURL else { return }
        waiting = true
        tv.changesReason = nil
        defer { waiting = false }
        let (fields, error) = await TVPhone.ask(endpoint, purpose: "changes", server: server)
        if let key = fields?["changeKey"] {
            tv.allowChanges(key: key)
        } else {
            tv.changesReason = fields?["reason"]
                ?? (fields?["refused"] != nil
                    ? tr("The iPhone did not allow it.", comment: "Shown on the Apple TV when the person refused the request on the iPhone.")
                    : error.map {
                        tr("The iPhone did not answer: {error}", ["error": $0],
                           comment: "Shown on the Apple TV when the chosen iPhone could not be reached. {error} is the system's reason.")
                    } ?? tr("The iPhone did not answer.", comment: "Shown on the Apple TV when the chosen iPhone gave no answer."))
        }
    }
}
