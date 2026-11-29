// check.py's `smart-albums`: the account's smart albums as SmartAlbums keeps them, through the shared core, in stand-ins
// for iCloud's key-value store and scratch defaults: saved, renamed, refused, deleted, kept for each account apart, read
// on another device, changed by one, two devices each saving one before they have synced and both kept, and kept
// without iCloud until it is there.
import Foundation

/// iCloud's key-value store on one device: what it holds, until `sync` brings another device's keys.
@MainActor final class CloudStandIn: SmartAlbumsCloud {
    var values: [String: String] = [:]
    /// Off: no iCloud account, nothing kept or read.
    var signedIn = true
    private var changed: [@MainActor @Sendable () -> Void] = []

    func string(_ key: String) -> String? { signedIn ? values[key] : nil }
    func set(_ value: String, _ key: String) { if signedIn { values[key] = value } }
    func remove(_ key: String) { if signedIn { values[key] = nil } }
    func keys(withPrefix prefix: String) -> [String] { signedIn ? values.keys.filter { $0.hasPrefix(prefix) } : [] }
    func watch(_ changed: @escaping @MainActor @Sendable () -> Void) { self.changed.append(changed) }

    /// What another device holds arriving, key by key, as iCloud brings it: each key the other's where it wrote last.
    func arrive(from other: CloudStandIn, removed: [String] = []) {
        for (key, value) in other.values { values[key] = value }
        for key in removed { values[key] = nil }
        for call in changed { call() }
    }
}

