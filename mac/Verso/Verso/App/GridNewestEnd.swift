import Foundation

/// Which end of a timeline its newest photos are at: the bottom, as Photos' library has them, by default, or the top,
/// as Immich's. One setting, kept on this device under the core's key (`verso_core::welcome`), for every grid that
/// opens at its newest photos, in each one's View Options, on the Mac as on the iPhone and the iPad; an album keeps its
/// own sort and order. ROADMAP.md, "The library as Photos or as Immich, and the welcome".
enum GridNewestEnd: String, CaseIterable, Identifiable {
    case bottom, top

    /// The `@AppStorage` key it is kept under.
    static let storageKey = "grid.newestEnd"

    var id: Self { self }

    var title: String {
        switch self {
        case .bottom: tr("Newest at the Bottom", comment: "In a photo grid's View Options menu: the newest photos at the end, as Apple's Photos has them.")
        case .top: tr("Newest at the Top", comment: "In a photo grid's View Options menu: the newest photos first, as Immich has them.")
        }
    }

    /// The end kept on this device, or the default.
    static func kept(_ defaults: UserDefaults = .standard) -> GridNewestEnd {
        defaults.string(forKey: storageKey).flatMap(GridNewestEnd.init(rawValue:)) ?? .bottom
    }
}

/// Whether a grid's months run on in one grid (off, the default, as Photos' library) or each starts a row of its own
/// under its heading, as Immich has its days: one setting, kept on this device under the core's key, for every grid of
/// photos.
enum GridMonthHeadings {
    static let storageKey = "grid.monthHeadings"

    static func shown(_ defaults: UserDefaults = .standard) -> Bool { defaults.bool(forKey: storageKey) }
}
