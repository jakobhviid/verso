#if os(macOS)
import AppKit
#endif
import Foundation
import Observation
import VersoCore

/// What a grid shows.
enum GridSource: Hashable {
    case library, favorites, videos, archive, trash
    case locked // Explore: only shown in an unlocked Locked Folder session
    case largeFiles, geolocation // Assets
    case album(String)
    case partner(String) // Sharing
    /// A link to chosen photos: its photos, newest first.
    case sharedLink(String)
    /// A memory's photos, in its order.
    case memory(String)
    case person(String)
    case search(String)
    case filteredSearch(SearchQuery) // Search

    case explore(ExploreSource) // Explore

    var isPartner: Bool { if case .partner = self { true } else { false } }

    var excludesArchived: Bool {
        switch self {
        case .library, .videos, .geolocation, .largeFiles, .person, .explore(.city), .explore(.folder): true
        case .explore(.map(let query)): !query.archived
        default: false
        }
    }

    /// The timeline the source reads month by month without view options: the core's (CoreTimeline), every one stacked
    /// (the library's scope is, with the partners' photos), or the map's area as a request; nil for the sources read a
    /// page at a time.
    var timeline: (any TimelineRequest)? {
        switch self {
        case .library: CoreTimeline(source: .libraryStacked, settings: .plain)
        case .geolocation: CoreTimeline(source: .library, settings: TimelineSettings(favoritesOnly: false, oldestFirst: false, byDateAdded: false,
                                                                                      stacked: true, coordinates: true))
        case .favorites: CoreTimeline(source: .favorites, settings: .stacked)
        case .archive: CoreTimeline(source: .archive, settings: .stacked)
        case .trash: CoreTimeline(source: .trash, settings: Self.trashSettings)
        case .locked: CoreTimeline(source: .locked, settings: .stacked)
        case .album(let id): CoreTimeline(source: .album(id: id), settings: .stacked)
        case .partner(let id): CoreTimeline(source: .partner(userId: id), settings: .stacked) // Sharing
        case .person(let id): CoreTimeline(source: .person(id: id), settings: .stacked)
        case .explore(.tag(let id)): CoreTimeline(source: .tag(id: id), settings: .stacked)
        case .explore(.map(let query)): query.timeline
        case .explore: nil
        case .videos, .search, .filteredSearch, .largeFiles, .sharedLink, .memory: nil
        }
    }
}

extension GridSource {
    /// Recently Deleted has no view options; on the Mac it reads its photos in the order that puts its newest at the end
    /// Newest at the Bottom or at the Top chooses, as the pages with view options do (GridArrangement).
    static var trashSettings: TimelineSettings {
        #if os(macOS)
        TimelineSettings(favoritesOnly: false, oldestFirst: GridNewestEnd.kept() == .bottom, byDateAdded: false, stacked: true,
                         coordinates: false)
        #else
        .stacked
        #endif
    }

    /// The page opens at its newest photos, at the end Newest at the Bottom or at the Top puts them: the pages with view
    /// options that do (GridPage), and Recently Deleted.
    var opensAtNewest: Bool {
        if case .trash = self { return true }
        return gridPage?.opensAtNewest ?? false
    }

    /// The server's folder the grid shows, whose photos are all directly in it.
    var folderPath: String? { if case .explore(.folder(let path)) = self { path } else { nil } }

    /// Grid pages with view options (GridArrangement).
    var gridPage: GridPage? {
        switch self {
        case .library: .library
        case .favorites: .favorites
        case .videos: .videos
        case .archive: .archive
        case .largeFiles: .largeFiles // Assets
        case .geolocation: .geolocation
        case .partner: .partner // Sharing
        case .person: .person
        case .explore(.tag): .tag // Explore
        case .locked: .locked // Explore
        default: nil
        }
    }
}

/// Lightweight asset used by grids and the viewer.
struct AssetItem: Identifiable, Hashable, Sendable {
    let id: String
    let ownerId: String?
    let isVideo: Bool
    var isFavorite: Bool
    var isTrashed: Bool
    let thumbhash: String?
    let ratio: Double
    let durationMS: Int?
    let date: Date?
    let livePhotoVideoID: String?
    let stackCount: Int?
    var fileSizeInBytes: Int64? = nil
    // Assign Location: only filled for timelines loaded with coordinates.
    var latitude: Double? = nil
    var longitude: Double? = nil
    var city: String? = nil
    /// In the archive, as the server says; nil where it did not say (archived(on:) then asks the page).
    var isArchived: Bool? = nil
    var hasLocation: Bool { latitude != nil && longitude != nil }

    /// Whether the photo is archived: as the server said, else as the page shows it, the Archive's own photos being
    /// archived. Show in All Photos and Move To go by it, as an archived photo is in albums and searches too.
    func archived(on source: GridSource) -> Bool { isArchived ?? (source == .archive) }

    init(_ r: AssetResponse) {
        id = r.id
        ownerId = r.ownerId
        isVideo = r.type == .video
        isFavorite = r.isFavorite
        isTrashed = r.isTrashed
        thumbhash = r.thumbhash
        if let w = r.width, let h = r.height, h > 0 { ratio = Double(w) / Double(h) } else { ratio = 1 }
        durationMS = r.duration?.milliseconds
        date = ImmichDate.parse(r.localDateTime)
        livePhotoVideoID = r.livePhotoVideoId
        stackCount = r.stack?.assetCount
        fileSizeInBytes = r.exifInfo?.fileSizeInByte
        latitude = r.exifInfo?.latitude
        longitude = r.exifInfo?.longitude
        city = r.exifInfo?.city
        isArchived = r.visibility.map { $0 == "archive" }
    }