@main struct SmartAlbumsChecks {
    @MainActor static func main() {
        let suite = "dev.hviid.Verso.SmartAlbumsChecks"
        for name in [suite, suite + ".other", suite + ".fresh"] { UserDefaults().removePersistentDomain(forName: name) }
        let defaults = UserDefaults(suiteName: suite)!
        let cloud = CloudStandIn()
        let user = "6bbe2767-7851-461a-aa2d-afbd3460aa85"
        let key = "smartAlbums." + user

        // Saved: a name and a rule, in name order, each album a key of its own in iCloud, the defaults the whole list.
        let mac = SmartAlbums(userID: user, cloud: cloud, defaults: defaults)
        precondition(mac.albums.isEmpty)
        var videos = SearchQuery()
        videos.mediaType = "VIDEO"; videos.favorites = true; videos.rating = 4; videos.sort = .oldest
        videos.personIDs = ["p1"]; videos.personNames = ["p1": "Ada"]
        videos.takenAfter = Date(timeIntervalSinceReferenceDate: 757_382_400)
        let loved = mac.save(id: nil, name: " Loved videos ", query: videos)
        precondition(loved?.name == "Loved videos" && loved?.query == videos, "\(String(describing: loved))")
        var dogs = SearchQuery()
        dogs.text = "dog"
        precondition(mac.save(id: nil, name: "dogs", query: SmartAlbums.newRule(from: dogs)) != nil)
        precondition(mac.albums.map(\.name) == ["dogs", "Loved videos"])
        precondition(mac.albums[0].query.sort == .newest, "a new smart album is newest first")
        let albumKeys = cloud.values.keys.filter { $0.hasPrefix("sa.") && !$0.hasSuffix(".kept") }
        precondition(albumKeys.count == 2 && albumKeys.allSatisfy { $0.utf8.count <= 64 }, "\(albumKeys)")
        precondition(cloud.values.keys.contains { $0.hasPrefix("sa.") && $0.hasSuffix(".kept") }, "the marker")
        precondition(defaults.string(forKey: key)?.contains("Loved videos") == true, "the defaults' copy")

        // Refused: no name, nothing to look for; the albums stay.
        precondition(mac.save(id: nil, name: "  ", query: videos) == nil)
        var nothing = SearchQuery(); nothing.sort = .newest
        precondition(mac.save(id: nil, name: "Everything", query: nothing) == nil && mac.albums.count == 2)
        precondition(!SmartAlbums.canSave(name: "Everything", query: nothing) && SmartAlbums.canSave(name: "Dogs", query: dogs))

        // Another device of the same person reads them, and a rename there arrives.
        let phoneCloud = CloudStandIn()
        phoneCloud.values = cloud.values
        let iPhone = SmartAlbums(userID: user, cloud: phoneCloud, defaults: UserDefaults(suiteName: suite + ".other")!)
        precondition(iPhone.albums.map(\.name) == ["dogs", "Loved videos"])
        let renamed = iPhone.save(id: loved!.id, name: "Best videos", query: videos)
        precondition(renamed?.id == loved!.id)
        cloud.arrive(from: phoneCloud)
        precondition(mac.albums.map(\.name) == ["Best videos", "dogs"], "\(mac.albums.map(\.name))")
        precondition(defaults.string(forKey: key)?.contains("Best videos") == true, "the defaults' copy follows")

        // Two devices each save one before they have synced: both are kept on both.
        var cats = SearchQuery(); cats.text = "cat"
        var birds = SearchQuery(); birds.text = "bird"
        precondition(mac.save(id: nil, name: "Cats", query: cats) != nil)
        precondition(iPhone.save(id: nil, name: "Birds", query: birds) != nil)
        let macBefore = CloudStandIn(); macBefore.values = cloud.values
        cloud.arrive(from: phoneCloud)
        phoneCloud.arrive(from: macBefore)
        precondition(mac.albums.map(\.name) == ["Best videos", "Birds", "Cats", "dogs"], "\(mac.albums.map(\.name))")
        precondition(iPhone.albums.map(\.name) == mac.albums.map(\.name), "\(iPhone.albums.map(\.name))")

        // A delete on one device removes that album alone on the other.
        let birdsID = mac.albums.first { $0.name == "Birds" }!.id
        mac.delete(birdsID)
        phoneCloud.arrive(from: cloud, removed: phoneCloud.values.keys.filter { $0.hasSuffix(birdsID) })
        precondition(iPhone.albums.map(\.name) == ["Best videos", "Cats", "dogs"], "\(iPhone.albums.map(\.name))")

        // A new device's first album, saved before iCloud has brought the others, does not write them away.
        let freshCloud = CloudStandIn()
        let fresh = SmartAlbums(userID: user, cloud: freshCloud, defaults: UserDefaults(suiteName: suite + ".fresh")!)
        var boats = SearchQuery(); boats.text = "boat"
        precondition(fresh.save(id: nil, name: "Boats", query: boats) != nil)
        cloud.arrive(from: freshCloud)
        freshCloud.arrive(from: cloud)
        precondition(mac.albums.map(\.name) == ["Best videos", "Boats", "Cats", "dogs"], "\(mac.albums.map(\.name))")
        precondition(fresh.albums.map(\.name) == mac.albums.map(\.name), "\(fresh.albums.map(\.name))")

        // Every album deleted: none left, the marker saying so, not none kept yet.
        for album in mac.albums { mac.delete(album.id) }
        precondition(mac.albums.isEmpty)
        let afterAll = SmartAlbums(userID: user, cloud: cloud, defaults: UserDefaults(suiteName: suite + ".other")!)
        precondition(afterAll.albums.isEmpty, "the other device's old copy does not come back: \(afterAll.albums.map(\.name))")

        // Another account's are its own.
        precondition(mac.save(id: nil, name: "Dogs", query: dogs) != nil)
        let other = SmartAlbums(userID: "someone-else", cloud: cloud, defaults: defaults)
        precondition(other.albums.isEmpty)

        // Without iCloud, the defaults' copy shows and changes; once iCloud is there, it goes up, an album a key.
        let offline = CloudStandIn()
        offline.signedIn = false
        let alone = SmartAlbums(userID: user, cloud: offline, defaults: defaults)
        precondition(alone.albums.map(\.name) == ["Dogs"])
        precondition(alone.save(id: nil, name: "Cats", query: cats) != nil && alone.albums.count == 2)
        offline.signedIn = true
        let online = SmartAlbums(userID: user, cloud: offline, defaults: defaults)
        precondition(online.albums.map(\.name) == ["Cats", "Dogs"])
        precondition(offline.values.keys.filter { $0.hasPrefix("sa.") && !$0.hasSuffix(".kept") }.count == 2)

        // Signed out of Verso, no account: nothing kept.
        let none = SmartAlbums(userID: "", cloud: cloud, defaults: defaults)
        precondition(none.save(id: nil, name: "Dogs", query: dogs) == nil)

        for name in [suite, suite + ".other", suite + ".fresh"] { UserDefaults().removePersistentDomain(forName: name) }
        print("smart albums: ok")
    }
}
