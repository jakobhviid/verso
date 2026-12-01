import Foundation
import VersoCore

/// The grid's two settings a look sets (Month Headings, and Newest at the Bottom or at the Top), as the shared core has
/// them (`verso_core::welcome`): every platform's defaults are Photos', and the welcome offers Photos' look and
/// Immich's. ROADMAP.md, "The library as Photos or as Immich, and the welcome".
enum GridLooks {
    /// Before the first grid shows on a Mac that has not seen the welcome: one signed in already, an install from before
    /// it, keeps what it showed (months under headings, the newest at the top, or at the bottom where its Library read
    /// oldest first) until its welcome; one not signed in takes the defaults. Each is written as the settings, so
    /// neither changes on a later start. A setting the Mac has already is left as it is.
    static func keepFromBefore(defaults: UserDefaults = .standard) {
        let keys = welcomeKeys()
        guard defaults.string(forKey: keys.seen) == nil else { return }
        let signedIn = (try? AccountVault.load()) != nil
        let libraryOrder = defaults.string(forKey: GridPage.library.key(GridOrder.option)).flatMap(GridOrder.init(rawValue:))
        let look = signedIn ? welcomeKeptBefore(libraryOldestFirst: libraryOrder == .oldestFirst) : welcomeDefaults()
        if defaults.object(forKey: keys.newestEnd) == nil { defaults.set(look.newestEnd, forKey: keys.newestEnd) }
        if defaults.object(forKey: keys.monthHeadings) == nil { defaults.set(look.monthHeadings, forKey: keys.monthHeadings) }
    }
}
