// Every album on iOS, as cards (ARCHITECTURE.md, "Verso on the iPhone"): the root of a tab of its own, Albums, by
// default, and a page Collections pushes when the tab bar does not hold it. The cards come in the five sizes every card
// page shares (CardSize): the Mac's cards, two to a row on iPhone at the smallest, then one; a pinch goes through them,
// as do Zoom Out and Zoom In in View Options. The albums are in sections by year by default, the newest first, as on
// the Mac and in Immich; View Options offers Photos' own (My Albums, then Shared with Me), by owner or none, and the
// order. Above the albums a search field over their titles and a segmented control for all of them, the account's own
// or those shared with it sit hidden at rest, above the top of the page, and come into view as the page is pulled down,
// as Mail's and Settings' search does (CardGrid's `finder`); a pull further reads the albums again. New Album in the
// toolbar. A card pushes its album as a `Route`, into the stack of the tab it is in. With Smart Albums on (the
// account's Verso Settings), the smart albums come first, in a section of their own, and New Album's button is a menu
// that offers New Smart Album too (SmartAlbumViews).

import SwiftUI
import VersoCore

struct AlbumsView: View {
    let session: LibrarySession
    @Environment(\.accountInTopBar) private var accountInTopBar
    @Environment(LibraryChrome.self) private var accountChrome: LibraryChrome?

