import SwiftUI
import VersoCore

// The card pages of the TV, drawn as the iPhone's: Albums in sections by year, each an album card (ios/Verso/Albums/
// AlbumCard.swift); People as rounded squares with their names on them (People/PersonFace.swift); Places as city cards
// with their country (Places/PlaceCards.swift); Memories as memory cards (Memories/MemoryCard.swift). The cards that
// compile on tvOS are the iPhone's own files; the pages round them are the TV's, with focus in place of a finger.

// MARK: Albums

/// An album as the iPhone's card draws it: its cover large beside two more of its photos, or the cover alone; on a fade
/// at its foot its name, how many and the years they span, and in its corners a mark when it is shared and a pin when it
/// is pinned.
struct TVAlbumCard: View {
    let album: Album
    let previews: AlbumPreviews
    @Environment(TVModel.self) private var tv

    var body: some View {
        card
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: album.albumName))
            .accessibilityValue(Text(facts))
            .task(id: album.id + (album.lastModifiedAssetTimestamp ?? "")) {
                guard let client = tv.client else { return }
                await previews.read(album, client: client)
            }
    }

    private var card: some View {
        let others = previews.photos(of: album) ?? []
        return photos(others)
            .aspectRatio(1.3, contentMode: .fit)
            .overlay(alignment: .bottom) { foot }
            .clipShape(.rect(cornerRadius: TVMetrics.cardRadius, style: .continuous))
            .overlay(alignment: .topTrailing) { sharedMark }
            .overlay(alignment: .topLeading) { pinMark }
            .contentShape(.rect(cornerRadius: TVMetrics.cardRadius, style: .continuous))
    }

    /// The cover large beside two more, or the cover alone.
    @ViewBuilder private func photos(_ others: [String]) -> some View {
        if others.count >= 2 {
            GeometryReader { geometry in
                HStack(spacing: 3) {
                    TVPicture(assetID: album.albumThumbnailAssetId, size: .preview)
                        .frame(width: geometry.size.width * 0.64)
                    VStack(spacing: 3) {
                        TVPicture(assetID: others[0])
                        TVPicture(assetID: others[1])
                    }
                }
            }
        } else {
            TVPicture(assetID: album.albumThumbnailAssetId, size: .preview)
        }
    }

    private var foot: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: album.albumName)
                .font(.headline)
                .lineLimit(1)
            Text(facts)
                .font(.caption)
                .opacity(0.85)
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 48)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.62)], startPoint: .top, endPoint: .bottom))
    }

    /// A pin when its owner pinned it, so it comes first.
    @ViewBuilder private var pinMark: some View {
        if album.isPinned == true {
            Image(systemName: "pin.fill")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(.black.opacity(0.45), in: .circle)
                .padding(14)
        }
    }

    @ViewBuilder private var sharedMark: some View {
        if album.shared {
            Image(systemName: "person.2")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(.black.opacity(0.45), in: .circle)
                .padding(14)
        }
    }

    /// How many, and the years they span.
    private var facts: String {
        let count = itemCount(album.assetCount)
        guard let years = Self.years(start: album.startDate, end: album.endDate) else { return count }
        return "\(count) · \(years)"
    }

    /// An album's photos' first and last years: their own wall-clock dates, which the server sends at UTC midnight.
    private static func years(start: String?, end: String?) -> String? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let years = [start, end].compactMap { $0.flatMap(ImmichDate.parse) }.map { calendar.component(.year, from: $0) }
        guard let first = years.min(), let last = years.max() else { return nil }
        return first == last ? String(first) : "\(String(first))–\(String(last))"
    }
}

