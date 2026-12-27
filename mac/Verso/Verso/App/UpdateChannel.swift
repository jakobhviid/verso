import Foundation

/// Settings, General, Updates, Get Beta Versions: whether this Mac takes the feed's items on Sparkle's `beta` channel as
/// well as its releases (ARCHITECTURE.md, "Verso on the Mac"). One build goes to beta and then to stable unchanged, so
/// the channel is the person's choice, not the build's. Its default is decided once, the first time the feed is read:
/// on where the running build is newer than the feed's newest release (a beta tester, who installed a beta), off
/// otherwise; kept from then on, so a beta that becomes the release leaves its testers on the beta channel.
/// No Sparkle here, so mac/Verso/check.py checks the rule; Updates.swift gives it Sparkle's order of build numbers.
enum UpdateChannel {
    static let key = "updates.getBetaVersions"

    /// The choice, or nil until the feed has been read once and the person has not chosen.
    static var chosen: Bool? { UserDefaults.standard.object(forKey: key) as? Bool }

    static func choose(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: key)
    }

    /// The newest release's build number among a feed's items, each its build number and its channel: the items on no
    /// channel. `newer(a, b)` says whether build a comes after build b.
    static func newestRelease(_ items: [(build: String, channel: String?)], newer: (String, String) -> Bool) -> String? {
        items.filter { $0.channel == nil }.map(\.build).max { newer($1, $0) }
    }

    /// The default for a build numbered `running`, where the feed's newest release is numbered `newestRelease` (none
    /// where the feed has no release): on only where the running build is newer.
    static func defaultOn(running: String, newestRelease: String?, newer: (String, String) -> Bool) -> Bool {
        guard let newestRelease else { return true }
        return newer(running, newestRelease)
    }
}