    static func from(_ c: TimeBucketAssets, includingLocked: Bool = false) -> [AssetItem] {
        c.id.indices.filter { includingLocked || c.visibility?.indices.contains($0) != true || c.visibility?[$0] != "locked" }.map { i in
            var item = AssetItem(
                id: c.id[i], ownerId: c.ownerId.flatMap { $0.indices.contains(i) ? $0[i] : nil }, isVideo: !c.isImage[i], isFavorite: c.isFavorite[i], isTrashed: c.isTrashed[i],
                thumbhash: c.thumbhash[i], ratio: c.ratio[i] ?? 1, durationMS: c.duration[i]?.milliseconds,
                date: ImmichDate.parse(c.fileCreatedAt[i]), livePhotoVideoID: c.livePhotoVideoId[i],
                stackCount: c.stack?[i].flatMap { $0.count > 1 ? Int($0[1]) : nil })
            item.latitude = c.latitude.flatMap { $0.indices.contains(i) ? $0[i] : nil }
            item.longitude = c.longitude.flatMap { $0.indices.contains(i) ? $0[i] : nil }
            item.city = c.city.flatMap { $0.indices.contains(i) ? $0[i] : nil }
            item.isArchived = c.visibility.flatMap { $0.indices.contains(i) ? $0[i] == "archive" : nil }
            return item
        }
    }

    private init(id: String, ownerId: String?, isVideo: Bool, isFavorite: Bool, isTrashed: Bool, thumbhash: String?, ratio: Double,
                 durationMS: Int?, date: Date?, livePhotoVideoID: String?, stackCount: Int?) {
        self.ownerId = ownerId
        self.id = id; self.isVideo = isVideo; self.isFavorite = isFavorite; self.isTrashed = isTrashed
        self.thumbhash = thumbhash; self.ratio = ratio; self.durationMS = durationMS; self.date = date
        self.livePhotoVideoID = livePhotoVideoID; self.stackCount = stackCount
    }
}

struct GridSection: Identifiable {
    let id: String
    let title: String?
    var count: Int
    /// `nil` until the bucket has been fetched.
    var assets: [AssetItem]?
}

@MainActor @Observable
final class AssetGridModel {
    enum LoadState: Equatable { case idle, loading, loaded, failed(String) }

    let source: GridSource
    /// The session that owns this grid (Locked Folder: its own session, so menu commands use its client).
    @ObservationIgnored private(set) weak var session: LibrarySession?

    var albumOrder = "desc" // Albums
    /// The page's view options, read from its saved settings on every reload.
    private(set) var arrangement: GridArrangement?
    private(set) var sections: [GridSection] = []
    private(set) var state: LoadState = .idle
    private(set) var searchResultsLoaded = 0
    @ObservationIgnored private var sortedSmartResults: [AssetResponse]?
    var selection: Set<String> = [] {
        didSet { if selection != oldValue { keyboardMoveGeneration = UUID() } }
    }
    var viewerID: String?
    var viewerScrollTarget: String? // Viewer
    func viewerLoadSection(_ section: Int) async {
        guard sections.indices.contains(section), sections[section].assets == nil else { return }
        await loadSection(id: sections[section].id).value
    }

    /// Locate an asset even when media filters make the Library a paged search.
    func loadForReveal(_ asset: AssetResponse) async throws {
        if let arrangement {
            guard arrangement.isFavorite != true || asset.isFavorite,
                  arrangement.assetType == nil || arrangement.assetType == asset.type.rawValue else { return }
        }
        let generation = loadGeneration
        if isPaged {
            while item(asset.id) == nil, nextPage != nil {
                try Task.checkCancellation()
                guard generation == loadGeneration else { throw CancellationError() }
                if let pageTask { await pageTask.value }
                else { try await fetchNextPage() }
                if pageFailed { break }
            }
            guard generation == loadGeneration else { throw CancellationError() }
        } else if let month = sectionMonth(of: asset),
                  let section = sections.firstIndex(where: { $0.id.prefix(7) == month }) {
            await viewerLoadSection(section)
        }
    }

    func viewerAllItems() async throws -> [AssetItem] {
        for i in sections.indices { await viewerLoadSection(i) }
        while isPaged, nextPage != nil { try await fetchNextPage() }
        return sections.flatMap { $0.assets ?? [] }
    }

    @ObservationIgnored private var anchorID: String?
    @ObservationIgnored private var index: [String: (section: Int, item: Int)] = [:]
    @ObservationIgnored private var sectionTasks: [String: Task<Void, Never>] = [:]
    /// The months whose read failed since the grid was last read: a tile drawn again asks for none of them, which would
    /// read them over and over while the server fails; a tile coming into view does (`tileRedrawnEmpty`).
    @ObservationIgnored private var failedSections: Set<String> = []
    @ObservationIgnored private var isStale = false
    @ObservationIgnored private var loadGeneration = UUID()
    // Paged sources (search, videos)
    @ObservationIgnored private var nextPage: ImmichClient.SearchPage?
    @ObservationIgnored private var pageFailed = false
    @ObservationIgnored private var pageTask: Task<Void, Never>?
    /// The first load, shared so a second caller waits for it instead of returning early (Widget).
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var loadAllTask: Task<Void, Never>? // Assign Location
    @ObservationIgnored private var assignedLocations: [String: (latitude: Double, longitude: Double)] = [:]

    init(source: GridSource, session: LibrarySession, reusing previous: AssetGridModel? = nil) {
        self.source = source
        self.session = session
        if case .filteredSearch(var query) = source, query.sort != .automatic,
           case .filteredSearch(var oldQuery) = previous?.source, oldQuery.sort != .automatic,
           previous?.isStale == false, let items = previous?.sortedSmartResults {
            let order = query.sort
            query.sort = .automatic; oldQuery.sort = .automatic
            if query == oldQuery {
                sortedSmartResults = items
                append(ImmichClient.sortSearchAssets(items, order: order).items.map(AssetItem.init))
                state = .loaded
            }
        }
    }

    var totalCount: Int { sections.reduce(0) { $0 + shownCount($1) } }

    /// Assign Location: a month shows once it has been checked for items without a location, instead of
    /// placeholders for items that are mostly located.
    func shownCount(_ section: GridSection) -> Int { arrangement?.hidesLocated == true && section.assets == nil ? 0 : section.count }
    /// Assign Location: still loading months to find the items without a location.
    private(set) var checkingLocations = false
    /// Assign Location: months whose check failed once the scan ended. Their items without a location are
    /// unknown, so the list is incomplete; `retryLocationCheck()` loads them again.
    var uncheckedLocationMonths: Int {
        guard arrangement?.hidesLocated == true, state == .loaded, !checkingLocations else { return 0 }
        return sections.filter { $0.assets == nil }.count
    }