    // The same settings as the Mac's albums page and Immich's, under the same names, with Photos' sections as iOS's own:
    // by year by default, as the Mac's and Immich's `albums.groupBy`.
    @AppStorage("albums.sections") private var sectioning = AlbumsSectioning.year
    @AppStorage("albums.groupOrder") private var groupOrder = AlbumsSortOrder.descending
    @AppStorage("albums.sortBy") private var sortBy = AlbumsSortBy.mostRecentPhoto
    @AppStorage("albums.sortOrder") private var sortOrder = AlbumsSortOrder.descending
    @AppStorage(CardSize.key) private var cardSize = 0
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.pushRoute) private var pushRoute

    @State private var query = ""
    /// The search field has the keyboard.
    @State private var searching = false
    @State private var page = CardPageWidth()
    @State private var naming = false
    @State private var newName = ""
    @State private var sharingAlbum: Album?
    @State private var renamingAlbum: Album?
    @State private var deletingAlbum: Album?
    @State private var leavingAlbum: Album?
    @State private var error: String?
    @AppStorage(SmartAlbums.enabledKey) private var smartAlbumsOn = false
    /// New Smart Album's sheet, or a smart album's to edit.
    @State private var smartDraft: SmartAlbumDraft?
    @State private var deletingSmart: SmartAlbum?

    /// The smart albums shown, first: while they are on, among the account's own, their names narrowed by the search.
    private var smart: [SmartAlbum] {
        guard smartAlbumsOn, ownership != .sharedWithMe else { return [] }
        return session.services.smartAlbums.albums.filter { query.isEmpty || $0.name.localizedStandardContains(query) }
    }

    var body: some View {
        let shown = sections(of: session.albums)
        let smart = self.smart
        // The smart albums' section, when there is one, comes before the albums'.
        let first = smart.isEmpty ? 0 : 1
        let smartSection = smart.isEmpty ? [] : [CardGridSection(id: "smart-albums", count: smart.count,
                                                                  header: AnyView(smartHeader(count: smart.count)))]
        CardGrid(
            sections: smartSection + shown.map { section in
                CardGridSection(id: section.id, count: section.albums.count,
                                header: section.title.map { AnyView(sectionHeader(section, title: $0)) })
            },
            card: { section, item, _ in
                section < first ? AnyView(smartCard(smart[item])) : AnyView(card(shown[section - first].albums[item]))
            },
            finder: AnyView(finder),
            searching: searching || !query.isEmpty,
            footer: shown.isEmpty && smart.isEmpty ? AnyView(emptyState.frame(maxWidth: .infinity).padding(.top, 48)) : nil,
            ladder: Self.ladder, size: $cardSize, regular: horizontalSizeClass == .regular,
            contentKey: [AnyHashable(shown.flatMap(\.albums)), AnyHashable(smart)],
            refresh: {
                await session.reloadAlbums()
                await session.sharing.reload()
            })
        .cardPageWidth($page, regular: horizontalSizeClass == .regular)
        // Large in the bar's row, where it stays put, as Photos' Library has it, also while the search field is hidden.
        .cardPageTitle(tr("Albums", context: "page",
                          comment: "Albums the page or group: the library's albums, as a tab, title or settings group."))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { viewOptions }
            ToolbarItem(placement: .topBarTrailing) {
                if smartAlbumsOn {
                    Menu {
                        Button(tr("New Album",
                                  comment: "The title of the sheet or question that makes a new album, and the button that opens it."), systemImage: "rectangle.stack") {
                            newName = ""
                            naming = true
                        }
                        Button(tr("New Smart Album",
                                  comment: "A menu item that opens the sheet making a smart album: one that shows the photos matching rules, kept on the person's Apple devices."), systemImage: "gearshape") {
                            smartDraft = SmartAlbumDraft()
                        }
                    } label: {
                        Label(tr("New Album",
                                 comment: "The title of the sheet or question that makes a new album, and the button that opens it."), systemImage: "rectangle.stack.badge.plus")
                    }
                } else {
                    Button(tr("New Album",
                              comment: "The title of the sheet or question that makes a new album, and the button that opens it."), systemImage: "rectangle.stack.badge.plus") {
                        newName = ""
                        naming = true
                    }
                }
            }
            AccountToolbarItems(session: session, chrome: accountChrome, shown: accountInTopBar)
        }
        .sheet(item: $smartDraft) { draft in
            SmartAlbumSheet(session: session, draft: draft) { saved in
                if draft.albumID == nil { pushRoute(.smartAlbum(saved.id)) }
            }
        }
        .confirmationDialog(tr("Delete “{album}”?", ["album": deletingSmart?.name ?? ""],
                               comment: "The question asked before a smart album is deleted. {album} is its name, as Beach Days."), isPresented: deletingSmartShown,
                            titleVisibility: .visible, presenting: deletingSmart) { album in
            Button(tr("Delete Smart Album",
                      comment: "A menu item, and the button that confirms it, that deletes a smart album; the photos it shows stay in the library."), role: .destructive) {
                session.services.smartAlbums.delete(album.id)
            }
        } message: { _ in
            Text(tr("The smart album goes from your Apple devices. The photos it shows stay in your library.",
                    comment: "The message of the question asked before a smart album is deleted. Smart albums are kept in iCloud, on the person's Apple devices alone."))
        }
        .task {
            await session.reloadAlbums()
            await session.sharing.reload()
        }
        .alert(tr("New Album",
                  comment: "The title of the sheet or question that makes a new album, and the button that opens it."), isPresented: $naming) {
            TextField(tr("Title", comment: "A text field for a new album's name."), text: $newName)
            Button(tr("Cancel",
                      comment: "A button that closes a sheet, dialog or question without doing anything."), role: .cancel) {}
            Button(tr("Save",
                      comment: "A button that keeps the changes made on the sheet or page it is on.")) { createAlbum() }
                .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text(tr("Enter a name for this album.",
                    comment: "The message of the question that asks for a new album's name."))
        }
        .alert(tr("Rename Album",
                  comment: "The title of the question that asks for an album's new name."), isPresented: renamingShown, presenting: renamingAlbum) { album in
            TextField(tr("Title", comment: "A text field for a new album's name."), text: $newName)
            Button(tr("Cancel",
                      comment: "A button that closes a sheet, dialog or question without doing anything."), role: .cancel) {}
            Button(tr("Save",
                      comment: "A button that keeps the changes made on the sheet or page it is on.")) { rename(album) }
                .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .confirmationDialog(tr("Delete Album?",
                               comment: "The question asked before an album is deleted."), isPresented: deletingShown, titleVisibility: .visible,
                            presenting: deletingAlbum) { album in
            Button(tr("Delete Album",
                      comment: "A menu item, and the button that confirms it, that deletes an album for everyone; its photos stay in the library."), role: .destructive) {
                remove(album, leaving: false)
            }
        } message: { _ in
            Text(tr("The album will be deleted for everyone. Its photos and videos stay in the library.",
                    comment: "The message of the question asked before an album is deleted."))
        }
        .confirmationDialog(tr("Leave Album?",
                               comment: "The question asked before the account leaves an album another shares with it."), isPresented: leavingShown, titleVisibility: .visible,
                            presenting: leavingAlbum) { album in
            Button(tr("Leave Album",
                      comment: "A menu item, and the button that confirms it, that takes the account out of an album another shares with it."), role: .destructive) {
                remove(album, leaving: true)
            }
        } message: { _ in
            Text(tr("You will no longer see this album until its owner shares it with you again.",
                    comment: "The message of the question asked before the account leaves an album another shares with it."))
        }
        .sheet(item: $sharingAlbum, onDismiss: { Task { await session.reloadAlbums() } }) { album in
            AlbumSharingSheet(session: session, albumID: album.id)
        }
        .alert(tr("Album Error",
                  comment: "The title of an alert that shows what went wrong making or changing an album."), isPresented: errorShown) {
            Button(tr("OK", comment: "A button that closes a message after it has been read.")) { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    // MARK: Sections

    /// The card sizes on this page: the Mac's cards, two and then one to a row on iPhone; on iPad the Mac's widths.
    static let ladder = CardLadder(compactColumns: [2, 2, 1, 1, 1], widths: [240, 240, 300, 370, 450], spacing: 14)

    /// The width the cards share: the page's, less its margins.
    private var cardPage: CardPageWidth {
        CardPageWidth(width: max(0, page.width - 32), regular: page.regular)
    }

    /// What the page searches and shows, hidden at rest above its top (CardGrid's `finder`): a search field over the
    /// albums' titles, and which albums show, all of them, the account's own or those shared with it.
    private var finder: some View {
        VStack(spacing: 10) {
            PageSearchField(prompt: tr("Search Albums",
                                       comment: "The placeholder of the search field on the Albums page, which finds albums by name."),
                            text: $query, isFocused: $searching)
            Picker(tr("Show",
                      comment: "The name of the choice of which items a page shows, as all albums or only those shared with me."),
                   selection: ownershipBinding) {
                ForEach(AlbumsOwnership.allCases) { option in Text(option.title).tag(option) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 14)
    }

    /// The segmented control's choice, kept while the app runs.
    private var ownership: AlbumsOwnership { AlbumsPageMemory.shared.ownership }

    private var ownershipBinding: Binding<AlbumsOwnership> {
        Binding(get: { AlbumsPageMemory.shared.ownership }, set: { option in AlbumsPageMemory.shared.ownership = option })
    }

    /// The Mac's arrangement, for the sections and the order, worked out by the shared core as on the Mac and Linux
    /// (`albumsSections`); the segmented control does the filtering.
    private var arrangement: AlbumsOptions {
        AlbumsOptions(filter: .all, groupBy: sectioning.groupBy ?? AlbumsGroupBy.none, groupOrder: groupOrder,
                      sortBy: sortBy, sortOrder: sortOrder)
    }

    private func sections(of albums: [Album]) -> [AlbumsSection] {
        let userID = session.user?.id
        let ownership = self.ownership
        let matching = albums.filter { album in
            ownership.includes(album, userID: userID) && (query.isEmpty || album.albumName.localizedStandardContains(query))
        }
        guard sectioning == .ownership else {
            return arrangement.groups(matching, userID: userID).map { group in
                // Under Mine, the account's own albums are all there is, and need no header saying so.
                let header = ownership == .mine && group.header == .mine ? nil : group.header
                return AlbumsSection(id: group.id, title: header.map(title), albums: group.albums)
            }
        }
        let sorted = arrangement.sorted(matching)
        guard !sorted.isEmpty else { return [] }
        // One kind shown: one section, without a header for the kind the control already names.
        switch ownership {
        case .mine: return [AlbumsSection(id: "mine", title: nil, albums: sorted)]
        case .sharedWithMe: return [AlbumsSection(id: "shared-with-me", title: nil, albums: sorted)]
        case .all: break
        }
        // Photos' own sections: the account's albums, then the ones others share with it.
        let mine = sorted.filter { AlbumsOwnership.mine.includes($0, userID: userID) }
        let others = sorted.filter { AlbumsOwnership.sharedWithMe.includes($0, userID: userID) }
        return [AlbumsSection(id: "mine", title: tr("My Albums",
                                                    comment: "A section of the Mac's sidebar and the Albums page: the account's own albums."), albums: mine),
                AlbumsSection(id: "shared-with-me", title: tr("Shared with Me",
                                                              comment: "A section of the Albums page, and a choice of which albums it shows: the albums others share with the account."), albums: others)]
            .filter { !$0.albums.isEmpty }
    }

    private func title(_ header: AlbumsGroup.Header) -> String {
        switch header {
        case .year(let year): String(year)
        case .unknownYear:
            tr("Unknown Year",
               comment: "The title of the Albums page's section of albums whose photos have no date, among sections by year.")
        case .mine: tr("My Albums",
                       comment: "A section of the Mac's sidebar and the Albums page: the account's own albums.")
        case .owner(let name): name
        }
    }

    /// A section's title and how many albums it holds.
    private func sectionHeader(_ section: AlbumsSection, title: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
            Text(section.albums.count.formatted())
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// What the page says where no album shows: none matches the search, none is shared with the account, or there
    /// are none yet.
    @ViewBuilder private var emptyState: some View {
        if !query.isEmpty {
            ContentUnavailableView.search(text: query)
        } else if ownership == .sharedWithMe {
            ContentUnavailableView(tr("No Shared Albums",
                                      comment: "The title of the Albums page, showing albums shared with me, when there are none."),
                                   systemImage: "rectangle.stack.badge.person.crop",
                                   description: Text(tr("Albums others share with you appear here.",
                                                        comment: "The message of the Albums page, showing albums shared with me, when there are none.")))
        } else {
            ContentUnavailableView {
                Label(tr("No Albums", comment: "The title of the Albums page when there are no albums to show."),
                      systemImage: "rectangle.stack")
            } description: {
                Text(ownership == .mine
                     ? tr("Albums you create appear here.",
                          comment: "The message of the Albums page, showing my albums, when there are none.")
                     : tr("Albums you create or that are shared with you appear here.",
                          comment: "The message of the Albums page, showing all albums, when there are none."))
            } actions: {
                Button(tr("New Album",
                          comment: "The title of the sheet or question that makes a new album, and the button that opens it.")) {
                    newName = ""
                    naming = true
                }
            }
        }
    }

    // MARK: Cards

    /// The smart albums' section's title and how many there are, as an album section's.
    private func smartHeader(count: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(tr("Smart Albums",
                    comment: "The title of the Albums page's first section: the smart albums, which show the photos matching rules."))
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
            Text(count.formatted())
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func smartCard(_ album: SmartAlbum) -> some View {
        SmartAlbumCard(session: session, album: album)
            .cardOpens { pushRoute(.smartAlbum(album.id)) }
            .contextMenu {
                Button(tr("Edit Smart Album",
                          comment: "A menu item that opens a smart album's rules to change them."), systemImage: "slider.horizontal.3") {
                    smartDraft = SmartAlbumDraft(editing: album)
                }
                Divider()
                Button(tr("Delete Smart Album",
                          comment: "A menu item, and the button that confirms it, that deletes a smart album; the photos it shows stay in the library."), systemImage: "trash", role: .destructive) {
                    deletingSmart = album
                }
            }
    }

    private var deletingSmartShown: Binding<Bool> {
        Binding(get: { deletingSmart != nil }, set: { shown in if !shown { deletingSmart = nil } })
    }

    private func card(_ album: Album) -> some View {
        let isOwner = album.albumOwner.map { $0.id == session.user?.id } ?? true
        return AlbumCard(session: session, album: album)
            .cardOpens { pushRoute(.album(album)) }
            .contextMenu {
                Button(tr("Share Album",
                          comment: "The title of the sheet, and a menu item opening it, that shares an album with people on the server and by links."),
                       systemImage: "person.2") { sharingAlbum = album }
                if isOwner {
                    Button(tr("Rename",
                              comment: "A button or menu item that gives the item it is on a new name."), systemImage: "pencil") {
                        newName = album.albumName
                        renamingAlbum = album
                    }
                    if album.canPin(session.user?.id) {
                        let pinned = album.isPinned == true
                        Button(pinned
                               ? tr("Unpin Album", comment: "The menu item, for an album's owner, that unpins the album: it no longer comes first on the Albums page.")
                               : tr("Pin Album", comment: "The menu item, for an album's owner, that pins the album: it comes first on the Albums page, for everyone it is shared with too."),
                               systemImage: pinned ? "pin.slash" : "pin") { pin(album, !pinned) }
                    }
                    Divider()
                    Button(tr("Delete Album",
                              comment: "A menu item, and the button that confirms it, that deletes an album for everyone; its photos stay in the library."), systemImage: "trash", role: .destructive) {
                        deletingAlbum = album
                    }
                } else {
                    Divider()
                    Button(tr("Leave Album",
                              comment: "A menu item, and the button that confirms it, that takes the account out of an album another shares with it."), systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        leavingAlbum = album
                    }
                }
            }
    }

    // MARK: View options

    /// The cards' size, how the albums are cut into sections and in which order, as on the Mac; which show is the
    /// segmented control's.
    private var viewOptions: some View {
        Menu {
            CardZoomControls(size: $cardSize, ladder: Self.ladder, page: cardPage)
            Picker(selection: sectioningBinding) {
                ForEach(AlbumsSectioning.allCases) { option in
                    Text(option.title).tag(option)
                }
            } label: {
                Label(tr("Sections",
                         comment: "A choice in the Albums page's View Options: how the albums are cut into sections."),
                      systemImage: "square.grid.2x2")
            }
            .pickerStyle(.menu)
            if sectioning == .year || sectioning == .owner {
                Picker(selection: $groupOrder) {
                    ForEach(AlbumsSortOrder.allCases) { order in Text(order.title).tag(order) }
                } label: {
                    Label(tr("Section Order",
                             comment: "A choice in the Albums page's View Options: the order of the sections, as newest year first."),
                          systemImage: "arrow.up.arrow.down.square")
                }
                .pickerStyle(.menu)
            }
            Section {
                Picker(selection: sortByBinding) {
                    ForEach(AlbumsSortBy.allCases) { option in Text(option.title).tag(option) }
                } label: {
                    Label(tr("Sort By",
                             comment: "The heading of the choice of order in a page's View Options menu."), systemImage: "arrow.up.arrow.down")
                }
                .pickerStyle(.menu)
                Picker(selection: $sortOrder) {
                    ForEach(AlbumsSortOrder.allCases) { order in Text(order.title).tag(order) }
                } label: {
                    Label(tr("Album Order",
                             comment: "A choice in the Albums page's View Options: the order of the albums within a section."),
                          systemImage: "arrow.up.arrow.down.circle")
                }
                .pickerStyle(.menu)
            }
        } label: {
            Label(tr("View Options",
                     comment: "The name of the menu in a page's bar with the page's sizes, sorting and filters; read by VoiceOver."), systemImage: "line.3.horizontal.decrease")
        }
    }

    /// Year sections need the photos' dates, so sorting by the albums' own dates leaves them out, as Immich does.
    private var sectioningBinding: Binding<AlbumsSectioning> {
        Binding {
            sectioning == .year && !arrangement.allows(.year) ? .flat : sectioning
        } set: { option in
            guard option != sectioning else { return }
            sectioning = option
            if let groupBy = option.groupBy { groupOrder = groupBy.defaultOrder }
        }
    }

    private var sortByBinding: Binding<AlbumsSortBy> {
        Binding {
            sortBy
        } set: { option in
            guard option != sortBy else { return }
            sortBy = option
            sortOrder = option.defaultOrder
        }
    }

    // MARK: Changing albums

    private var renamingShown: Binding<Bool> {
        Binding(get: { renamingAlbum != nil }, set: { shown in if !shown { renamingAlbum = nil } })
    }

    private var deletingShown: Binding<Bool> {
        Binding(get: { deletingAlbum != nil }, set: { shown in if !shown { deletingAlbum = nil } })
    }

    private var leavingShown: Binding<Bool> {
        Binding(get: { leavingAlbum != nil }, set: { shown in if !shown { leavingAlbum = nil } })
    }

    private var errorShown: Binding<Bool> {
        Binding(get: { error != nil }, set: { shown in if !shown { error = nil } })
    }

    /// Makes the album, then opens it in this tab's stack, as Photos does.
    private func createAlbum() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let push = pushRoute
        Task {
            do {
                let made = try await session.client.createAlbum(name: name, assetIDs: [])
                await session.reloadAlbums()
                push(.album(session.albums.first { $0.id == made.id }
                    ?? Album(id: made.id, albumName: made.albumName, assetCount: made.assetCount, shared: made.shared)))
            } catch {
                session.handle(error)
                self.error = error.localizedDescription
            }
        }
    }

    /// Pinned albums come first, for everyone the album is shared with (Immich v4).
    private func pin(_ album: Album, _ pinned: Bool) {
        Task {
            do {
                let updated = try await session.client.updateAlbum(album.id, AlbumUpdate(isPinned: pinned))
                session.albumActions.details[album.id] = updated
                await session.reloadAlbums()
            } catch {
                session.handle(error)
                self.error = error.localizedDescription
            }
        }
    }

    private func rename(_ album: Album) {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != album.albumName else { return }
        Task {
            do {
                let updated = try await session.client.updateAlbum(album.id, AlbumUpdate(albumName: name))
                session.albumActions.details[album.id] = updated
                await session.reloadAlbums()
            } catch {
                session.handle(error)
                self.error = error.localizedDescription
            }
        }
    }

    private func remove(_ album: Album, leaving: Bool) {
        Task {
            do {
                if leaving {
                    // Immich takes the account's own id; v4 refuses the shortcut `me`. Leaving is offered to a signed-in member.
                    guard let me = session.user?.id else { return }
                    try await session.client.removeAlbumUser(album.id, userID: me)
                } else {
                    try await session.client.deleteAlbum(album.id)
                }
                session.discardAlbumGrid(album.id)
                await session.reloadAlbums()
            } catch {
                session.handle(error)
                self.error = error.localizedDescription
            }
        }
    }
}

/// Which albums the albums page shows, as the segmented control at its top picks them: all, the account's own, or
/// those others share with it. An album whose owner the list leaves out counts as the account's own.
enum AlbumsOwnership: CaseIterable, Identifiable {
    case all, mine, sharedWithMe

    var id: Self { self }

    var title: String {
        switch self {
        case .all: tr("All",
                      comment: "A choice at the top of the Albums page: show every album, one's own and those shared with one.")
        case .mine: tr("Mine", comment: "A choice at the top of the Albums page: show the account's own albums.")
        case .sharedWithMe: tr("Shared with Me",
                               comment: "A section of the Albums page, and a choice of which albums it shows: the albums others share with the account.")
        }
    }

    func includes(_ album: Album, userID: String?) -> Bool {
        let isMine = album.albumOwner.map { $0.id == userID } ?? true
        switch self {
        case .all: return true
        case .mine: return isMine
        case .sharedWithMe: return !isMine
        }
    }
}

/// What the albums page keeps while the app runs, and forgets when it quits: which albums its segmented control shows,
/// the same in every tab and window that shows the page.
@MainActor @Observable final class AlbumsPageMemory {
    static let shared = AlbumsPageMemory()

    var ownership = AlbumsOwnership.all
}

/// How the albums page is cut into sections on iOS: Photos' own (the account's albums, then those shared with it), or
/// one of the Mac's and Immich's groupings.
enum AlbumsSectioning: String, CaseIterable, Identifiable {
    case ownership, year, owner, flat

    var id: Self { self }

    var title: String {
        switch self {
        case .ownership:
            tr("Mine and Shared with Me",
               comment: "A choice of the Albums page's Sections: the account's own albums, then those others share with it.")
        case .year: tr("Year",
                       comment: "A choice of the Albums page's Sections: a section for each year of the albums' photos.")
        case .owner: tr("Owner", comment: "A choice of the Albums page's Sections: a section for each album owner.")
        case .flat: tr("No Sections", comment: "A choice of the Albums page's Sections: every album in one list.")
        }
    }

    /// The Mac's grouping it stands for; nil for Photos' own.
    var groupBy: AlbumsGroupBy? {
        switch self {
        case .ownership: nil
        case .year: .year
        case .owner: .owner
        case .flat: AlbumsGroupBy.none
        }
    }
}

/// A section of the albums page.
private struct AlbumsSection: Identifiable {
    let id: String
    /// Nil for the one section of an ungrouped page, which has no title.
    let title: String?
    let albums: [Album]
}
