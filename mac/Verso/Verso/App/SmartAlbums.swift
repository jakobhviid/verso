import Foundation
import Observation
import VersoCore

/// A smart album: a search kept under a name, its rule the whole `SearchQuery` (words, where they are looked for,
/// filters and order), run again each time the album opens.
struct SmartAlbum: Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var query: SearchQuery

    /// What it looks for, in a line: its words, then each filter as its chip says it.
    var summary: String {
        let words = query.text.isEmpty ? [] : ["“\(query.text)”"]
        return (words + query.chips).joined(separator: " · ")
    }
}

/// What the smart album sheet edits: a new album (`albumID` nil) or one to edit, its name and its rule.
struct SmartAlbumDraft: Identifiable {
    let id = UUID()
    var albumID: String?
    var name: String
    var query: SearchQuery

    /// A new smart album, from a search or from nothing: newest first, unless the search chose an order.
    init(newFrom query: SearchQuery = SearchQuery()) {
        albumID = nil
        name = ""
        self.query = SmartAlbums.newRule(from: query)
    }

    init(editing album: SmartAlbum) {
        albumID = album.id
        name = album.name
        query = album.query
    }
}

/// Where smart albums sync between the person's devices: iCloud's key-value store, or a stand-in in the offline checks.
@MainActor protocol SmartAlbumsCloud: AnyObject {
    func string(_ key: String) -> String?
    func set(_ value: String, _ key: String)
    /// Calls `changed` when another device changed what is kept.
    func watch(_ changed: @escaping @MainActor @Sendable () -> Void)
}

/// iCloud's key-value store, one for the Mac, the iPhone and the iPad (`com.apple.developer.ubiquity-kvstore-identifier`,
/// the team's prefix and `dev.hviid.Verso`). Without iCloud it keeps nothing, and the defaults' copy is what shows.
@MainActor final class ICloudKeyValues: SmartAlbumsCloud {
    private var observer: NSObjectProtocol?

    func string(_ key: String) -> String? { NSUbiquitousKeyValueStore.default.string(forKey: key) }

    func set(_ value: String, _ key: String) { NSUbiquitousKeyValueStore.default.set(value, forKey: key) }

    func watch(_ changed: @escaping @MainActor @Sendable () -> Void) {
        observer = NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                                                          object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { changed() }
        }
        // Asks iCloud for what changed while the app was not running.
        NSUbiquitousKeyValueStore.default.synchronize()
    }
}

/// No iCloud: Verso Dev, a Debug build, is signed without the entitlement (Config/VersoDev.entitlements), so any team's
/// profile signs it, and keeps its smart albums in the defaults alone; syncing is checked with TestFlight's builds.
@MainActor final class NoCloud: SmartAlbumsCloud {
    func string(_ key: String) -> String? { nil }
    func set(_ value: String, _ key: String) {}
    func watch(_ changed: @escaping @MainActor @Sendable () -> Void) {}
}

/// The account's smart albums (ARCHITECTURE.md, "Smart albums"), in name order. Immich has no place for such a rule, so
/// they are kept in iCloud's key-value store, which brings them to the person's other Apple devices, with a copy in the
/// app's defaults that works without iCloud; both by the account's user id, the server's own UUID for it, so two
/// accounts never mix. The shared core reads and changes the list (`smartAlbumsSaved` and the rest), as Linux's window
/// keeps its own.
@MainActor @Observable
final class SmartAlbums {
    /// Settings: whether the albums show smart albums and Search saves them. Off by default.
    static let enabledKey = "albums.smart"
    /// Where they are kept, said where one is made.
    static let keptNote: LocalizedStringResource = "Smart albums are kept in your iCloud, on your Apple devices, not on your Immich server, so Immich's own apps don't show them."

