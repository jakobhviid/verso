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
    /// order Finder sorts names in.
    static func tree(_ paths: [String]) -> ExploreFolderTree {
        let names = nameOrder(paths.flatMap { $0.split(separator: "/").map(String.init) }) { $0.localizedStandardCompare($1) }
        let listed = galleryFolders(paths: paths, names: names)
        let folders = Dictionary(listed.folders.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        func node(_ path: String) -> Self? {
            guard let folder = folders[path] else { return nil }
            let children = folder.subfolders.compactMap(node)
            var node = Self(id: folder.path, children: children.isEmpty ? nil : children, hasPhotos: folder.hasPhotos,
                            coverFrom: folder.coverFrom)
            node.name = folder.name
            return node
        }
        return ExploreFolderTree(start: listed.start, roots: listed.first.compactMap(node))
    }

    /// What its card says it holds: "3 folders · 120 items", either alone; the items once read (`items`), none for a
    /// folder without photos of its own.
    static func facts(subfolders: Int, items: Int?) -> String {
        var facts: [String] = []
        if subfolders == 1 { facts.append(String(localized: "1 folder")) }
        else if subfolders > 1 { facts.append(String(localized: "\(subfolders) folders")) }
        if let items, items == 1 { facts.append(String(localized: "1 item")) }
        else if let items, items > 1 { facts.append(String(localized: "\(items) items")) }
        return facts.joined(separator: " · ")
    }
}

/// The folders the Folders page opens on, and the path above them, empty for the server's top.
struct ExploreFolderTree {
    let start: String
    let roots: [ExploreFolderNode]
}

/// What the server's folders hold, for their cards (ARCHITECTURE.md, "The server's folders"): each folder read whole as
/// the first card that needs it comes into view, summed up by the shared core (how many photos its page shows, its
/// newest three), and kept for the session. Each folder is read once, however many cards show it.
@MainActor @Observable
final class FolderPreviews {
    private var contents: [String: GalleryFolderContents] = [:]
    @ObservationIgnored private var reading: Set<String> = []

    /// What the folder at `path` holds; nil until read.
    func contents(of path: String) -> GalleryFolderContents? { contents[path] }

    /// The photos a card shows of `coverFrom`'s folders, its cover first: what is read so far, in order.
    func photos(from coverFrom: [String]) -> [String] {
        galleryFolderCardPhotos(contents: coverFrom.map { contents[$0] })
    }

    /// Read the folders a card shows, in order, those read before kept.
    func read(_ coverFrom: [String], client: ImmichClient) async {
        for path in coverFrom {
            await read(path, client: client)
        }
    }

    private func read(_ path: String, client: ImmichClient) async {
        guard contents[path] == nil, !reading.contains(path) else { return }
        reading.insert(path)
        defer { reading.remove(path) }
        guard let assets = try? await client.exploreAssets(.folder(path), page: .init()).items else { return }
        contents[path] = galleryFolderContents(photos: assets.map { asset in
            GalleryFolderPhoto(id: asset.id, taken: ImmichDate.parse(asset.localDateTime),
                               hidden: asset.isTrashed || asset.visibility == "locked")
        })
    }
}