    /// What the source reads with the page's view options and an album's order, as the shared core makes it
    /// (`gridQuery`): its timeline, narrowed and ordered, or photos or videos alone through search; nil for the map's
    /// area, a request, and the sources read a page at a time.
    private var query: GridQuery? {
        guard let timeline = source.timeline as? CoreTimeline else { return nil }
        var settings = timeline.settings
        if source.albumID != nil { settings.oldestFirst = albumOrder == "asc" }
        return gridQuery(source: timeline.source, settings: settings, options: arrangement?.options)
    }

    /// The timeline the grid reads month by month: the core's typed one, or the map's area as a request.
    private var timeline: (any TimelineRequest)? {
        switch query {
        case .timeline(let scope, let settings)?: CoreTimeline(source: scope, settings: settings)
        case .search?: nil
        case nil: source.timeline
        }
    }

    /// The ID prefix ("2026-11") of the section that holds an asset, following the view options.
    func sectionMonth(of asset: AssetResponse) -> Substring? {
        (arrangement ?? GridArrangement()).month(localDateTime: asset.localDateTime, createdAt: asset.createdAt)
    }

    /// A timeline page showing photos or videos only, through the search API.
    private var searchesTimeline: Bool { source.timeline != nil && arrangement?.searchesTimeline == true }

    var isPaged: Bool { source.timeline == nil || searchesTimeline }
    var showsSectionHeaders: Bool {
        switch source { case .search, .filteredSearch, .largeFiles: false; default: true }
    }

    func asset(_ section: Int, _ item: Int) -> AssetItem? {
        guard sections.indices.contains(section), let assets = sections[section].assets,
              assets.indices.contains(item) else { return nil }
        return assets[item]
    }

    func item(_ id: String) -> AssetItem? {
        guard let pos = index[id] else { return nil }
        return asset(pos.section, pos.item)
    }

    func canMutate(_ ids: [String]) -> Bool {
        guard !source.isPartner, source != .trash, !ids.isEmpty, let userID = session?.user?.id else { return false }
        return ids.allSatisfy { item($0)?.ownerId == userID }
    }

    func canDelete(_ ids: [String]) -> Bool {
        guard !source.isPartner, !ids.isEmpty, let userID = session?.user?.id else { return false }
        return ids.allSatisfy { item($0)?.ownerId == userID }
    }

    // MARK: What the photo menu offers
    // The iPhone's rules (ios/Verso/Grid/GridActions.swift, `context(for:place:ratingsEnabled:)`), for the photos chosen:
    // changes only for the account's own; Add to Album for its own and its partners'; the rest for anyone's.

    /// Where Show in All Photos or Show in Archive takes one photo: All Photos for one of the account's own that is
    /// not archived, the Archive for one that is, from any page but that one's own, Recently Deleted and the Locked
    /// Folder. Nil for several photos, someone else's, or a trashed one.
    func homeToShow(_ ids: [String]) -> PhotoHome? {
        guard ids.count == 1, let id = ids.first, let item = item(id), !item.isTrashed, canMutate(ids),
              source != .trash, source != .locked, session?.lockedFolder == nil else { return nil }
        if item.archived(on: source) { return source == .archive ? nil : .archive }
        return source == .library ? nil : .library
    }

    /// How many of the photos are archived, so Archive and Unarchive follow the photos rather than the page.
    func archivedCount(_ ids: [String]) -> Int {
        ids.compactMap(item).filter { $0.archived(on: source) }.count
    }

    /// Add to Album: Immich lets the account add its own photos and its partners' to albums.
    func canAddToAlbum(_ ids: [String]) -> Bool {
        guard !ids.isEmpty, source != .trash, source != .locked, let session, session.lockedFolder == nil,
              let userID = session.user?.id else { return false }
        if source.isPartner { return true }
        let partners = Set(session.sharing.receivedPartners.map(\.id))
        return ids.allSatisfy { id in
            guard let owner = item(id)?.ownerId else { return false }
            return owner == userID || partners.contains(owner)
        }
    }

    /// Move to Locked Folder: the account's own photos, where the server's Locked Folder takes them and the sign-in
    /// may open it (a session token; an API key may not).
    func canMoveToLockedFolder(_ ids: [String]) -> Bool {
        guard canMutate(ids), source != .locked, let session, session.lockedFolder == nil else { return false }
        return session.client.exploreSupportsLockedFolder
    }

    var selectedItems: [AssetItem] { selection.compactMap(item) }

    // MARK: Loading

    /// Recently Deleted's order as last read, which Newest at the Bottom or at the Top changes on the Mac.
    @ObservationIgnored private var loadedTrashSettings: TimelineSettings?

    private var readingOrderChanged: Bool {
        guard case .trash = source else { return false }
        return loadedTrashSettings != GridSource.trashSettings
    }

    func loadIfNeeded() async {
        if let loadTask { await loadTask.value }
        // View options changed while this grid was off screen.
        let arrangementChanged = arrangement != source.gridPage.map { GridArrangement(page: $0) }
        guard state == .idle || isStale || arrangementChanged || readingOrderChanged else { return }
        await reload()
    }

    // Explore: remove sensitive items immediately from every cached grid and viewer.
    func exploreRemove(_ ids: Set<String>) {
        keyboardMoveGeneration = UUID()
        if let viewerID, ids.contains(viewerID) { self.viewerID = nil }
        selection.subtract(ids)
        for i in sections.indices {
            sections[i].assets?.removeAll { ids.contains($0.id) }
            if let assets = sections[i].assets { sections[i].count = assets.count }
        }
        rebuildIndex()
        markStale()
    }

    func markStale() { isStale = true }

    func cancelLoading() {
        loadGeneration = UUID()
        loadTask?.cancel()
        pageTask?.cancel()
        loadAllTask?.cancel()
        checkingLocations = false // an interrupted check is incomplete, not done
        sectionTasks.values.forEach { $0.cancel() }
        sectionTasks = [:]
        failedSections = []
    }

    /// Read the grid again. With `keepingUnchanged`, a month read already whose count is the same keeps its photos:
    /// while photos are imported, so only the months they land in are read and drawn again, and the rest stays still.
    /// Those months, and the first two, are read before the grid is given the new months, so they change at once rather
    /// than going blank while they load.
    func reload(keepingUnchanged: Bool = false) async {
        loadGeneration = UUID()
        if let previous = loadTask {
            previous.cancel()
            await previous.value
        }
        let task = Task { await performReload(keepingUnchanged: keepingUnchanged) }
        loadTask = task
        await task.value
        if loadTask == task { loadTask = nil }
    }

