import SwiftUI
import VersoCore

struct AlbumsView: View {
    @Environment(LibrarySession.self) private var session
    // Albums: the same settings and defaults as the albums page of the Immich web app.
    @AppStorage("albums.filter") private var filter = AlbumsFilter.all
    @AppStorage("albums.groupBy") private var groupBy = AlbumsGroupBy.year
    @AppStorage("albums.groupOrder") private var groupOrder = AlbumsSortOrder.descending
    @AppStorage("albums.sortBy") private var sortBy = AlbumsSortBy.mostRecentPhoto
    @AppStorage("albums.sortOrder") private var sortOrder = AlbumsSortOrder.descending
    @AppStorage("albums.view") private var viewMode = AlbumsViewMode.cover
    @AppStorage("albums.collapsedGroups") private var collapsedGroups = "{}"
    @AppStorage(CardSize.key) private var cardSize = 0
    @State private var cardZoom = CardZoom()
    @State private var listSelection: Set<Album.ID> = []
    @Environment(PageNavigation.self) private var navigation
    @AppStorage(SmartAlbums.enabledKey) private var smartAlbumsOn = false
    /// New Smart Album's sheet, or a smart album's to edit.
    @State private var smartDraft: SmartAlbumDraft?
    @State private var deletingSmart: SmartAlbum?

    /// The smart albums, first on the page, while Settings shows them.
    private var smart: [SmartAlbum] { smartAlbumsOn ? session.services.smartAlbums.albums : [] }

    /// The album cards at each size.
    private static let cards = CardLayout(widths: [200, 240, 300, 370, 450])

    private var arrangement: AlbumsOptions {
        AlbumsOptions(filter: filter, groupBy: groupBy, groupOrder: groupOrder, sortBy: sortBy, sortOrder: sortOrder)
    }

    var body: some View {
        let groups = arrangement.groups(session.albums, userID: session.user?.id)
        let smart = self.smart
        Group {
            if groups.isEmpty && !smart.isEmpty {
                covers(groups, smart: smart)
            } else if groups.isEmpty && !session.albums.isEmpty {
                ContentUnavailableView {
                    Label("No Matching Albums", systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text("No albums match the selected filter.")
                } actions: {
                    Button("Show All Albums") { filter = .all }
                }
            } else if groups.isEmpty {
                ContentUnavailableView("No Albums", systemImage: "rectangle.stack",
                                       description: Text("Albums you create or that are shared with you appear here."))
            } else if viewMode == .list {
                VStack(spacing: 0) {
                    smartStrip(smart)
                    list(groups)
                }
            } else {
                covers(groups, smart: smart)
            }
        }
        .navigationTitle("Albums")
        .navigationDestination(for: Album.self) { album in
            AlbumDetailView(id: album.id)
        }
        .navigationDestination(for: SmartAlbumLink.self) { link in
            SmartAlbumView(id: link.id)
        }
        .sheet(item: $smartDraft) { draft in
            SmartAlbumEditor(draft: draft) { saved in
                if draft.albumID == nil { navigation.open(SmartAlbumLink(id: saved.id)) }
            }
        }
        .confirmationDialog("Delete “\(deletingSmart?.name ?? "")”?", isPresented: deletingSmartShown, titleVisibility: .visible, presenting: deletingSmart) { album in
            Button("Delete Smart Album", role: .destructive) { session.services.smartAlbums.delete(album.id) }
        } message: { _ in
            Text("The smart album goes from your Apple devices. The photos it shows stay in your library.")
        }
        .pageToolbar("albums") {
            ToolbarItem(id: "show", placement: .principal) {
                // The albums move to their new places.
                ToolbarModePicker(selection: $filter.animation(.smooth(duration: 0.35)), options: AlbumsFilter.allCases) { $0.title }
            }
            if viewMode == .cover { CardSizeToolbarItems(size: $cardSize, zoom: cardZoom) }
            ToolbarItem(id: "viewOptions") { viewOptions }
            // An icon of its own, apart from the zoom's +: New Album straight away, or, while smart albums are on, a menu
            // of the two kinds, as the iPhone's.
            ToolbarItem(id: "newAlbum") {
                if smartAlbumsOn {
                    Menu {
                        Button("New Album…") { session.albumActions.newAlbum() }
                        Button("New Smart Album…") { smartDraft = SmartAlbumDraft() }
                    } label: {
                        Label("New Album", systemImage: "rectangle.stack.badge.plus")
                    }
                    .help("New Album")
                } else {
                    Button { session.albumActions.newAlbum() } label: { Label("New Album", systemImage: "rectangle.stack.badge.plus") }
                        .help("New Album")
                }
            }
        }
        .cardSizeCommands(viewMode == .cover ? $cardSize : nil, zoom: cardZoom)
        .task { await session.reloadAlbums() }
    }

    private var deletingSmartShown: Binding<Bool> {
        Binding(get: { deletingSmart != nil }, set: { shown in if !shown { deletingSmart = nil } })
    }

    /// A smart album's menu, on its card and its button: open it, edit its name and rules, or delete it.
    @ViewBuilder private func smartMenu(_ album: SmartAlbum) -> some View {
        Button("Open") { navigation.open(SmartAlbumLink(id: album.id)) }
        Button("Edit Smart Album…") { smartDraft = SmartAlbumDraft(editing: album) }
        Divider()
        Button("Delete Smart Album…", role: .destructive) { deletingSmart = album }
    }

    /// The list's smart albums, above it: a button each, as the list has no cards.
    @ViewBuilder private func smartStrip(_ smart: [SmartAlbum]) -> some View {
        if !smart.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    Text("Smart Albums").font(.headline)
                    ForEach(smart) { album in
                        Button { navigation.open(SmartAlbumLink(id: album.id)) } label: { Label(album.name, systemImage: "gearshape") }
                            .buttonStyle(.bordered)
                            .help(album.summary)
                            .contextMenu { smartMenu(album) }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
            }
            Divider()
        }
    }