/// Every album in sections by year, the newest first and each section's albums by their most recent photo, as the
/// iPhone's Albums opens: the arrangement the shared core makes (`AlbumsOptions`, its defaults). An album a Top Shelf
/// item asked for opens once the albums are read.
struct TVAlbums: View {
    @Environment(TVModel.self) private var tv
    @State private var albums: [Album] = []
    @State private var phase = TVPhase.loading
    @State private var previews = AlbumPreviews()
    @State private var opened: Album?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                TVPageTitle(tr("Albums", context: "page", comment: "Albums the page or group: the library's albums, as a tab, title or settings group."))
                switch phase {
                case .loading:
                    ProgressView().frame(maxWidth: .infinity, minHeight: 400)
                case .failed(let message):
                    TVNotice(title: tr("Can't Load Albums", comment: "The title shown in place of the albums when they could not be read; the reason is under it."),
                             systemImage: "rectangle.stack", message: message) { Task { await load() } }
                case .loaded:
                    if albums.isEmpty {
                        TVNotice(title: tr("No Albums", comment: "The title shown in place of the albums when the library has none."),
                                 systemImage: "rectangle.stack",
                                 message: tr("Albums you create or that are shared with you appear here.",
                                             comment: "The line under No Albums on the Apple TV's Albums page."))
                    } else {
                        sections
                    }
                }
            }
        }
        .scrollClipDisabled()
        .task { await load() }
        .onChange(of: tv.opening) { openAsked() }
        .navigationDestination(item: $opened) { album in TVAlbumPage(album: album) }
    }

    /// The album a Top Shelf item asked for; one no longer there is let go.
    private func openAsked() {
        guard case .album(let id) = tv.opening, phase == .loaded else { return }
        tv.opening = nil
        opened = albums.first { $0.id == id }
    }

    private var sections: some View {
        LazyVStack(alignment: .leading, spacing: 48) {
            ForEach(AlbumsOptions().groups(albums, userID: nil)) { group in
                VStack(alignment: .leading, spacing: 24) {
                    if let header = group.header { TVSectionHeader(title: title(header), count: group.albums.count) }
                    LazyVGrid(columns: tvColumns(TVMetrics.albumColumns), alignment: .leading, spacing: TVMetrics.cardSpacing) {
                        ForEach(group.albums) { album in
                            NavigationLink { TVAlbumPage(album: album) } label: { TVAlbumCard(album: album, previews: previews) }
                                .buttonStyle(TVLiftStyle(cornerRadius: TVMetrics.cardRadius))
                                .tvLifts()
                        }
                    }
                }
            }
        }
    }

    private func title(_ header: AlbumsGroup.Header) -> String {
        switch header {
        case .year(let year): String(year)
        case .unknownYear: tr("Unknown Year", comment: "The heading over the albums whose photos have no date, among the albums grouped by year.")
        case .mine: tr("My Albums", comment: "The heading over the albums the person owns, among the albums grouped by owner.")
        case .owner(let name): name
        }
    }

    private func load() async {
        guard let client = tv.client else { return }
        phase = .loading
        do {
            albums = try await client.albums()
            phase = .loaded
            openAsked()
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}

enum TVPhase: Equatable { case loading, loaded, failed(String) }

/// An album's photos, in the order its owner keeps them (newest first, or oldest first for a trip that reads from its
/// start), as the iPhone's album page opens at the first photo of that order.
struct TVAlbumPage: View {
    let album: Album
    @Environment(TVModel.self) private var tv
    @State private var order: String??

    var body: some View {
        Group {
            if let order {
                TVTimeline(query: TimelineQuery(visibility: nil, albumId: album.id, order: order == "asc" ? "asc" : nil),
                           title: album.albumName, line: itemCount(album.assetCount))
            } else {
                ProgressView()
            }
        }
        .task {
            guard order == nil else { return }
            let details = try? await tv.client?.albumDetails(album.id)
            order = .some(details?.order)
        }
    }
}

// MARK: People

/// The people Immich recognises, as the iPhone's People shows them: rounded squares with their names on a fade at their
/// foot, in the server's order, the favorites first. Left out: the hidden, and those without a name, which the iPhone
/// offers to name and a viewer cannot.
struct TVPeople: View {
    @Environment(TVModel.self) private var tv
    @State private var people: [Person] = []
    /// A person a Top Shelf item asked for, whose photos open over the faces.
    @State private var opened: Person?
    @State private var phase = TVPhase.loading
    @State private var page = 1
    @State private var hasMore = true
    @State private var reading = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                TVPageTitle(tr("People", context: "page", comment: "People the page or group: the people Immich recognised in the photos, as a tab, title or settings group."))
                switch phase {
                case .loading:
                    ProgressView().frame(maxWidth: .infinity, minHeight: 400)
                case .failed(let message):
                    TVNotice(title: tr("Can't Load People", comment: "The title shown in place of the people when they could not be read; the reason is under it."),
                             systemImage: "person.crop.square", message: message) {
                        Task { await loadMore() }
                    }
                case .loaded:
                    if people.isEmpty {
                        TVNotice(title: tr("No People", comment: "The title shown in place of the people when Immich has recognised nobody with a name."),
                                 systemImage: "person.crop.square",
                                 message: tr("The people Immich recognises in your photos appear here.",
                                             comment: "The line under No People on the Apple TV's People page."))
                    } else {
                        faces
                    }
                }
            }
        }
        .scrollClipDisabled()
        .task { await loadMore() }
        .onChange(of: tv.opening) { openAsked() }
        .navigationDestination(item: $opened) { person in TVTimeline(query: TimelineQuery(personId: person.id), title: person.name) }
    }

    /// The person a Top Shelf item asked for, from the faces read or else from Immich; one no longer there is let go.
    private func openAsked() {
        guard case .person(let id) = tv.opening, phase == .loaded else { return }
        tv.opening = nil
        if let person = people.first(where: { $0.id == id }) {
            opened = person
        } else if let client = tv.client {
            Task { opened = try? await client.person(id) }
        }
    }

    private var faces: some View {
        LazyVGrid(columns: tvColumns(TVMetrics.personColumns), alignment: .leading, spacing: TVMetrics.cardSpacing) {
            ForEach(people) { person in
                NavigationLink {
                    TVTimeline(query: TimelineQuery(personId: person.id), title: person.name)
                } label: {
                    if let pipeline = tv.images { PersonFaceTile(pipeline: pipeline, person: person) }
                }
                .buttonStyle(TVLiftStyle(cornerRadius: 14))
                .tvLifts()
                .onAppear { if person.id == people.last?.id { Task { await loadMore() } } }
            }
        }
    }

    /// The next page, read again until it has someone to show.
    private func loadMore() async {
        guard hasMore, !reading, let client = tv.client else { return }
        reading = true
        defer { reading = false }
        let options = PeopleOptions(show: .all, includeHidden: false)
        do {
            var added = 0
            repeat {
                let response = try await client.peoplePage(page: page, withHidden: false)
                let known = Set(people.map(\.id))
                let shown = options.shown(response.people).filter { !$0.name.isEmpty && !known.contains($0.id) }
                people += shown
                added += shown.count
                hasMore = response.hasNextPage ?? (!response.people.isEmpty && page * 100 < response.total)
                page += 1
            } while added == 0 && hasMore
            phase = .loaded
            openAsked()
        } catch is CancellationError {
        } catch {
            hasMore = false
            if people.isEmpty { phase = .failed(error.localizedDescription) }
        }
    }
}

