import Foundation
import Observation
import VersoCore

/// A server folder, as the Folders pages show it on the Mac and the iPhone, from the shared core's tree
/// (`verso_core::folders`; ARCHITECTURE.md, "The server's folders"): its subfolders, whether it holds photos itself,
/// and the folders its card takes its photos from. Two nodes are the same folder when their paths are.
struct ExploreFolderNode: Identifiable, Hashable {
    let id: String
    var name: String
    var children: [ExploreFolderNode]?
    /// It holds photos itself, not only folders.
    var hasPhotos = false
    /// The folders whose photos its card shows, by path, in that order: itself where it holds photos, then its first
    /// subfolders' covers.
    var coverFrom: [String] = []

    init(id: String, children: [ExploreFolderNode]?, hasPhotos: Bool = false, coverFrom: [String] = []) {
        self.id = id
        self.name = URL(fileURLWithPath: id).lastPathComponent
        self.children = children
        self.hasPhotos = hasPhotos
        self.coverFrom = coverFrom
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// The folders the Folders page opens on, and the path above them (empty for the server's top): past the folders
    /// that hold nothing but one folder each, so the first cards are a choice. Each folder's subfolders are in the
    /// order Finder sorts names in, or the other way round for Name Z to A: so a card's photos (`coverFrom`) come from the
    /// subfolders its page shows first, and a card shows what opening it shows.
    static func tree(_ paths: [String], order: FolderOrder = .name) -> ExploreFolderTree {
        let names = nameOrder(paths.flatMap { $0.split(separator: "/").map(String.init) }) { $0.localizedStandardCompare($1) }
        let last = names.values.max() ?? 0
        let ranks = order == .nameReversed ? names.mapValues { last - $0 } : names
        let listed = galleryFolders(paths: paths, names: ranks)
        let folders = Dictionary(listed.folders.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        // Every folder's node, each made once, its subfolders' first.
        var nodes: [String: Self] = [:]
        func node(_ path: String) -> Self? {
            if let made = nodes[path] { return made }
            guard let folder = folders[path] else { return nil }
            let children = folder.subfolders.compactMap(node)
            var node = Self(id: folder.path, children: children.isEmpty ? nil : children, hasPhotos: folder.hasPhotos,
                            coverFrom: folder.coverFrom)
            node.name = folder.name
            nodes[path] = node
            return node
        }
        for folder in listed.folders { _ = node(folder.path) }
        return ExploreFolderTree(start: listed.start, roots: listed.first.compactMap { nodes[$0] }, order: order, paths: paths,
                                 names: names, nodes: nodes)
    }

    /// What its card says it holds: "3 folders · 120 items", either alone; the items once read (`items`), none for a
    /// folder without photos of its own.
    static func facts(subfolders: Int, items: Int?) -> String {
        var facts: [String] = []
        if subfolders > 0 { facts.append(tr(one: "{count} folder", other: "{count} folders", count: subfolders, comment: "How many folders a folder holds, on its card, beside how many items it holds (\"3 folders · 120 items\"). {count} is the number.")) }
        if let items, items > 0 { facts.append(tr(one: "{count} item", other: "{count} items", count: items, comment: "A count of photos and videos together, under an album, a shared link, a map's cluster or a group of similar photos, and inside sentences such as \"Added {items} to the album\". {count} is the number.")) }
        return facts.joined(separator: " · ")
    }
}

/// The folders the Folders page opens on, and the path above them, empty for the server's top; and every folder, which
/// Search finds by name.
struct ExploreFolderTree {
    let start: String
    let roots: [ExploreFolderNode]
    /// The order its folders are in, at every level.
    var order = FolderOrder.name
    /// The server's list the tree was made from, and each name's place in the order of names from A to Z, as the core
    /// takes them: Search lists what it finds in that order, whichever order the cards are in.
    var paths: [String] = []
    var names: [String: UInt32] = [:]
    /// Every folder, by its path.
    var nodes: [String: ExploreFolderNode] = [:]

    /// The folders whose names hold every word of `words`, any case, each before the folders in it, at most `limit`:
    /// Search's folders (ARCHITECTURE.md, "The server's folders"). Found away from the main actor, as a large tree takes
    /// a moment.
    func matching(_ words: String, limit: Int) async -> [ExploreFolderNode] {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, !paths.isEmpty else { return [] }
        let paths = paths
        let names = names
        let found = await Task.detached(priority: .userInitiated) {
            galleryFoldersMatching(paths: paths, names: names, words: words, limit: UInt32(limit))
        }.value
        return found.compactMap { nodes[$0] }
    }
}

/// The order of the Folders pages' cards, at every level (`folders.order`): by name, A to Z or Z to A.
enum FolderOrder: String, CaseIterable, Identifiable {
    case name
    case nameReversed = "name-reversed"

    /// The settings' key, as Linux names it.
    static let key = "folders.order"

    /// The order the settings keep; A to Z where they keep none.
    static func kept(_ defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .name
    }

    var id: Self { self }

    var title: String {
        switch self {
        case .name: tr("Name A to Z", comment: "On the Folders page, in View Options: folders in alphabetical order.")
        case .nameReversed: tr("Name Z to A", comment: "On the Folders page, in View Options: folders in reverse alphabetical order.")
        }
    }
}

/// What the server's folders hold, for their cards (ARCHITECTURE.md, "The server's folders"): each folder read whole as
/// the first card that needs it comes into view, summed up by the shared core (how many photos its page shows, its
/// newest three, the cover the person chose first), and kept for the session. Each folder is read once, however many
/// cards show it; a cover chosen, or made automatic again, sums the folder up again from what was read, so its cards
/// show it at once. It also keeps the server's folders as last read, for the Folders page and Search.
@MainActor @Observable
final class FolderPreviews {
    private var contents: [String: GalleryFolderContents] = [:]
    /// The server's folders, as last read; nil before.
    private(set) var tree: ExploreFolderTree?
    /// The photos directly in each folder read, as the core weighs them, to sum the folder up again with another cover.
    @ObservationIgnored private var photos: [String: [GalleryFolderPhoto]] = [:]
    @ObservationIgnored private var reading: Set<String> = []
    /// The photo chosen as a folder's cover (FolderCovers), by its path.
    @ObservationIgnored private let cover: @MainActor (String) -> String?

    init(cover: @escaping @MainActor (String) -> String? = { _ in nil }) {
        self.cover = cover
    }

    /// What the folder at `path` holds; nil until read.
    func contents(of path: String) -> GalleryFolderContents? { contents[path] }

    /// The photos a card shows of `coverFrom`'s folders, its cover first: what is read so far, in order.
    func photos(from coverFrom: [String]) -> [String] {
        galleryFolderCardPhotos(contents: coverFrom.map { contents[$0] })
    }

    /// Reads the server's folders, and keeps them in the order the settings keep (`folders.order`).
    @discardableResult
    func readTree(client: ImmichClient) async throws -> ExploreFolderTree {
        let read = ExploreFolderNode.tree(try await client.explorePaths(), order: FolderOrder.kept())
        tree = read
        return read
    }

    /// The folders in another order, made again from the list last read, without a request: each card then takes its
    /// photos from the subfolders its page shows first, read by path as before, so a folder read once is not read again.
    func arrange(_ order: FolderOrder) {
        guard let tree, tree.order != order else { return }
        self.tree = ExploreFolderNode.tree(tree.paths, order: order)
    }

    /// A folder as the tree last made has it, its subfolders in the order chosen since it was opened.
    func current(_ node: ExploreFolderNode) -> ExploreFolderNode { tree?.nodes[node.id] ?? node }

    /// Read the folders a card shows, in order, those read before kept.
    func read(_ coverFrom: [String], client: ImmichClient) async {
        for path in coverFrom {
            await read(path, client: client)
        }
    }

    /// The folders whose chosen cover changed, summed up again from what was read, so every card that shows them
    /// shows it.
    func coversChanged(_ paths: Set<String>) {
        for path in paths {
            if let photos = photos[path] { contents[path] = galleryFolderContents(photos: photos, cover: cover(path)) }
        }
    }

    private func read(_ path: String, client: ImmichClient) async {
        guard contents[path] == nil, !reading.contains(path) else { return }
        reading.insert(path)
        defer { reading.remove(path) }
        guard let assets = try? await client.exploreAssets(.folder(path), page: .init()).items else { return }
        let read = assets.map { asset in
            GalleryFolderPhoto(id: asset.id, taken: ImmichDate.parse(asset.localDateTime),
                               hidden: asset.isTrashed || asset.visibility == "locked")
        }
        photos[path] = read
        contents[path] = galleryFolderContents(photos: read, cover: cover(path))
    }
}