    private func covers(_ groups: [AlbumsGroup], smart: [SmartAlbum]) -> some View {
        // Which groups are collapsed, kept for each grouping as Immich keeps them ({"Year": ["year-2024"]}).
        let grouping = arrangement.effectiveGroupBy.rawValue
        let collapsed = Set(albumsCollapsed(stored: collapsedGroups, groupBy: grouping))
        return ScrollView {
            // Cards at every size, as on the iPhone.
            LazyVGrid(columns: Self.cards.columns(cardSize), spacing: 24, pinnedViews: [.sectionHeaders]) {
                if !smart.isEmpty {
                    Section {
                        ForEach(smart) { album in
                            SmartAlbumCard(album: album)
                                .onTapGesture { navigation.open(SmartAlbumLink(id: album.id)) }
                                .accessibilityAddTraits(.isButton)
                                .accessibilityAction { navigation.open(SmartAlbumLink(id: album.id)) }
                                .contextMenu { smartMenu(album) }
                        }
                    } header: {
                        SectionHeader(title: String(localized: "Smart Albums"), count: smart.count)
                            .padding(.horizontal, -10)
                    }
                }
                ForEach(groups) { group in
                    let isCollapsed = collapsed.contains(group.id)
                    Section {
                        if !isCollapsed {
                            ForEach(group.albums) { album in
                                // Opened by a click on it rather than as a link, so the sharing chip in its corner takes
                                // its own clicks.
                                AlbumCard(album: album, links: session.sharing.links.filter { $0.album?.id == album.id })
                                .cardZoomItem(album.id)
                                .contentShape(Rectangle())
                                .onTapGesture { navigation.open(album) }
                                .accessibilityAddTraits(.isButton)
                                .accessibilityAction { navigation.open(album) }
                                // Files dropped on an album's cover join it, as on its sidebar row.
                                .modifier(UploadDropModifier(queue: session.upload, albumID: album.id,
                                                             viewOnly: album.canEdit(session.user?.id) ? nil : album.albumName)) // Upload
                                    .contextMenu {
                                        MacAlbumWindowMenu(albumID: album.id) // MacIntegration
                                        Divider()
                                        CrosslinkMenuItems(item: .album(album.id)) // Crosslink
                                    }
                            }
                        }
                    } header: {
                        if let header = group.header {
                            // Like Immich, a group header collapses and expands its group.
                            Button {
                                let toggled = albumsCollapseToggled(stored: collapsedGroups, groupId: group.id, groupBy: grouping)
                                withAnimation(.smooth(duration: 0.3)) { collapsedGroups = toggled }
                            } label: {
                                SectionHeader(title: title(header), disclosure: isCollapsed ? .collapsed : .expanded, count: group.albums.count)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, -10)
                            .accessibilityHint(isCollapsed ? Text("Shows the albums in this group") : Text("Hides the albums in this group"))
                        }
                    }
                }
            }
            .cardGrid(Self.cards)
            .padding(20)
        }
        .cardZoom($cardSize, cardZoom)
        .fastWheelScrolling()
    }