// MARK: Places

/// The cities Immich knows, each a card of one of its photos with its name and its country on a fade, the most recently
/// visited first, as the iPhone's Places sorts them; a city opens its photos.
/// Places by country, as the iPhone groups them: the countries, most recently visited first, each opening its cities.
struct TVPlaces: View {
    @Environment(TVModel.self) private var tv
    @State private var countries: [PlacesGroup] = []
    @State private var phase = TVPhase.loading

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                TVPageTitle(tr("Places", context: "page", comment: "Places the page or group: the photos by where they were taken, as a tab, title or settings group."))
                switch phase {
                case .loading:
                    ProgressView().frame(maxWidth: .infinity, minHeight: 400)
                case .failed(let message):
                    TVNotice(title: tr("Can't Load Places", comment: "The title shown in place of the places when they could not be read; the reason is under it."),
                             systemImage: "globe", message: message) { Task { await load() } }
                case .loaded:
                    if countries.isEmpty {
                        TVNotice(title: tr("No Places", comment: "The title shown in place of the places when no photo has a place it was taken."),
                                 systemImage: "globe",
                                 message: tr("Photos with a place they were taken appear here.",
                                             comment: "The line under No Places on the Apple TV's Places page."))
                    } else {
                        grid
                    }
                }
            }
        }
        .scrollClipDisabled()
        .task { await load() }
    }

    private var grid: some View {
        LazyVGrid(columns: tvColumns(TVMetrics.cityColumns), alignment: .leading, spacing: TVMetrics.cardSpacing) {
            ForEach(countries) { country in
                NavigationLink { TVCountryPage(title: Self.title(country), cities: country.places) } label: {
                    if let pipeline = tv.images { PlaceCountryCard(pipeline: pipeline, title: Self.title(country), places: country.places) }
                }
                .buttonStyle(TVLiftStyle(cornerRadius: TVMetrics.cardRadius))
                .tvLifts()
            }
        }
    }

    static func title(_ country: PlacesGroup) -> String {
        if case .country(let name)? = country.header { return name }
        return tr("Unknown Country", comment: "The name of the card for the photos whose place has no country, among the places grouped by country.")
    }

    private func load() async {
        guard let client = tv.client else { return }
        phase = .loading
        do {
            let places = try await client.exploreCities().filter { $0.visibility != "locked" && $0.exifInfo?.city?.isEmpty == false }
            // Until each city's exact last visit is read, the date of the photo Immich sends for it.
            var visits: [String: Date] = [:]
            for place in places {
                guard let city = place.exifInfo?.city, let date = ImmichDate.parse(place.localDateTime) else { continue }
                visits[city] = date
            }
            countries = PlacesOptions(groupBy: .country, sortBy: .recentVisit).groups(places, visits: visits)
            phase = .loaded
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}

/// A country's cities, in the order of the countries' page, each opening its photos.
struct TVCountryPage: View {
    let title: String
    let cities: [AssetResponse]
    @Environment(TVModel.self) private var tv

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                TVPageTitle(title)
                LazyVGrid(columns: tvColumns(TVMetrics.cityColumns), alignment: .leading, spacing: TVMetrics.cardSpacing) {
                    ForEach(cities, id: \.id) { place in
                        NavigationLink { TVCityPage(city: place.exifInfo?.city ?? "") } label: {
                            if let pipeline = tv.images { PlaceCityTile(pipeline: pipeline, place: place, showsCountry: false) }
                        }
                        .buttonStyle(TVLiftStyle(cornerRadius: TVMetrics.cardRadius))
                        .tvLifts()
                    }
                }
            }
        }
        .scrollClipDisabled()
    }
}