    private(set) var albums: [SmartAlbum] = []
    /// The first photos each album's search finds, by album id, for its card.
    private(set) var covers: [String: [String]] = [:]
    @ObservationIgnored private let key: String
    /// The albums shown, in the form iCloud and the defaults keep them.
    @ObservationIgnored private var stored = ""
    @ObservationIgnored private let cloud: SmartAlbumsCloud
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var coverQueries: [String: SearchQuery] = [:]

    /// iCloud in a release, none in Verso Dev (NoCloud).
    private static var deviceCloud: SmartAlbumsCloud {
        #if DEBUG
        NoCloud()
        #else
        ICloudKeyValues()
        #endif
    }

    init(userID: String, cloud: SmartAlbumsCloud? = nil, defaults: UserDefaults = .standard) {
        key = userID.isEmpty ? "" : smartAlbumsKey(userId: userID)
        self.cloud = cloud ?? Self.deviceCloud
        self.defaults = defaults
        guard !key.isEmpty else { return }
        self.cloud.watch { [weak self] in self?.cloudChanged() }
        if let shared = self.cloud.string(key) {
            keep(smartAlbumsRead(stored: shared), toCloud: false)
        } else if let local = defaults.string(forKey: key) {
            // Kept here without iCloud: they go up once it is there.
            keep(smartAlbumsRead(stored: local), toCloud: true)
        }
    }

    func album(_ id: String) -> SmartAlbum? { albums.first { $0.id == id } }

    /// Saves a smart album: a new one (`id` nil), or the one of `id` with its name and rule replaced. The album saved;
    /// nil when it has no name, nothing to look for, or another device deleted it meanwhile.
    @discardableResult
    func save(id: String?, name: String, query: SearchQuery) -> SmartAlbum? {
        guard !key.isEmpty, let search = try? JSONEncoder().encode(query) else { return nil }
        let saved = smartAlbumsSaved(stored: stored, id: id, name: name, search: String(decoding: search, as: UTF8.self))
        guard let savedID = saved.id else { return nil }
        keep(saved.albums, toCloud: true)
        return album(savedID)
    }

    func delete(_ id: String) {
        guard !key.isEmpty else { return }
        keep(smartAlbumsDeleted(stored: stored, id: id), toCloud: true)
    }

    /// Whether a rule can be saved: a name, and words or a filter to look for.
    nonisolated static func canSave(name: String, query: SearchQuery) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (!query.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !query.chips.isEmpty)
    }

    /// A rule's order for a new smart album: newest first, unless the search chose one.
    nonisolated static func newRule(from query: SearchQuery) -> SearchQuery {
        var rule = query
        rule.text = rule.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if rule.sort == .automatic { rule.sort = .newest }
        return rule
    }

    /// Reads the first three photos an album's search finds, for its card, once for each rule.
    func readCover(_ album: SmartAlbum, client: ImmichClient, smartSearch: Bool) async {
        guard coverQueries[album.id] != album.query else { return }
        coverQueries[album.id] = album.query
        let smart = album.query.mode == .context && smartSearch && !album.query.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        var body = AdvancedSearchRequest(album.query, smart: smart, page: .init(page: 1))
        body.size = 3
        guard let found = try? await client.searchPage(body, smart: smart) else { coverQueries[album.id] = nil; return }
        covers[album.id] = found.items.map(\.id)
    }

    /// Another device changed them.
    private func cloudChanged() {
        guard !key.isEmpty, let shared = cloud.string(key), shared != stored else { return }
        keep(smartAlbumsRead(stored: shared), toCloud: false)
    }

    private func keep(_ kept: KeptSmartAlbums, toCloud: Bool) {
        stored = kept.stored
        albums = kept.albums.compactMap { album in
            (try? JSONDecoder().decode(SearchQuery.self, from: Data(album.search.utf8))).map { SmartAlbum(id: album.id, name: album.name, query: $0) }
        }
        defaults.set(kept.stored, forKey: key)
        if toCloud { cloud.set(kept.stored, key) }
    }
}