    private func list(_ groups: [AlbumsGroup]) -> some View {
        Table(of: Album.self, selection: $listSelection, sortOrder: tableSort) {
            TableColumn("Title", value: \Album.albumName, comparator: .localizedStandard) { album in
                HStack(spacing: 8) {
                    RemoteThumbnail(pipeline: session.pipeline, assetID: album.albumThumbnailAssetId)
                        .frame(width: 28, height: 28)
                        .clipShape(.rect(cornerRadius: 4))
                    Text(album.albumName).lineLimit(1)
                    if album.shared { Image(systemName: "person.2.fill").foregroundStyle(.secondary).help("Shared") }
                }
            }
            TableColumn("Item Count", value: \Album.assetCount) { Text($0.assetCount, format: .number) }
                .width(min: 60, ideal: 80)
            TableColumn("Date Modified", value: \Album.listDateModified) { Text(Self.instant($0.updatedAt)) }
            TableColumn("Date Created", value: \Album.listDateCreated) { Text(Self.instant($0.createdAt)) }
            TableColumn("Most Recent Photo", value: \Album.listMostRecentPhoto) { Text(Self.photoDay($0.endDate)) }
            TableColumn("Oldest Photo", value: \Album.listOldestPhoto) { Text(Self.photoDay($0.startDate)) }
        } rows: {
            // Files dropped on an album's row join it, as on its cover.
            ForEach(groups) { group in
                if let header = group.header {
                    Section(title(header)) {
                        ForEach(group.albums) { album in TableRow(album).dropDestination(for: URL.self) { importFiles($0, into: album) } }
                    }
                } else {
                    ForEach(group.albums) { album in TableRow(album).dropDestination(for: URL.self) { importFiles($0, into: album) } }
                }
            }
        }
        .contextMenu(forSelectionType: Album.ID.self) { ids in
            if ids.count == 1, let id = ids.first {
                MacAlbumWindowMenu(albumID: id) // MacIntegration
                Divider()
                CrosslinkMenuItems(item: .album(id)) // Crosslink
            }
        } primaryAction: { ids in
            if let album = session.albums.first(where: { ids.contains($0.id) }) { navigation.open(album) }
        }
    }

    /// Files from Finder dropped on an album's row in the list: imported into the album, unless the account may only
    /// view it (a row's drop cannot be refused as it comes, so the import panel says why).
    private func importFiles(_ urls: [URL], into album: Album) {
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty, !UploadDropPolicy.isInternal([]) else { return }
        guard album.canEdit(session.user?.id) else {
            session.upload.lastError = String(localized: "You can view “\(album.albumName)” but not add to it.")
            return
        }
        session.upload.enqueue(files, albumID: album.id)
    }

    /// The table's column headers choose the sort, like the headers of Immich's list view.
    private var tableSort: Binding<[KeyPathComparator<Album>]> {
        Binding {
            [Self.comparator(sortBy, sortOrder)]
        } set: { comparators in
            guard let first = comparators.first,
                  let option = AlbumsSortBy.allCases.first(where: { Self.comparator($0, .ascending).keyPath == first.keyPath }) else { return }
            if option != sortBy {
                sortBy = option
                sortOrder = option.defaultOrder
            } else {
                sortOrder = first.order == .forward ? .ascending : .descending
            }
        }
    }

    private static func comparator(_ option: AlbumsSortBy, _ order: AlbumsSortOrder) -> KeyPathComparator<Album> {
        let order: SortOrder = order == .ascending ? .forward : .reverse
        return switch option {
        case .title: KeyPathComparator(\Album.albumName, comparator: .localizedStandard, order: order)
        case .itemCount: KeyPathComparator(\Album.assetCount, order: order)
        case .dateModified: KeyPathComparator(\Album.listDateModified, order: order)
        case .dateCreated: KeyPathComparator(\Album.listDateCreated, order: order)
        case .mostRecentPhoto: KeyPathComparator(\Album.listMostRecentPhoto, order: order)
        case .oldestPhoto: KeyPathComparator(\Album.listOldestPhoto, order: order)
        }
    }

    /// Album edits happened at a moment in time: shown in the Mac's time zone.
    private static func instant(_ value: String?) -> String {
        value.flatMap(ImmichDate.parse)?.formatted(date: .abbreviated, time: .omitted) ?? ""
    }

