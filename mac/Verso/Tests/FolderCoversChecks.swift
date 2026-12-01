// check.py's `folder-covers`: the photos chosen as folders' covers as FolderCovers keeps them, in stand-ins for iCloud's
// key-value store and scratch defaults: chosen, changed, made automatic again, kept for each account apart, read on
// another device, changed by one, two devices each choosing a cover for another folder before they have synced and both
// kept, and kept without iCloud until it is there; and the folders whose cover changed said each time, so their cards
// show it at once.
import Foundation

/// iCloud's key-value store on one device: what it holds, until `arrive` brings another device's keys.
@MainActor final class CloudStandIn: KeyValueCloud {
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

@main struct FolderCoversChecks {
    @MainActor static func main() {
        let suite = "dev.hviid.Verso.FolderCoversChecks"
        for name in [suite, suite + ".other", suite + ".fresh"] { UserDefaults().removePersistentDomain(forName: name) }
        let defaults = UserDefaults(suiteName: suite)!
        let cloud = CloudStandIn()
        let user = "6bbe2767-7851-461a-aa2d-afbd3460aa85"
        let key = "folderCovers." + user
        let trip = "/data/library/Trips/Rome 2024 with a name long enough to make a key longer than iCloud takes"
        let family = "/data/library/Family"

        // Chosen: a key of its own for each folder in iCloud, at most 64 bytes, the defaults all of them; the folder said.
        let mac = FolderCovers(userID: user, cloud: cloud, defaults: defaults)
        var said: [Set<String>] = []
        mac.changed = { said.append($0) }
        precondition(mac.covers.isEmpty && mac.cover(of: trip) == nil)
        mac.choose("photo-1", for: trip)
        mac.choose("photo-2", for: family)
        precondition(mac.cover(of: trip) == "photo-1" && mac.cover(of: family) == "photo-2")
        precondition(said == [[trip], [family]], "\(said)")
        let folderKeys = cloud.values.keys.filter { $0.hasPrefix("fc.") && !$0.hasSuffix(".kept") }
        precondition(folderKeys.count == 2 && folderKeys.allSatisfy { $0.utf8.count <= 64 }, "\(folderKeys)")
        precondition(cloud.values.keys.contains { $0.hasPrefix("fc.") && $0.hasSuffix(".kept") }, "the marker")
        precondition((defaults.dictionary(forKey: key) as? [String: String]) == [trip: "photo-1", family: "photo-2"], "the defaults' copy")
        // The same photo again changes nothing, and says nothing.
        mac.choose("photo-1", for: trip)
        precondition(said.count == 2)

        // Another device of the same person reads them, and a change there arrives, said for that folder alone.
        let phoneCloud = CloudStandIn()
        phoneCloud.values = cloud.values
        let iPhone = FolderCovers(userID: user, cloud: phoneCloud, defaults: UserDefaults(suiteName: suite + ".other")!)
        precondition(iPhone.covers == mac.covers)
        iPhone.choose("photo-3", for: trip)
        cloud.arrive(from: phoneCloud)
        precondition(mac.cover(of: trip) == "photo-3" && mac.cover(of: family) == "photo-2")
        precondition(said.last == [trip], "\(said)")
        precondition((defaults.dictionary(forKey: key) as? [String: String])?[trip] == "photo-3", "the defaults' copy follows")

        // Two devices each choose a cover for another folder before they have synced: both are kept on both.
        let videos = "/data/library/Videos"
        let pets = "/data/library/Pets"
        mac.choose("photo-4", for: videos)
        iPhone.choose("photo-5", for: pets)
        let macBefore = CloudStandIn(); macBefore.values = cloud.values
        cloud.arrive(from: phoneCloud)
        phoneCloud.arrive(from: macBefore)
        precondition(mac.cover(of: videos) == "photo-4" && mac.cover(of: pets) == "photo-5", "\(mac.covers)")
        precondition(iPhone.covers == mac.covers, "\(iPhone.covers)")

        // Use Automatic Cover on one device gives the folder its newest photo again on the other.
        mac.useAutomatic(for: family)
        precondition(mac.cover(of: family) == nil && said.last == [family])
        let familyKeys = phoneCloud.values.keys.filter { !cloud.values.keys.contains($0) }
        phoneCloud.arrive(from: cloud, removed: familyKeys)
        precondition(iPhone.cover(of: family) == nil && iPhone.cover(of: pets) == "photo-5", "\(iPhone.covers)")

        // Every cover made automatic: none left, the marker saying so, so another device's old copy does not come back.
        for path in mac.covers.keys { mac.useAutomatic(for: path) }
        precondition(mac.covers.isEmpty)
        let afterAll = FolderCovers(userID: user, cloud: cloud, defaults: UserDefaults(suiteName: suite + ".other")!)
        precondition(afterAll.covers.isEmpty, "\(afterAll.covers)")

        // Another account's are its own.
        mac.choose("photo-6", for: trip)
        let other = FolderCovers(userID: "someone-else", cloud: cloud, defaults: defaults)
        precondition(other.covers.isEmpty)

        // Without iCloud, the defaults' copy shows and changes; once iCloud is there, it goes up, a folder a key.
        let offline = CloudStandIn()
        offline.signedIn = false
        let alone = FolderCovers(userID: user, cloud: offline, defaults: defaults)
        precondition(alone.covers == [trip: "photo-6"])
        alone.choose("photo-7", for: pets)
        offline.signedIn = true
        let online = FolderCovers(userID: user, cloud: offline, defaults: defaults)
        precondition(online.covers == [trip: "photo-6", pets: "photo-7"], "\(online.covers)")
        precondition(offline.values.keys.filter { $0.hasPrefix("fc.") && !$0.hasSuffix(".kept") }.count == 2)

        // Signed out of Verso, no account: nothing kept.
        let none = FolderCovers(userID: "", cloud: cloud, defaults: defaults)
        none.choose("photo-8", for: trip)
        precondition(none.covers.isEmpty)

        for name in [suite, suite + ".other", suite + ".fresh"] { UserDefaults().removePersistentDomain(forName: name) }
        print("folder covers: ok")
    }
}