// MARK: Memories

/// The memories Immich made for today, as the iPhone's Memories shows them: cards of three photos each; a click plays
/// the memory as a story, which goes on to the next as one ends.
struct TVMemories: View {
    @Environment(TVModel.self) private var tv
    @State private var memories: [ExploreMemory] = []
    @State private var phase = TVPhase.loading
    @State private var enabled = true
    @State private var duration = 5
    @State private var playing: TVMemoryPlay?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                TVPageTitle(tr("Memories", comment: "Memories the page or row: photos from this day in earlier years, as a tab, title or row."))
                switch phase {
                case .loading:
                    ProgressView().frame(maxWidth: .infinity, minHeight: 400)
                case .failed(let message):
                    TVNotice(title: tr("Can't Load Memories", comment: "The title shown in place of the memories when they could not be read; the reason is under it."),
                             systemImage: "sparkles.rectangle.stack", message: message) {
                        Task { await load() }
                    }
                case .loaded:
                    if !enabled {
                        TVNotice(title: tr("Memories Are Off", comment: "The title on the Apple TV's Memories page when memories are turned off in the Immich account."),
                                 systemImage: "sparkles.rectangle.stack",
                                 message: tr("Memories are turned off in your Immich account's settings.",
                                             comment: "The line under Memories Are Off on the Apple TV's Memories page."))
                    } else if memories.isEmpty {
                        TVNotice(title: tr("No Memories Today", comment: "The title on the Apple TV's Memories page when Immich has no memories for today."),
                                 systemImage: "sparkles.rectangle.stack",
                                 message: tr("Immich makes memories of this day in earlier years.",
                                             comment: "The line under No Memories Today on the Apple TV's Memories page."))
                    } else {
                        cards
                    }
                }
            }
        }
        .scrollClipDisabled()
        .task { await load() }
        .onChange(of: tv.opening) { playAsked() }
        .fullScreenCover(item: $playing) { play in TVMemoryStory(memories: play.memories, start: play.start, duration: duration) }
    }

    /// A memory a Top Shelf item asked for, played once the memories are read; one no longer there is let go.
    private func playAsked() {
        guard case .memory(let id) = tv.opening, phase == .loaded else { return }
        tv.opening = nil
        if let index = memories.firstIndex(where: { $0.id == id }) {
            playing = TVMemoryPlay(memories: memories, start: index)
        }
    }

    private var cards: some View {
        LazyVGrid(columns: tvColumns(TVMetrics.memoryColumns), alignment: .leading, spacing: TVMetrics.cardSpacing) {
            ForEach(Array(memories.enumerated()), id: \.element.id) { index, memory in
                Button { playing = TVMemoryPlay(memories: memories, start: index) } label: {
                    if let pipeline = tv.images { MemoryCard(pipeline: pipeline, memory: memory) }
                }
                .buttonStyle(TVLiftStyle(cornerRadius: TVMetrics.cardRadius))
                .tvLifts()
            }
        }
    }

    /// As the iPhone reads them: none without photos the account may see, and the account's setting for how long each
    /// photo shows.
    private func load() async {
        guard let client = tv.client else { return }
        phase = .loading
        #if DEBUG
        // A development build shows memories made of the library's own photos (`-tvFakeMemories`), as the demo server
        // has none for the day.
        if UserDefaults.standard.bool(forKey: "tvFakeMemories"), let found = try? await client.searchPage(AdvancedSearchRequest(size: 24), smart: false) {
            let assets = found.items
            memories = [3, 8, 12].enumerated().map { offset, count in
                ExploreMemory(id: "debug-\(offset)", type: "on_this_day", data: .init(year: 2018 + offset),
                              assets: Array(assets.dropFirst(offset * 4).prefix(count)), memoryAt: "2018-11-26T00:00:00.000Z")
            }
            phase = .loaded
            if UserDefaults.standard.bool(forKey: "tvPlayMemory") { playing = TVMemoryPlay(memories: memories, start: 1) }
            return
        }
        #endif
        do {
            // A key made before the TV's keys could read preferences (`userPreference.read`) plays memories with the
            // default duration rather than failing.
            let preferences = try? await client.explorePreferences()
            enabled = preferences?.memories?.enabled ?? true
            duration = max(1, preferences?.memories?.duration ?? 5)
            guard enabled else {
                phase = .loaded
                return
            }
            memories = try await client.exploreMemories(page: 1).map { memory in
                var visible = memory
                visible.assets.removeAll { $0.visibility == "locked" }
                return visible
            }
            .filter { !$0.assets.isEmpty }
            phase = .loaded
            playAsked()
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}

/// The memories a story plays, and which one it starts at.
struct TVMemoryPlay: Identifiable {
    let id = UUID()
    let memories: [ExploreMemory]
    let start: Int
}