    private func performReload(keepingUnchanged: Bool) async {
        guard let session else { return }
        isStale = false
        sortedSmartResults = nil
        searchResultsLoaded = 0
        assignedLocations = [:] // A new generation fetches locations confirmed before its requests.
        pageFailed = false
        sectionTasks.values.forEach { $0.cancel() }
        sectionTasks = [:]
        failedSections = []
        pageTask?.cancel()
        pageTask = nil
        loadAllTask?.cancel()
        loadAllTask = nil
        checkingLocations = false
        if sections.isEmpty { state = .loading }
        arrangement = source.gridPage.map { GridArrangement(page: $0) }
        loadedTrashSettings = GridSource.trashSettings
        do {
            if let timeline, !searchesTimeline {
                var buckets = try await session.client.timeBuckets(timeline)
                if case .explore(.map(let map)) = source {
                    buckets.removeAll { !map.includesMonth(start: ImmichDate.parse($0.timeBucket)) }
                }
                let known = keepingUnchanged ? Dictionary(sections.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) : [:]
                var fresh = buckets.map { bucket in
                    var section = GridSection(id: bucket.timeBucket, title: ImmichDate.monthTitle(bucket.timeBucket), count: bucket.count)
                    if let old = known[bucket.timeBucket], old.count == bucket.count { section.assets = old.assets }
                    return section
                }
                if keepingUnchanged {
                    for index in fresh.indices where fresh[index].assets == nil && (known[fresh[index].id]?.assets != nil || index < 2) {
                        do {
                            if let assets = try await readSection(fresh[index].id) {
                                fresh[index].assets = assets
                                fresh[index].count = assets.count
                            }
                        } catch {
                            if error.isCancellation { throw error }
                            // Left to load as its photos come into view, as any month.
                        }
                    }
                }
                sections = fresh
                rebuildIndex()
                state = .loaded
                // Load the first screenful right away.
                for i in sections.indices.prefix(2) { ensureLoaded(i) }
                if arrangement?.hidesLocated == true { loadAllSections() }
                keepThumbnails()
            } else {
                sections = []
                nextPage = .init(page: 1)
                rebuildIndex()
                try await fetchNextPage()
                state = .loaded
            }
        } catch {
            if error.isCancellation {
                if sections.isEmpty { state = .idle }
                return
            }
            session.handle(error)
            state = .failed(error.localizedDescription)
        }
    }

    /// A tile in view that a reload left without its photo, drawn again (`PhotoGridCollection.refreshTiles`): its month
    /// loads as for a tile coming into view, unless its read failed since the grid was last read.
    func tileRedrawnEmpty(section: Int, item: Int) {
        guard sections.indices.contains(section), !failedSections.contains(sections[section].id) else { return }
        cellAppeared(section: section, item: item)
    }

    /// Called as cells scroll into view.
    func cellAppeared(section: Int, item: Int) {
        // The cell's section offset can outlive a month removed or reloaded since it was laid out.
        guard sections.indices.contains(section) else { return }
        if isPaged {
            if section == sections.count - 1, item >= sections[section].count - 60 { loadNextPage() }
        } else {
            ensureLoaded(section)
            if item > sections[section].count - 30 { ensureLoaded(section + 1) }
        }
    }

    /// On the Mac, the whole library's thumbnails brought to the disk in the background, so a fast scroll through months
    /// not seen before shows photos (`ImagePipeline.checkThumbnails`): some 13 KB each. A library larger than
    /// 100,000 loads as it is seen, as before, leaving the cache room for the rest.
    private func keepThumbnails() {
        #if os(macOS)
        guard source == .library, (1...100_000).contains(totalCount), let pipeline = session?.pipeline,
              pipeline.startsLibraryCheck() else { return }
        let months = sections.map { (id: $0.id, assets: $0.assets) }
        let generation = loadGeneration
        Task(priority: .utility) { [weak self] in
            var read: [String: [AssetItem]] = [:]
            for month in months {
                do {
                    guard let self else { return pipeline.libraryCheckFailed() }
                    let assets = if let assets = month.assets { assets } else { try await readSection(month.id) }
                    read[month.id] = assets
                    pipeline.checkThumbnails((assets ?? []).map(\.id))
                } catch { return pipeline.libraryCheckFailed() }
            }
            // Kept for the grid too, all at once as each change lays it out: a jump into a month not seen yet then
            // waits for nothing. A larger library's months load as they are seen.
            guard let self, generation == loadGeneration, totalCount <= 30_000 else { return }
            var filled = sections
            for i in filled.indices where filled[i].assets == nil {
                guard let assets = read[filled[i].id] else { continue }
                filled[i].assets = assets
                filled[i].count = assets.count
            }
            sections = filled
            rebuildIndex()
        }
        #endif
    }

    func ensureLoaded(_ section: Int) {
        guard sections.indices.contains(section), sections[section].assets == nil else { return }
        _ = loadSection(id: sections[section].id)
    }

    @discardableResult
    private func loadSection(id: String) -> Task<Void, Never> {
        if let task = sectionTasks[id] { return task }
        let generation = loadGeneration
        let task = Task { [weak self] in
            guard let self else { return }
            do {
                guard let assets = try await readSection(id), generation == loadGeneration,
                      let i = sections.firstIndex(where: { $0.id == id }) else { return }
                sections[i].assets = assets
                sections[i].count = assets.count
                rebuildIndex()
            } catch {
                guard generation == loadGeneration else { return }
                sectionTasks[id] = nil // allow retry on next appearance or location check
                if !error.isCancellation {
                    failedSections.insert(id)
                    session?.handle(error)
                }
            }
        }
        sectionTasks[id] = task
        return task
    }

