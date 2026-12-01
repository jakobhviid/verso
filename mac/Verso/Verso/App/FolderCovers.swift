import CryptoKit
import Foundation
import Observation

/// The photos the person chose as covers of the server's folders (ARCHITECTURE.md, "The server's folders"), by folder
/// path, for one account. Immich has no place for a folder's cover, so they are kept as smart albums are
/// (SmartAlbums): in iCloud's key-value store, which brings them to the person's other Apple devices, with a copy of
/// them all in the app's defaults (`folderCovers.<user id>`), which works without iCloud; both by the account's user
/// id, the server's own UUID for it, so two accounts never mix.
///
/// In iCloud each folder is a key of its own (`fc.<account>.<path>`, the account a part of the SHA-256 of the defaults'
/// key and the path a part of its own, as iCloud takes keys of at most 64 bytes), its value the path and the photo, and a
/// marker (`fc.<account>.kept`) says the account's covers have been kept there, so none left there reads as all made
/// automatic again, not as none kept yet. A choice writes its own folder's key alone, so two devices choosing covers for
/// two folders never write each other's away; for the same folder the later choice wins.
@MainActor @Observable
final class FolderCovers {
    /// The photo chosen for each folder, by its path.
    private(set) var covers: [String: String] = [:]
    /// Called with the folders whose cover changed, here or on another device, so their cards show it at once.
    @ObservationIgnored var changed: @MainActor (Set<String>) -> Void = { _ in }
    /// The defaults' key, all the account's covers.
    @ObservationIgnored private let key: String
    /// The start of every key of the account's in iCloud: its folders' and its marker's.
    @ObservationIgnored private let cloudPrefix: String
    @ObservationIgnored private let cloud: KeyValueCloud
    @ObservationIgnored private let defaults: UserDefaults

    init(userID: String, cloud: KeyValueCloud? = nil, defaults: UserDefaults = .standard) {
        key = userID.isEmpty ? "" : "folderCovers." + userID
        cloudPrefix = "fc." + Self.hex(key, bytes: 8) + "."
        self.cloud = cloud ?? deviceKeyValueCloud()
        self.defaults = defaults
        guard !key.isEmpty else { return }
        self.cloud.watch { [weak self] in self?.cloudChanged() }
        if let shared = cloudCovers() {
            keep(shared)
        } else if let local = defaults.dictionary(forKey: key) as? [String: String] {
            // Kept here without iCloud: they go up once it is there, each folder to its own key.
            keep(local)
            for (path, cover) in local { upload(path, cover) }
        }
    }

    /// The photo chosen for the folder at `path`; nil for its automatic cover, its newest photo.
    func cover(of path: String) -> String? { covers[path] }

    /// Makes the photo `assetID` the folder's cover.
    func choose(_ assetID: String, for path: String) {
        guard !key.isEmpty, covers[path] != assetID else { return }
        var chosen = covers
        chosen[path] = assetID
        keep(chosen)
        upload(path, assetID)
    }

    /// Gives the folder its automatic cover again, its newest photo.
    func useAutomatic(for path: String) {
        guard !key.isEmpty, covers[path] != nil else { return }
        var chosen = covers
        chosen[path] = nil
        keep(chosen)
        cloud.remove(folderKey(path))
        cloud.set("1", marker)
    }

    /// Another device changed them.
    private func cloudChanged() {
        guard !key.isEmpty, let shared = cloudCovers(), shared != covers else { return }
        keep(shared)
    }

    /// The marker that the account's covers have been kept in iCloud: with it, no folder there means every cover was
    /// made automatic again, not that none were kept yet.
    private var marker: String { cloudPrefix + "kept" }

    /// A folder's key in iCloud: 52 bytes, the path's part 32 hexadecimal digits of its SHA-256.
    private func folderKey(_ path: String) -> String { cloudPrefix + Self.hex(path, bytes: 16) }

    /// The account's covers as iCloud has them; nil where they have never been kept there.
    private func cloudCovers() -> [String: String]? {
        let keys = cloud.keys(withPrefix: cloudPrefix)
        guard !keys.isEmpty else { return nil }
        var covers: [String: String] = [:]
        for key in keys where key != marker {
            guard let value = cloud.string(key),
                  let entry = try? JSONDecoder().decode(Entry.self, from: Data(value.utf8)) else { continue }
            covers[entry.path] = entry.cover
        }
        return covers
    }

    /// One folder's cover to its own key in iCloud, and the marker.
    private func upload(_ path: String, _ cover: String) {
        guard let entry = try? JSONEncoder().encode(Entry(path: path, cover: cover)) else { return }
        cloud.set(String(decoding: entry, as: UTF8.self), folderKey(path))
        cloud.set("1", marker)
    }

    private func keep(_ kept: [String: String]) {
        let paths = Set(kept.keys).union(covers.keys).filter { kept[$0] != covers[$0] }
        covers = kept
        defaults.set(kept, forKey: key)
        if !paths.isEmpty { changed(paths) }
    }

    /// What a folder's key in iCloud holds.
    private struct Entry: Codable {
        let path: String
        let cover: String
    }

    private static func hex(_ text: String, bytes: Int) -> String {
        SHA256.hash(data: Data(text.utf8)).prefix(bytes).map { String(format: "%02x", $0) }.joined()
    }
}
