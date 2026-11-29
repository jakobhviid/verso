import Foundation
import Observation

/// The tag mark on the grids' tiles, the Mac's and the iPhone's (ARCHITECTURE.md, "The tag mark"): the account's photos
/// that have tags, gathered through the core (`verso_core::tagged`) while Show Tags on Photos is on, once for the
/// session, and each tile looked up in them. They are gathered again as the library is refreshed and as tags leave
/// photos; photos Verso tags are marked at once. Off, nothing is asked of the server and the set is let go.
@MainActor @Observable
final class TaggedPhotos {
    /// Settings' switch, off by default.
    nonisolated static let shownKey = "grid.showsTags"
    static var isShown: Bool { UserDefaults.standard.bool(forKey: shownKey) }

    /// What a grid's tiles look up. Two are equal when their revision is, so a grid compares a number, not the set.
    struct Snapshot: Equatable, Sendable {
        let revision: Int
        let ids: Set<String>

        func marks(_ id: String) -> Bool { ids.contains(id) }

        static func == (lhs: Snapshot, rhs: Snapshot) -> Bool { lhs.revision == rhs.revision }
    }

    /// The photos with tags; none while the mark is off, or before the first answer.
    private(set) var snapshot: Snapshot?
    @ObservationIgnored private let gather: @Sendable () async throws -> [String]
    @ObservationIgnored private var revision = 0
    /// Counts the gatherings, so an earlier one's late answer gives way to the latest.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var gathering: Task<Void, Never>?

    convenience init(client: ImmichClient) {
        self.init { try await client.taggedAssetIDs() }
    }

    /// With the gathering given, for the checks.
    init(gather: @escaping @Sendable () async throws -> [String]) {
        self.gather = gather
    }

    /// Gather them for the session if they are not here yet while the mark is on, or let them go once it is off: a grid
    /// asks as it shows, and as the switch turns.
    func loadIfNeeded() async {
        guard Self.isShown else {
            if snapshot != nil || gathering != nil { await refresh() }
            return
        }
        if let gathering { await gathering.value } else if snapshot == nil { await refresh() }
    }

    /// Gather them again while the mark is on (the library refreshed, a tag left photos); off, let them go. A gathering
    /// that fails keeps the photos gathered before: the window tells of a server it cannot reach in its own way.
    func refresh() async {
        generation += 1
        let mine = generation
        guard Self.isShown else {
            gathering = nil
            if snapshot != nil { snapshot = nil }
            return
        }
        let gather = gather
        let task = Task { [weak self] in
            let ids = try? await gather()
            guard let self, self.generation == mine else { return }
            self.gathering = nil
            if let ids { self.show(Set(ids)) }
        }
        gathering = task
        await task.value
    }

    /// Photos Verso just tagged: marked at once, without asking the server again.
    func add(_ ids: [String]) {
        guard let snapshot, !ids.allSatisfy(snapshot.ids.contains) else { return }
        show(snapshot.ids.union(ids))
    }

    private func show(_ ids: Set<String>) {
        revision += 1
        snapshot = Snapshot(revision: revision, ids: ids)
    }
}
