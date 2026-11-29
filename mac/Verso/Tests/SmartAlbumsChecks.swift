// check.py's `smart-albums`: the account's smart albums as SmartAlbums keeps them, through the shared core, in a stand-in
// for iCloud's key-value store and scratch defaults: saved, renamed, refused, deleted, kept for each account apart, read
// on another device, changed by one, and kept without iCloud until it is there.
import Foundation

@MainActor final class CloudStandIn: SmartAlbumsCloud {
    var values: [String: String] = [:]
    /// Off: no iCloud account, nothing kept or read.
    var signedIn = true
    private var changed: [@MainActor @Sendable () -> Void] = []

    func string(_ key: String) -> String? { signedIn ? values[key] : nil }
    func set(_ value: String, _ key: String) { if signedIn { values[key] = value } }
    func watch(_ changed: @escaping @MainActor @Sendable () -> Void) { self.changed.append(changed) }

    /// Another device's change arriving.
    func arrive(_ value: String, _ key: String) {
        values[key] = value
        for call in changed { call() }
    }
}

@main struct SmartAlbumsChecks {
    @MainActor static func main() {
        let suite = "dev.hviid.Verso.SmartAlbumsChecks"
        UserDefaults().removePersistentDomain(forName: suite)
        let defaults = UserDefaults(suiteName: suite)!
        let cloud = CloudStandIn()
        let user = "6bbe2767-7851-461a-aa2d-afbd3460aa85"
        let key = "smartAlbums." + user

        // Saved: a name and a rule, in name order, in iCloud and the defaults alike.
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
        precondition(cloud.values[key] == defaults.string(forKey: key) && cloud.values[key]?.contains("Loved videos") == true)

        // Refused: no name, nothing to look for; the albums stay.
        precondition(mac.save(id: nil, name: "  ", query: videos) == nil)
        var nothing = SearchQuery(); nothing.sort = .newest
        precondition(mac.save(id: nil, name: "Everything", query: nothing) == nil && mac.albums.count == 2)
        precondition(!SmartAlbums.canSave(name: "Everything", query: nothing) && SmartAlbums.canSave(name: "Dogs", query: dogs))

        // Another device of the same person reads them, and sees a rename there arrive.
        let iPhone = SmartAlbums(userID: user, cloud: cloud, defaults: UserDefaults(suiteName: suite + ".other")!)
        precondition(iPhone.albums.map(\.name) == ["dogs", "Loved videos"])
        let renamed = iPhone.save(id: loved!.id, name: "Best videos", query: videos)
        precondition(renamed?.id == loved!.id)
        cloud.arrive(cloud.values[key]!, key)
        precondition(mac.albums.map(\.name) == ["Best videos", "dogs"], "\(mac.albums.map(\.name))")
        precondition(defaults.string(forKey: key)?.contains("Best videos") == true, "the defaults' copy follows")
        mac.delete(mac.albums[1].id)
        precondition(mac.albums.map(\.name) == ["Best videos"])

        // Another account's are its own.
        let other = SmartAlbums(userID: "someone-else", cloud: cloud, defaults: defaults)
        precondition(other.albums.isEmpty)

        // Without iCloud, the defaults' copy shows and changes; once iCloud is there, it goes up.
        let offline = CloudStandIn()
        offline.signedIn = false
        let alone = SmartAlbums(userID: user, cloud: offline, defaults: defaults)
        precondition(alone.albums.map(\.name) == ["Best videos"])
        precondition(alone.save(id: nil, name: "Dogs", query: dogs) != nil && alone.albums.count == 2)
        offline.signedIn = true
        _ = SmartAlbums(userID: user, cloud: offline, defaults: defaults)
        precondition(offline.values[key]?.contains("Dogs") == true)

        // Signed out of Verso, no account: nothing kept.
        let none = SmartAlbums(userID: "", cloud: cloud, defaults: defaults)
        precondition(none.save(id: nil, name: "Dogs", query: dogs) == nil)

        UserDefaults().removePersistentDomain(forName: suite)
        UserDefaults().removePersistentDomain(forName: suite + ".other")
        print("smart albums: ok")
    }
}
