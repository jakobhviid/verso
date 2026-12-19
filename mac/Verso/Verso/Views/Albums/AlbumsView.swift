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
                    Label(tr("No Matching Albums", comment: "The title shown on the Albums page when the filter in its toolbar (such as Shared with Me) leaves no album to show."),
                          systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text(tr("No albums match the selected filter.", comment: "Shown on the Albums page under No Matching Albums."))
                } actions: {
                    Button(tr("Show All Albums", comment: "The button on the Albums page that sets its filter back to all albums, when the filter left none to show.")) { filter = .all }
                }
            } else if groups.isEmpty {
                ContentUnavailableView(tr("No Albums", comment: "The title shown on the Albums page when the account has no albums."), systemImage: "rectangle.stack",
                                       description: Text(tr("Albums you create or that are shared with you appear here.", comment: "Shown on the Albums page under No Albums.")))
            } else if viewMode == .list {
                VStack(spacing: 0) {
                    smartStrip(smart)
                    list(groups)
                }
            } else {
                covers(groups, smart: smart)
            }
        }
        .navigationTitle(tr("Albums", context: "page", comment: "The name of the page of every album, in the sidebar and as the window's title."))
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
        .confirmationDialog(tr("Delete “{name}”?", ["name": deletingSmart?.name ?? ""],
                               comment: "The title of the confirmation that asks before deleting a smart album; {name} is the smart album's name."),
                            isPresented: deletingSmartShown, titleVisibility: .visible, presenting: deletingSmart) { album in
            Button(tr("Delete Smart Album", comment: "The button in the confirmation that deletes a smart album, an album Verso fills by rules and keeps on the person's Apple devices."),
                   role: .destructive) { session.services.smartAlbums.delete(album.id) }
        } message: { _ in
            Text(tr("The smart album goes from your Apple devices. The photos it shows stay in your library.", comment: "The message of the confirmation that asks before deleting a smart album."))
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
                        Button(tr("New Album…", comment: "The menu item that opens a sheet to name a new, empty album on the server.")) { session.albumActions.newAlbum() }
                        Button(tr("New Smart Album…", comment: "The menu item that opens a sheet to make a smart album, an album Verso fills by rules and keeps on the person's Apple devices.")) {
                            smartDraft = SmartAlbumDraft()
                        }
                    } label: {
                        Label(Self.newAlbum, systemImage: "rectangle.stack.badge.plus")
                    }
                    .help(Self.newAlbum)
                } else {
                    Button { session.albumActions.newAlbum() } label: { Label(Self.newAlbum, systemImage: "rectangle.stack.badge.plus") }
                        .help(Self.newAlbum)
                }
            }
        }
        .cardSizeCommands(viewMode == .cover ? $cardSize : nil, zoom: cardZoom)
        .task { await session.reloadAlbums() }
    }

    /// The toolbar's button, or menu, for a new album.
    private static var newAlbum: String {
        tr("New Album", comment: "The title of the sheet that names a new album, and the name of the toolbar button that opens it.")
    }

    private var deletingSmartShown: Binding<Bool> {
        Binding(get: { deletingSmart != nil }, set: { shown in if !shown { deletingSmart = nil } })
    }

    /// A smart album's menu, on its card and its button: open it, edit its name and rules, or delete it.
    @ViewBuilder private func smartMenu(_ album: SmartAlbum) -> some View {
        Button(tr("Open", comment: "A button or menu item that opens the chosen item.")) { navigation.open(SmartAlbumLink(id: album.id)) }
        Button(tr("Edit Smart Album…", comment: "A menu item or button that opens a sheet to change a smart album's name and rules.")) { smartDraft = SmartAlbumDraft(editing: album) }
        Divider()
        Button(tr("Delete Smart Album…", comment: "A menu item or button that asks, then deletes a smart album; the photos it shows stay in the library."), role: .destructive) { deletingSmart = album }
    }

    /// The heading over the smart albums, in either view.
    private static var smartAlbums: String {
        tr("Smart Albums", comment: "The heading over the smart albums on the Albums page: albums Verso fills by rules and keeps on the person's Apple devices.")
    }

    /// The list's smart albums, above it: a button each, as the list has no cards.
    @ViewBuilder private func smartStrip(_ smart: [SmartAlbum]) -> some View {
        if !smart.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    Text(Self.smartAlbums).font(.headline)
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
                        SectionHeader(title: Self.smartAlbums, count: smart.count)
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
                                        AlbumPinMenuItem(album: album)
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
                            .accessibilityHint(isCollapsed
                                ? Text(tr("Shows the albums in this group", comment: "What VoiceOver says a collapsed group's heading on the Albums page does when clicked."))
                                : Text(tr("Hides the albums in this group", comment: "What VoiceOver says an expanded group's heading on the Albums page does when clicked.")))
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
            TableColumn(tr("Title", comment: "A column of the Albums page's list: each album's name."), value: \Album.albumName, comparator: .localizedStandard) { album in
                HStack(spacing: 8) {
                    RemoteThumbnail(pipeline: session.pipeline, assetID: album.albumThumbnailAssetId)
                        .frame(width: 28, height: 28)
                        .clipShape(.rect(cornerRadius: 4))
                    Text(album.albumName).lineLimit(1)
                    if album.isPinned == true {
                        Image(systemName: "pin.fill").foregroundStyle(.secondary).help(AlbumPinMenuItem.pinned)
                    }
                    if album.shared {
                        Image(systemName: "person.2.fill").foregroundStyle(.secondary)
                            .help(tr("Shared", comment: "The tooltip of the icon beside an album's name in the Albums page's list: the album is shared with other people."))
                    }
                }
            }
            TableColumn(tr("Item Count", comment: "A column of the Albums page's list: how many photos and videos each album holds."), value: \Album.assetCount) {
                Text($0.assetCount, format: .number)
            }
                .width(min: 60, ideal: 80)
            TableColumn(tr("Date Modified", comment: "A column of the Albums page's list: when each album was last changed."), value: \Album.listDateModified) {
                Text(Self.instant($0.updatedAt))
            }
            TableColumn(tr("Date Created", comment: "A column of the Albums page's list: when each album was made."), value: \Album.listDateCreated) {
                Text(Self.instant($0.createdAt))
            }
            TableColumn(tr("Most Recent Photo", comment: "A column of the Albums page's list: the date of each album's newest photo."), value: \Album.listMostRecentPhoto) {
                Text(Self.photoDay($0.endDate))
            }
            TableColumn(tr("Oldest Photo", comment: "A column of the Albums page's list: the date of each album's oldest photo."), value: \Album.listOldestPhoto) {
                Text(Self.photoDay($0.startDate))
            }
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
                if let album = session.albums.first(where: { $0.id == id }) { AlbumPinMenuItem(album: album) }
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
            session.upload.lastError = tr("You can view “{name}” but not add to it.", ["name": album.albumName],
                                          comment: "Shown when files are dropped on a shared album the person may only view; {name} is the album's name.")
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
            Picker(tr("View", context: "noun", comment: "A heading in the Albums page's View Options menu, over the choice between album covers and a list."), selection: $viewMode) {
                ForEach(AlbumsViewMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
            // No Section around these: an inline picker in a menu already shows its label as the heading.
            Group {
                Picker(tr("Group By", comment: "A heading in the Albums page's View Options menu, over the choices of how albums are grouped (by year, by owner)."), selection: Binding(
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
                orderPicker(tr("Group Order", comment: "A heading in the Albums page's View Options menu, over the choice of ascending or descending order of the groups."), $groupOrder.animation(.smooth(duration: 0.35))).disabled(arrangement.effectiveGroupBy == .none)
                if viewMode == .cover {
                    let groupBy = arrangement.effectiveGroupBy
                    Button(tr("Expand All Groups", comment: "The menu item in the Albums page's View Options menu that opens every group of albums.")) {
                        let expanded = albumsCollapsedSet(stored: collapsedGroups, groupIds: [], groupBy: groupBy.rawValue)
                        withAnimation(.smooth(duration: 0.3)) { collapsedGroups = expanded }
                    }
                    .disabled(groupBy == .none)
                    Button(tr("Collapse All Groups", comment: "The menu item in the Albums page's View Options menu that closes every group of albums, leaving their headings.")) {
                        let ids = arrangement.groups(session.albums, userID: session.user?.id).map(\.id)
                        let collapsed = albumsCollapsedSet(stored: collapsedGroups, groupIds: ids, groupBy: groupBy.rawValue)
                        withAnimation(.smooth(duration: 0.3)) { collapsedGroups = collapsed }
                    }
                    .disabled(groupBy == .none)
                }
            }
            Group {
                Picker(tr("Sort By", comment: "A heading in the Albums page's View Options menu, over the choices of how albums are sorted."), selection: Binding(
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
                orderPicker(tr("Album Order", comment: "A heading in the Albums page's View Options menu, over the choice of ascending or descending order of the albums."),
                            $sortOrder.animation(.smooth(duration: 0.35)))
            }
        } label: {
            Label(tr("View Options", comment: "The name and tooltip of the toolbar menu on the Albums page that chooses how albums are shown, grouped and sorted."),
                  systemImage: "line.3.horizontal.decrease")
        }
        .menuIndicator(.hidden)
        .help(tr("View Options", comment: "The name and tooltip of the toolbar menu on the Albums page that chooses how albums are shown, grouped and sorted."))
    }

    private func orderPicker(_ title: String, _ order: Binding<AlbumsSortOrder>) -> some View {
        Picker(title, selection: order) {
            ForEach(AlbumsSortOrder.allCases) { Text($0.title).tag($0) }
        }
    }

    private func title(_ header: AlbumsGroup.Header) -> String {
        switch header {
        case .year(let year): String(year)
        case .unknownYear: tr("Unknown Year", comment: "The heading of the group of albums whose photos have no date, on the Albums page grouped by year.")
        case .mine: tr("My Albums", comment: "The heading of the group of the person's own albums, on the Albums page grouped by owner.")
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
/// Pin Album or Unpin Album, for the album's owner where the server keeps pins (Immich v4), as Immich's apps offer it:
/// a pinned album comes first on the Albums page, for everyone it is shared with.
struct AlbumPinMenuItem: View {
    @Environment(LibrarySession.self) private var session
    let album: Album

    static let pinned = tr("Pinned", comment: "The tooltip of the pin on an album's cover and beside its name in the Albums page's list: its owner pinned it, so it comes first.")

    var body: some View {
        if album.canPin(session.user?.id) {
            let pinned = album.isPinned == true
            Button(pinned
                   ? tr("Unpin Album", comment: "The menu item, for an album's owner, that unpins the album: it no longer comes first on the Albums page.")
                   : tr("Pin Album", comment: "The menu item, for an album's owner, that pins the album: it comes first on the Albums page, for everyone it is shared with too.")) {
                Task {
                    do {
                        _ = try await session.client.updateAlbum(album.id, AlbumUpdate(isPinned: !pinned))
                        await session.reloadAlbums()
                    } catch { session.handle(error) }
                }
            }
        }
    }
}

/// The pin in the top left corner of a pinned album's cover.
struct AlbumPinChip: View {
    var body: some View {
        Image(systemName: "pin.fill")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: 24, height: 24)
            .background(.black.opacity(0.45), in: Circle())
            .help(AlbumPinMenuItem.pinned)
    }
}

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
                .help(tr("{reach}. Click to copy the link.", ["reach": reach.title],
                         comment: "The tooltip of the sharing badge in the corner of an album's cover; {reach} names how far the album is shared, such as Shared publicly."))
            } else {
                chip.help(reach.title)
            }
        }
    }
}