    /// A month's photos as the grid shows them, read from the server; nil without a session or a timeline to read.
    private func readSection(_ id: String) async throws -> [AssetItem]? {
        guard let session, let timeline else { return nil }
        let columns = try await session.client.timeBucket(id, timeline)
        // A month can hold tens of thousands of items: convert them off the main actor.
        let includingLocked = source == .locked
        let items = await Task.detached { AssetItem.from(columns, includingLocked: includingLocked) }.value
        try Task.checkCancellation()
        var assets = items.filter { self.source != .geolocation || (session.user?.id != nil && $0.ownerId == session.user?.id) }
        // Another window may have assigned a location after this request began.
        for i in assets.indices {
            if let location = assignedLocations[assets[i].id] {
                assets[i].latitude = location.latitude
                assets[i].longitude = location.longitude
                assets[i].city = nil
            }
        }
        if case .explore(.map(let query)) = source { assets.removeAll { !query.includes($0.date) } }
        if arrangement?.hidesLocated == true { assets.removeAll(where: \.hasLocation) }
        return assets
    }

    /// Assign Location: without located items most months are empty or nearly so (Immich v4 lists only the months
    /// that hold some, and counts them true; an older server lists every month). Loading every month,
    /// one at a time, finds the items that are left and makes the item count true. A month that fails
    /// stays unloaded and is counted by `uncheckedLocationMonths` instead of passing as checked.
    private func loadAllSections() {
        let generation = loadGeneration
        let ids = sections.map(\.id)
        checkingLocations = true
        loadAllTask = Task { [weak self] in
            for id in ids {
                guard let self, generation == loadGeneration, !Task.isCancelled else { return }
                await loadSection(id: id).value
            }
            guard let self, generation == loadGeneration else { return }
            checkingLocations = false
        }
    }

    /// Assign Location: checks the months that failed again, keeping the ones already checked.
    func retryLocationCheck() {
        guard arrangement?.hidesLocated == true, state == .loaded, !checkingLocations, !isPaged else { return }
        loadAllSections()
    }

    private func loadNextPage() {
        guard !pageFailed, pageTask == nil, nextPage != nil else { return }
        let generation = loadGeneration
        pageTask = Task { [weak self] in
            guard let self else { return }
            do { try await fetchNextPage() }
            catch { if generation == loadGeneration, !error.isCancellation { pageFailed = true; report(error) } }
            if generation == loadGeneration { pageTask = nil }
        }
    }

