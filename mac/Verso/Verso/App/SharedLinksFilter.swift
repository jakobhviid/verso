import Foundation
import VersoCore

// Shared links: the Immich web app's All, Albums and Individual tabs (shared-links/(list)/+layout.svelte),
// plus hiding expired links. The shared core decides which show (`sharedLinksShown`), as on Linux.

/// Which shared links show, kept in the settings by Immich's tab names, the same as Linux's.
enum SharedLinksFilter: String, CaseIterable, Identifiable {
    // Immich's tab names.
    case all, album, individual
    var id: Self { self }
    var title: String {
        switch self {
        case .all: tr("All Links", comment: "On the Shared Links page: the choice of every link.")
        case .album: tr("Album Links", comment: "On the Shared Links page: the choice of the links that share an album.")
        case .individual: tr("Individual Shares", comment: "On the Shared Links page: the choice of the links that share chosen photos rather than an album.")
        }
    }

    /// The links this filter shows, without the expired ones when they are hidden, in the server's order.
    func links(_ links: [SharedLink], hideExpired: Bool) -> [SharedLink] {
        let facts = links.map { SharedLinkFacts(kind: $0.type, expiresAt: $0.expiresAt.flatMap(ImmichDate.parse)) }
        return sharedLinksShown(links: facts, filter: rawValue, hideExpired: hideExpired).map { links[Int($0)] }
    }
}