    /// Photo dates are the photo's own wall-clock day at UTC midnight: shown in UTC so they don't shift.
    private static func photoDay(_ value: String?) -> String {
        value.flatMap(ImmichDate.parse)?.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: TimeZone(identifier: "UTC")!)) ?? ""
    }

    private var viewOptions: some View {
        Menu {
            Picker("View", selection: $viewMode) {
                ForEach(AlbumsViewMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
            // No Section around these: an inline picker in a menu already shows its label as the heading.
            Group {
                Picker("Group By", selection: Binding(
                    get: { arrangement.effectiveGroupBy },
                    set: { option in
                        guard groupBy != option else { return }
                        withAnimation(.smooth(duration: 0.35)) {
                            groupBy = option
                            groupOrder = option.defaultOrder
                        }
                    }
                )) {
                    ForEach(AlbumsGroupBy.allCases) { option in
                        Text(option.title).tag(option).disabled(!arrangement.allows(option))
                    }
                }
                .pickerStyle(.inline)
                orderPicker("Group Order", $groupOrder.animation(.smooth(duration: 0.35))).disabled(arrangement.effectiveGroupBy == .none)
                if viewMode == .cover {
                    let groupBy = arrangement.effectiveGroupBy
                    Button("Expand All Groups") {
                        let expanded = albumsCollapsedSet(stored: collapsedGroups, groupIds: [], groupBy: groupBy.rawValue)
                        withAnimation(.smooth(duration: 0.3)) { collapsedGroups = expanded }
                    }
                    .disabled(groupBy == .none)
                    Button("Collapse All Groups") {
                        let ids = arrangement.groups(session.albums, userID: session.user?.id).map(\.id)
                        let collapsed = albumsCollapsedSet(stored: collapsedGroups, groupIds: ids, groupBy: groupBy.rawValue)
                        withAnimation(.smooth(duration: 0.3)) { collapsedGroups = collapsed }
                    }
                    .disabled(groupBy == .none)
                }
            }
            Group {
                Picker("Sort By", selection: Binding(
                    get: { sortBy },
                    set: { option in
                        guard sortBy != option else { return }
                        withAnimation(.smooth(duration: 0.35)) {
                            sortBy = option
                            sortOrder = option.defaultOrder
                        }
                    }
                )) {
                    ForEach(AlbumsSortBy.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
                orderPicker("Album Order", $sortOrder.animation(.smooth(duration: 0.35)))
            }
        } label: {
            Label("View Options", systemImage: "line.3.horizontal.decrease")
        }
        .menuIndicator(.hidden)
        .help("View Options")
    }

    private func orderPicker(_ title: LocalizedStringKey, _ order: Binding<AlbumsSortOrder>) -> some View {
        Picker(title, selection: order) {
            ForEach(AlbumsSortOrder.allCases) { Text($0.title).tag($0) }
        }
    }

    private func title(_ header: AlbumsGroup.Header) -> String {
        switch header {
        case .year(let year): String(year)
        case .unknownYear: String(localized: "Unknown Year")
        case .mine: String(localized: "My Albums")
        case .owner(let name): name
        }
    }
}

/// Sort keys for the list view's columns. Albums without the date sort as the oldest.
private extension Album {
    var listDateModified: Date { updatedAt.flatMap(ImmichDate.parse) ?? .distantPast }
    var listDateCreated: Date { createdAt.flatMap(ImmichDate.parse) ?? .distantPast }
    var listMostRecentPhoto: Date { endDate.flatMap(ImmichDate.parse) ?? .distantPast }
    var listOldestPhoto: Date { startDate.flatMap(ImmichDate.parse) ?? .distantPast }
}

/// How far an album reaches, in a cover's corner, as its header names it; nothing for a private album, the usual
/// case. With a link, a click copies its address.
struct AlbumReachChip: View {
    @Environment(LibrarySession.self) private var session
    let reach: SharingReach
    let links: [SharedLink]

    var body: some View {
        if reach.isShared {
            let chip = SharingReachIcon(reach: reach)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(.black.opacity(0.45), in: Circle())
            let working = links.filter { !$0.isExpired }
            if let link = working.first(where: { reach != .publicLink || !$0.hasPassword }) {
                Button {
                    Task { if let url = try? await session.client.sharingPublicURL(link) { SharingClipboard.copy(url) } }
                } label: { chip }
                .buttonStyle(.plain)
                .help(String(localized: "\(reach.title). Click to copy the link."))
            } else {
                chip.help(reach.title)
            }
        }
    }
}