    private func fetchNextPage() async throws {
        try Task.checkCancellation()
        guard let session, let page = nextPage else { return }
        let generation = loadGeneration
        let result: SearchResponse.Assets
        switch source {
        case _ where searchesTimeline:
            // Photos or videos only on a timeline page: the timeline API has no type filter, search does. The core
            // makes the search (an album's, which it can make too, never comes: an album has no view options here).
            guard case .search(let search)? = query else { return }
            result = try await session.client.metadataSearch(
                type: AssetType(rawValue: search.kind), visibility: search.visibility, isFavorite: search.favoritesOnly ? true : nil,
                personIds: search.personId.map { [$0] }, tagIds: search.tagId.map { [$0] }, order: search.oldestFirst ? "asc" : "desc",
                page: page)
        case .largeFiles:
            let assets = try await session.client.assetsLargeFiles(type: arrangement?.assetType, isFavorite: arrangement?.isFavorite)
            try Task.checkCancellation()
            guard generation == loadGeneration else { throw CancellationError() }
            nextPage = nil
            append(assets.filter { $0.visibility != "locked" }.map(AssetItem.init))
            return
        case .search(let text):
            if session.features.smartSearch {
                result = try await session.client.smartSearch(text, page: page.page ?? 1)
            } else {
                result = try await session.client.metadataSearch(fileName: text, page: page)
            }
        case .filteredSearch(let query):
            result = try await session.client.advancedSearch(query, smartEnabled: session.features.smartSearch, page: page) { [weak self] count in
                guard self?.loadGeneration == generation else { return }
                self?.searchResultsLoaded = count
            }
            try Task.checkCancellation()
            guard generation == loadGeneration else { throw CancellationError() }
            if query.mode == .context, session.features.smartSearch,
               !query.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               query.sort != .automatic, result.nextPage == nil, result.nextCursor == nil {
                sortedSmartResults = result.items.filter { $0.visibility != "locked" }
            }
        case .explore(let source):
            result = try await session.client.exploreAssets(source, page: page)
        case .memory(let id):
            // A memory's photos come whole with it, in its own order.
            let memory = try await session.client.exploreMemory(id)
            try Task.checkCancellation()
            guard generation == loadGeneration else { throw CancellationError() }
            nextPage = nil
            append(memory.assets.filter { $0.visibility != "locked" }.map(AssetItem.init))
            return
        case .sharedLink(let id):
            // A link's photos come whole with the link, in no order of their own.
            let link = try await session.client.sharedLink(id)
            try Task.checkCancellation()
            guard generation == loadGeneration else { throw CancellationError() }
            nextPage = nil
            append(link.assets.filter { $0.visibility != "locked" }.map(AssetItem.init)
                .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) })
            return
        case .videos:
            // Live Photo motion components are hidden and have no standalone thumbnails.
            result = try await session.client.metadataSearch(type: .video, visibility: "timeline", isFavorite: arrangement?.isFavorite,
                                                             order: (arrangement?.order ?? .newestFirst).rawValue, page: page)
        default:
            return
        }
        try Task.checkCancellation()
        guard generation == loadGeneration else { throw CancellationError() }
        if let cursor = result.nextCursor {
            nextPage = .init(cursor: cursor)
        } else if let next = result.nextPage.flatMap(Int.init) {
            nextPage = .init(page: next)
        } else {
            nextPage = nil
        }
        // Search without a visibility also finds Live Photos' hidden video parts.
        let keepsLocked = source == .locked
        let visibleItems = result.items.filter { (keepsLocked || $0.visibility != "locked") && !(searchesTimeline && $0.visibility == "hidden") }
        append(visibleItems.map(AssetItem.init))
        // Any fully filtered page must advance, since it has no cells to trigger pagination.
        if visibleItems.isEmpty, nextPage != nil {
            try await fetchNextPage()
        }
    }

    /// Appends paged results. Search keeps the requested order in one section;
    /// other paged sources are grouped by month like the timeline.
    private func append(_ items: [AssetItem]) {
        guard !items.isEmpty else { return }
        if !showsSectionHeaders {
            if sections.isEmpty { sections = [GridSection(id: "results", title: nil, count: 0, assets: [])] }
            sections[0].assets!.append(contentsOf: items)
            sections[0].count = sections[0].assets!.count
        } else {
            for item in items {
                let key = item.date.map { String(ImmichDate.monthKey($0)) } ?? "unknown"
                if sections.last?.id != key {
                    sections.append(GridSection(id: key, title: ImmichDate.monthTitle(key), count: 0, assets: []))
                }
                sections[sections.count - 1].assets!.append(item)
                sections[sections.count - 1].count += 1
            }
        }
        rebuildIndex()
    }

    private func rebuildIndex() {
        var index: [String: (Int, Int)] = [:]
        for (s, section) in sections.enumerated() {
            for (i, asset) in (section.assets ?? []).enumerated() { index[asset.id] = (s, i) }
        }
        self.index = index
    }

    // MARK: Viewer navigation

    func neighbor(of id: String, delta: Int) async -> AssetItem? {
        guard let pos = index[id] else { return nil }
        let generation = loadGeneration
        var s = pos.section
        var i = pos.item + delta
        while sections.indices.contains(s) {
            let sectionID = sections[s].id
            if sections[s].assets == nil {
                await loadSection(id: sectionID).value
                guard generation == loadGeneration, !Task.isCancelled, index[id] != nil,
                      let current = sections.firstIndex(where: { $0.id == sectionID }) else { return nil }
                s = current
            }
            let count = sections[s].assets?.count ?? 0
            if i < 0 {
                s -= 1
                guard sections.indices.contains(s) else { return nil }
                let previousID = sections[s].id
                if sections[s].assets == nil {
                    await loadSection(id: previousID).value
                    guard generation == loadGeneration, !Task.isCancelled, index[id] != nil,
                          let current = sections.firstIndex(where: { $0.id == previousID }) else { return nil }
                    s = current
                }
                i = (sections[s].assets?.count ?? 0) - 1
            } else if i >= count {
                if isPaged, s == sections.count - 1, nextPage != nil, !pageFailed {
                    do { try await fetchNextPage() }
                    catch {
                        guard generation == loadGeneration, !Task.isCancelled else { return nil }
                        if !error.isCancellation { pageFailed = true; report(error) }
                        return nil
                    }
                    guard generation == loadGeneration, !Task.isCancelled, index[id] != nil,
                          let current = sections.firstIndex(where: { $0.id == sectionID }) else { return nil }
                    s = current
                    continue
                }
                s += 1
                i = 0
            } else {
                return sections[s].assets?[i]
            }
        }
        return nil
    }

    // MARK: Selection

    #if os(macOS)
    func click(_ id: String) {
        keyboardMoveGeneration = UUID()
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
            anchorID = id
        } else if flags.contains(.shift), let anchor = anchorID ?? cursorID ?? orderedSelection.first, index[anchor] != nil {
            selection = range(from: anchor, to: id)
            anchorID = anchor
        } else {
            selection = [id]
            anchorID = id
        }
        cursorID = id
    }
    #endif

    /// Every item from one to the other, in the grid's order, both included.
    private func range(from first: String, to last: String) -> Set<String> {
        guard let a = index[first], let b = index[last] else { return [last] }
        let (from, to) = (a.section, a.item) < (b.section, b.item) ? (a, b) : (b, a)
        var ids: Set<String> = []
        for s in from.section...to.section {
            guard let assets = sections[s].assets else { continue }
            let start = s == from.section ? from.item : 0
            let end = s == to.section ? to.item : assets.count - 1
            if start <= end { ids.formUnion(assets[start...end].map(\.id)) }
        }
        return ids
    }

    private var orderedSelection: [String] {
        selection.compactMap { id in index[id].map { (id, $0) } }
            .sorted { ($0.1.section, $0.1.item) < ($1.1.section, $1.1.item) }.map(\.0)
    }

    // MARK: Keyboard

    /// The item the arrow keys move from: the last one clicked or reached, as in Photos and Finder.
    @ObservationIgnored private var cursorID: String?
    /// The selected item the arrow keys move from, for the Mac's zoom keys to hold still.
    var selectionCursor: String? { cursorID.flatMap { selection.contains($0) ? $0 : nil } }
    @ObservationIgnored private var keyboardMoveGeneration = UUID()
    /// How many items a row of the grid holds, set by the grid from its width.
    @ObservationIgnored var columns = 1
    /// Whether the grid runs its months on in the same rows (Month Headings off, or the Mac's dense levels), set by the
    /// grid, for up and down.
    @ObservationIgnored var monthsRunOn = false
    /// The zoom levels the Mac's grid offers at its window's width and for its photos, the largest tiles first, for
    /// Zoom In and Zoom Out to step through and stop at the ends (`MacGridZoom`).
    var zoomLevels: [GridLevel] = []
    /// The item the arrow keys reached, for the grid to scroll to.
    var keyboardScrollTarget: String?
    /// Whether a page header above the photos (an album's, a person's) is in view: while it is, it names the page
    /// and the toolbar doesn't repeat it.
    var headerInView = true
    /// The months of the photos in view, for the window's subtitle as in Photos.
    private(set) var visibleMonths: String?

    func showing(sections ids: some Sequence<String>) {
        let months = showsSectionHeaders ? ImmichDate.monthRange(ids) : nil
        if months != visibleMonths { visibleMonths = months }
    }

    enum Move { case left, right, up, down }

    /// Moves the cursor one item, or one row, and selects it; extending selects everything from where the
    /// selection started (the anchor) to it, as Shift does in Photos and Finder.
    func move(_ direction: Move, extending: Bool) async {
        let request = UUID(), generation = loadGeneration
        keyboardMoveGeneration = request
        let start = cursorID.flatMap { selection.contains($0) && index[$0] != nil ? $0 : nil }
            ?? (direction == .left || direction == .up ? orderedSelection.first : orderedSelection.last)
        guard let start else {
            // Nothing selected: the first item, as Photos does.
            guard let first = sections.lazy.compactMap({ $0.assets?.first }).first else { return }
            select(first.id)
            return
        }
        guard let target = await self.target(from: start, direction), !Task.isCancelled,
              generation == loadGeneration, request == keyboardMoveGeneration,
              index[start] != nil, index[target] != nil else { return }
        cursorID = target
        if extending {
            let anchor = anchorID.flatMap { index[$0] != nil ? $0 : nil } ?? start
            anchorID = anchor
            selection = range(from: anchor, to: target)
        } else {
            selection = [target]
            anchorID = target
        }
        keyboardScrollTarget = target
    }

    private func select(_ id: String) {
        selection = [id]
        anchorID = id
        cursorID = id
        keyboardScrollTarget = id
    }

    /// The item one step away: across months for left and right, by row for up and down. With Month Headings each month
    /// starts a new row, so moving down from its last row goes to the same column of the next month's first row;
    /// without, the months share rows, and a row up or down is as many photos back or on.
    private func target(from id: String, _ direction: Move) async -> String? {
        let generation = loadGeneration
        switch direction {
        case .left: return await neighbor(of: id, delta: -1)?.id
        case .right: return await neighbor(of: id, delta: 1)?.id
        case .up where monthsRunOn, .down where monthsRunOn:
            return await rowNeighbor(of: id, down: direction == .down)
        case .up, .down:
            guard let pos = index[id] else { return nil }
            let width = max(1, columns), column = pos.item % width
            let count = sections[pos.section].assets?.count ?? 0
            if direction == .down {
                if pos.item + width < count { return sections[pos.section].assets?[pos.item + width].id }
                // A shorter last row: its last item, as Finder does.
                if pos.item / width < (count - 1) / width { return sections[pos.section].assets?.last?.id }
                var s = pos.section + 1
                while sections.indices.contains(s) {
                    let sectionID = sections[s].id
                    if sections[s].assets == nil {
                        await loadSection(id: sectionID).value
                        guard generation == loadGeneration, !Task.isCancelled, index[id] != nil,
                              let current = sections.firstIndex(where: { $0.id == sectionID }) else { return nil }
                        s = current
                    }
                    if let assets = sections[s].assets, !assets.isEmpty { return assets[min(column, assets.count - 1)].id }
                    s += 1
                }
            } else {
                if pos.item - width >= 0 { return sections[pos.section].assets?[pos.item - width].id }
                var s = pos.section - 1
                while sections.indices.contains(s) {
                    let sectionID = sections[s].id
                    if sections[s].assets == nil {
                        await loadSection(id: sectionID).value
                        guard generation == loadGeneration, !Task.isCancelled, index[id] != nil,
                              let current = sections.firstIndex(where: { $0.id == sectionID }) else { return nil }
                        s = current
                    }
                    if let assets = sections[s].assets, !assets.isEmpty {
                        let lastRow = (assets.count - 1) / width * width
                        return assets[min(lastRow + column, assets.count - 1)].id
                    }
                    s -= 1
                }
            }
            return nil
        }
    }

    /// Where months run on: the photo a row up or down, as many photos back or on as a row holds, its month read first
    /// if need be. Down from the row above a shorter last row goes to the last photo, as Finder does.
    private func rowNeighbor(of id: String, down: Bool) async -> String? {
        let generation = loadGeneration
        guard let pos = index[id] else { return nil }
        let width = max(1, columns)
        let counts = sections.map(shownCount)
        let total = counts.reduce(0, +)
        let here = counts[..<pos.section].reduce(0, +) + pos.item
        var wanted = here + (down ? width : -width)
        if down, wanted >= total {
            guard here / width < (total - 1) / width else { return nil }
            wanted = total - 1
        }
        guard wanted >= 0 else { return nil }
        // The month that holds it, and where in it.
        var section = 0
        var before = 0
        while section < counts.count, before + counts[section] <= wanted {
            before += counts[section]
            section += 1
        }
        guard sections.indices.contains(section) else { return nil }
        let sectionID = sections[section].id
        if sections[section].assets == nil {
            await loadSection(id: sectionID).value
            guard generation == loadGeneration, !Task.isCancelled, index[id] != nil,
                  let current = sections.firstIndex(where: { $0.id == sectionID }) else { return nil }
            section = current
        }
        guard let assets = sections[section].assets, !assets.isEmpty else { return nil }
        return assets[min(wanted - before, assets.count - 1)].id
    }

    /// The items next to one, already loaded, for Quick Look to fetch ahead.
    func loadedNeighbours(of id: String) -> [String] {
        guard let pos = index[id], let assets = sections[pos.section].assets else { return [] }
        var ids: [String] = []
        if pos.item > 0 { ids.append(assets[pos.item - 1].id) }
        if pos.item + 1 < assets.count { ids.append(assets[pos.item + 1].id) }
        return ids.filter { item($0)?.isVideo == false }
    }

    /// The selection's neighbours when one item is selected, else none.
    var quickLookAhead: [String] {
        selection.count == 1 ? selection.first.map(loadedNeighbours(of:)) ?? [] : []
    }

    /// Where an item sits, for scrolling to it.
    func position(of id: String) -> (section: String, item: Int)? {
        index[id].map { (sections[$0.section].id, $0.item) }
    }

    /// Where a loaded photo is in the grid's order, by section and item index.
    func order(of id: String) -> (section: Int, item: Int)? { index[id] }

    /// Every photo, as in Photos: the loaded ones now, and the months not loaded yet as they load, unless the selection
    /// changes meanwhile.
    func selectAll() {
        keyboardMoveGeneration = UUID()
        let loaded = Set(sections.flatMap { $0.assets ?? [] }.map(\.id))
        selection = loaded
        guard sections.contains(where: { $0.assets == nil }) || (isPaged && nextPage != nil) else { return }
        let generation = loadGeneration
        Task { [weak self] in
            guard let self, let all = try? await viewerAllItems(), generation == loadGeneration, selection == loaded else { return }
            selection = Set(all.map(\.id))
        }
    }

    func open(_ id: String) {
        keyboardMoveGeneration = UUID()
        selection = [id]
        anchorID = id
        viewerID = id
    }

    /// Selects `id` without opening it, closing a photo the grid had open: a face below a photo shows the person's grid
    /// with that photo selected.
    func showSelected(_ id: String) {
        keyboardMoveGeneration = UUID()
        selection = [id]
        anchorID = id
        viewerID = nil
    }

    // MARK: Actions

    func setFavorite(_ ids: [String], _ value: Bool) async {
        guard canMutate(ids), let session else { return }
        do {
            try await session.client.setFavorite(ids, value)
            if (source == .favorites || arrangement?.show == .favorites) && !value {
                remove(ids)
            } else {
                update(ids) { $0.isFavorite = value }
            }
            session.invalidateGrids(except: self)
        } catch { report(error) }
    }

    func toggleFavorite(_ ids: [String]) async {
        // The period key reaches here too: only the account's own photos are its to mark.
        guard canMutate(ids) else { return }
        let items = ids.compactMap(item)
        await setFavorite(ids, !items.allSatisfy(\.isFavorite))
    }

    /// Move to Locked Folder…, asked first (`LockedFolderQuestion`): the right click, the menu bar's Image menu and the
    /// full-screen viewer's menu set it, and the window that shows `fullScreen`'s answer asks. The iPhone asks in its
    /// own state.
    struct LockRequest: Equatable {
        let ids: [String]
        let fullScreen: Bool
    }

    var pendingLock: LockRequest?

    func requestLock(_ ids: [String], fullScreen: Bool = false) {
        guard canMoveToLockedFolder(ids) else { return }
        pendingLock = LockRequest(ids: ids, fullScreen: fullScreen)
    }

    /// Into the Locked Folder; whether they went.
    @discardableResult
    func moveToLockedFolder(_ ids: [String]) async -> Bool {
        guard canMutate(ids), source != .locked, let session else { return false }
        do {
            try await session.client.setVisibility(ids, "locked")
            session.exploreRemoveFromGrids(Set(ids))
            session.pipeline.evict(ids: ids)
            Task {
                try? await Task.sleep(for: .seconds(2))
                session.pipeline.evict(ids: ids)
            }
            session.invalidateGrids()
            await reload()
            return true
        } catch {
            report(error)
            return false
        }
    }

    /// Out of the Locked Folder, into the library or, `archiving`, straight into the archive.
    func removeFromLockedFolder(_ ids: [String], archiving: Bool = false) async {
        guard canMutate(ids), source == .locked, let session else { return }
        do {
            try await session.client.setVisibility(ids, archiving ? "archive" : "timeline")
            remove(ids)
            session.services.hiddenAssetIDs.subtract(ids)
            session.invalidateGrids(except: self)
        } catch { report(error) }
    }

    func setArchived(_ ids: [String], _ archived: Bool) async {
        guard canMutate(ids), source != .locked, let session else { return }
        do {
            try await session.client.setVisibility(ids, archived ? "archive" : "timeline")
            if source == .archive || source.excludesArchived {
                remove(ids)
            } else {
                update(ids) { $0.isArchived = archived }
            }
            session.invalidateGrids(except: self)
        } catch { report(error) }
    }

    func delete(_ ids: [String], permanently: Bool) async {
        guard canDelete(ids), let session else { return }
        do {
            // Locked items are deleted permanently, as in Immich: trash doesn't show them.
            try await session.client.delete(ids, force: permanently || source == .locked)
            remove(ids)
            session.invalidateGrids(except: self)
            await session.reloadAlbums()
        } catch { report(error) }
    }

    /// Takes photos out of the album the grid shows; they stay in the library.
    func removeFromAlbum(_ ids: [String]) async throws {
        guard let albumID = source.albumID, let session else { return }
        try await session.client.changeAlbumAssets(albumID, ids: ids, removing: true)
        remove(ids)
    }

    /// Takes photos out of the memory the grid shows; they stay in the library.
    func removeFromMemory(_ ids: [String]) async {
        guard let memoryID = source.memoryID, let session else { return }
        do {
            for id in ids { try await session.client.exploreRemoveMemoryAsset(memoryID, asset: id) }
            remove(ids)
        } catch { report(error) }
    }

    /// Takes photos out of the link the grid shows; they stay in the library.
    func removeFromLink(_ ids: [String]) async {
        guard let linkID = source.linkID, let session else { return }
        do {
            try await session.client.changeSharedLinkAssets(linkID, assetIDs: ids, adding: false)
            session.services.linkPreviews.forget(linkID)
            remove(ids)
            await session.sharing.reload()
        } catch { report(error) }
    }

    func restore(_ ids: [String]) async {
        guard canDelete(ids), let session else { return }
        do {
            try await session.client.restore(ids)
            remove(ids)
            session.invalidateGrids(except: self)
        } catch { report(error) }
    }

    var lastError: String?

    private func report(_ error: Error) {
        session?.handle(error)
        lastError = error.localizedDescription
    }

    /// Assign Location: located items leave a Without Location list; elsewhere the GPS badges follow.
    func setLocation(_ ids: [String], latitude: Double, longitude: Double) {
        for id in ids { assignedLocations[id] = (latitude, longitude) }
        if arrangement?.hidesLocated == true { remove(ids) }
        else { update(ids) { $0.latitude = latitude; $0.longitude = longitude; $0.city = nil } }
    }

    private func update(_ ids: [String], _ change: (inout AssetItem) -> Void) {
        sortedSmartResults = nil
        for id in ids {
            guard let pos = index[id] else { continue }
            change(&sections[pos.section].assets![pos.item])
        }
    }

    private func remove(_ ids: [String]) {
        keyboardMoveGeneration = UUID()
        sortedSmartResults = nil
        let removed = Set(ids)
        // Move the viewer to a neighbour before the current asset disappears.
        if let viewerID, removed.contains(viewerID), let pos = index[viewerID] {
            let remaining = (sections[pos.section].assets ?? []).filter { !removed.contains($0.id) }
            self.viewerID = remaining.isEmpty ? nil : remaining[min(pos.item, remaining.count - 1)].id
        }
        for s in sections.indices {
            guard let assets = sections[s].assets else { continue }
            let kept = assets.filter { !removed.contains($0.id) }
            if kept.count != assets.count {
                sections[s].assets = kept
                sections[s].count = kept.count
            }
        }
        sections.removeAll { $0.count == 0 && $0.assets != nil }
        selection.subtract(removed)
        rebuildIndex()
    }
}

extension Error {
    var isCancellation: Bool {
        self is CancellationError || (self as? URLError)?.code == .cancelled
    }
}

extension ImmichDate {
    /// "2025-04-01" style key for grouping by month.
    static func monthKey(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let c = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d-01", c.year ?? 0, c.month ?? 0)
    }
}
