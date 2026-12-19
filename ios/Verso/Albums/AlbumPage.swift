// One album on iOS: its photos in the grid (AssetGridPage), edge to edge under the glass, its name the large title in
// the bar's row, and above the photos its header, drawn as the Mac's (mac/Verso/Verso/Views/Albums/AlbumDetailView.swift):
// how many and the days they span, the description, written in place by the owner, and a row of statuses and actions
// (HeaderStatus.swift): how far it reaches, which opens its sharing, with the owner and the people it is shared with
// as faces; its comments and likes where it has them; then Add Photos. The header leaves the name to the title, which
// stays in view as the photos scroll. The album's menu in the toolbar sorts it, newest or oldest first, for anyone
// (AlbumOrders: its owner's order on the server, anyone else's on this device), and the page opens at the first photo
// of its order; for its owner it renames it, chooses its cover, turns its comments and likes on or off, and deletes it;
// for the people it is shared with it leaves it.

import SwiftUI

struct AlbumPage: View {
    let session: LibrarySession
    let album: Album

    @Environment(\.dismiss) private var dismiss
    @State private var details: AlbumDetails?
    @State private var error: String?
    @State private var sharing = false
    @State private var adding = false
    @State private var choosingCover = false
    @State private var renaming = false
    @State private var newName = ""
    @State private var showingActivity = false
    /// The album's comments and likes, counted, where it has them.
    @State private var activity: AlbumActivityStatistics?
    @State private var deleting = false
    @State private var leaving = false
    /// Deleted or left: the page is on its way out.
    @State private var closed = false
    @AppStorage(AlbumOrders.storageKey) private var storedOrders = "{}"

    private var model: AssetGridModel { session.gridModel(for: .album(album.id)) }
    private var userID: String? { session.user?.id }
    private var isOwner: Bool { details?.isOwner(userID) == true }
    private var isMember: Bool { details?.albumUsers?.contains { $0.id == userID } == true }
    private var name: String { details?.albumName ?? album.albumName }

    var body: some View {
        Group {
            if closed {
                ContentUnavailableView(tr("Album Closed",
                                          comment: "Shown on an album's page for a moment after the album was deleted or left."),
                                       systemImage: "rectangle.stack")
            } else {
                AssetGridPage(session: session, source: .album(album.id), title: name, header: AnyView(header))
                    // A grid of its own for each order, which opens at its top: the first photo of the order.
                    .id(model.albumOrder)
                    // Photos dropped from another app on an iPad go into the library and the album, where the account
                    // may add to it.
                    .importDrops(queue: session.upload, albumID: album.id, refused: details?.canEdit(userID) != true)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { albumMenu }
        }
        .task(id: album.id) { await load() }
        // Photos added or taken out elsewhere (Add to Album, Remove from Album): the header's count and dates follow.
        .onChange(of: session.albumActions.revisions[album.id, default: 0]) {
            guard !closed else { return }
            Task { await load() }
        }
        .sheet(isPresented: $sharing, onDismiss: { Task { await load() } }) {
            AlbumSharingSheet(session: session, albumID: album.id)
        }
        .sheet(isPresented: $adding) {
            // The album's own photos are not listed in its details, so the picker dims none; adding one already there
            // is no failure.
            AlbumsPhotoPicker(session: session,
                              title: tr("Add to {album}", ["album": name],
                                        comment: "The title of the sheet that chooses photos to add to an album. {album} is the album's name, as Summer 2024."),
                              source: .library) { ids in
                try await session.client.changeAlbumAssets(album.id, ids: ids)
                await photosChanged()
            }
        }
        .sheet(isPresented: $choosingCover) {
            AlbumsPhotoPicker(session: session,
                              title: tr("Choose Cover",
                                        comment: "The title of the sheet, and the album menu's item, that chooses an album's cover photo."),
                              source: .album(album.id), choosesOne: true,
                              confirmTitle: tr("Choose",
                                               comment: "The confirming button of the sheet that chooses an album's cover photo.")) { ids in
                guard let cover = ids.first else { return }
                try await apply(AlbumUpdate(albumThumbnailAssetId: cover))
            }
        }
        .sheet(isPresented: $showingActivity, onDismiss: { Task { await loadActivity() } }) {
            if let details { AlbumActivitySheet(session: session, album: details) }
        }
        .alert(tr("Rename Album",
                  comment: "The title of the question that asks for an album's new name."), isPresented: $renaming) {
            TextField(tr("Title", comment: "A text field for a new album's name."), text: $newName)
            Button(tr("Cancel",
                      comment: "A button that closes a sheet, dialog or question without doing anything."), role: .cancel) {}
            Button(tr("Save", comment: "A button that keeps the changes made on the sheet or page it is on.")) {
                let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, trimmed != name else { return }
                Task { await perform { try await apply(AlbumUpdate(albumName: trimmed)) } }
            }
            .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .confirmationDialog(tr("Delete Album?",
                               comment: "The question asked before an album is deleted."), isPresented: $deleting, titleVisibility: .visible) {
            Button(tr("Delete Album",
                      comment: "A menu item, and the button that confirms it, that deletes an album for everyone; its photos stay in the library."), role: .destructive) {
                close(leaving: false)
            }
        } message: {
            Text(tr("The album will be deleted for everyone. Its photos and videos stay in the library.",
                    comment: "The message of the question asked before an album is deleted."))
        }
        .confirmationDialog(tr("Leave Album?",
                               comment: "The question asked before the account leaves an album another shares with it."), isPresented: $leaving, titleVisibility: .visible) {
            Button(tr("Leave Album",
                      comment: "A menu item, and the button that confirms it, that takes the account out of an album another shares with it."), role: .destructive) {
                close(leaving: true)
            }
        } message: {
            Text(tr("You will no longer see this album until its owner shares it with you again.",
                    comment: "The message of the question asked before the account leaves an album another shares with it."))
        }
        .alert(tr("Album Error",
                  comment: "The title of an alert that shows what went wrong making or changing an album."), isPresented: errorShown) {
            Button(tr("OK", comment: "A button that closes a message after it has been read.")) { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private var errorShown: Binding<Bool> {
        Binding(get: { error != nil }, set: { shown in if !shown { error = nil } })
    }

    // MARK: The header

    private var header: some View {
        AlbumPageHeader(session: session, album: album, details: details, activity: activity,
                        share: { sharing = true }, addPhotos: { adding = true }, showActivity: { showingActivity = true },
                        describe: describe)
    }

    /// Saves the description written in the header.
    private func describe(_ description: String) {
        Task { await perform { try await apply(AlbumUpdate(description: description)) } }
    }

    // MARK: The album's menu

    /// What matters less on the page, in a menu named by its icon (DESIGN.md, "The toolbar's places"); adding photos,
    /// sharing and the description are the header's.
    private var albumMenu: some View {
        Menu {
            Section {
                Picker(selection: orderBinding) {
                    Text(tr("Newest First", comment: "A choice in an album's Sort menu: its newest photos first."))
                        .tag(AlbumOrders.newestFirst)
                    Text(tr("Oldest First", comment: "A choice in an album's Sort menu: its oldest photos first."))
                        .tag(AlbumOrders.oldestFirst)
                } label: {
                    Label(tr("Sort",
                             comment: "The name of the menu in a page's bar that chooses the order of what the page shows; read by VoiceOver."), systemImage: "arrow.up.arrow.down")
                }
                .pickerStyle(.menu)
            }
            if isOwner {
                Section {
                    Button(tr("Rename",
                              comment: "A button or menu item that gives the item it is on a new name."), systemImage: "pencil") {
                        newName = name
                        renaming = true
                    }
                    Button(tr("Choose Cover",
                              comment: "The title of the sheet, and the album menu's item, that chooses an album's cover photo."),
                           systemImage: "photo") { choosingCover = true }
                        .disabled((details?.assetCount ?? album.assetCount) == 0)
                    if details?.isActivityEnabled != nil {
                        Toggle(tr("Comments and Likes",
                                  comment: "The title of the sheet with a shared album's comments and likes, and the switch that allows them."),
                               systemImage: "bubble.left.and.bubble.right", isOn: activityBinding)
                    }
                    if details?.canPin(session.user?.id) == true {
                        Toggle(tr("Pin Album", comment: "The menu item, for an album's owner, that pins the album: it comes first on the Albums page, for everyone it is shared with too."),
                               systemImage: "pin", isOn: pinBinding)
                    }
                }
                Section {
                    Button(tr("Delete Album",
                              comment: "A menu item, and the button that confirms it, that deletes an album for everyone; its photos stay in the library."), systemImage: "trash", role: .destructive) {
                        deleting = true
                    }
                }
            } else if isMember {
                Section {
                    Button(tr("Leave Album",
                              comment: "A menu item, and the button that confirms it, that takes the account out of an album another shares with it."), systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        leaving = true
                    }
                }
            }
        } label: {
            Label(tr("Album",
                     comment: "VoiceOver's name for the menu in an album's bar that sorts, renames, deletes or leaves it."),
                  systemImage: "rectangle.stack")
        }
        .disabled(details == nil || closed)
    }

    /// Pinned first on the Albums page, for everyone it is shared with (Immich v4).
    private var pinBinding: Binding<Bool> {
        Binding {
            details?.isPinned == true
        } set: { pinned in
            Task { await perform { try await apply(AlbumUpdate(isPinned: pinned)) } }
        }
    }

    /// Whether those it is shared with may comment and like, kept on the server.
    private var activityBinding: Binding<Bool> {
        Binding {
            details?.isActivityEnabled == true
        } set: { enabled in
            Task {
                await perform { try await apply(AlbumUpdate(isActivityEnabled: enabled)) }
                await loadActivity()
            }
        }
    }

    /// The album's order: its owner's, kept on the server for everyone who sees it, or anyone else's, on this device
    /// for this album alone (AlbumOrders).
    private var orderBinding: Binding<String> {
        Binding {
            details.map { AlbumOrders.order(of: $0, stored: storedOrders) } ?? AlbumOrders.newestFirst
        } set: { order in
            guard let details, order != AlbumOrders.order(of: details, stored: storedOrders) else { return }
            if isOwner {
                storedOrders = AlbumOrders.choosing(nil, for: details, in: storedOrders)
                Task { await perform { try await apply(AlbumUpdate(order: order)) } }
            } else {
                storedOrders = AlbumOrders.choosing(order, for: details, in: storedOrders)
                Task { await read(in: order) }
            }
        }
    }

    /// The grid in the album's order, read again where it changed.
    private func read(in order: String) async {
        guard model.albumOrder != order else { return }
        model.albumOrder = order
        await model.reload()
    }

    // MARK: Loading and changing

    private func load() async {
        do {
            let loaded = try await session.client.albumDetails(album.id)
            session.albumActions.details[album.id] = loaded
            details = loaded
            // The grid reads the album in this device's order for it, else its owner's.
            await read(in: AlbumOrders.order(of: loaded, stored: storedOrders))
            await loadActivity()
        } catch {
            guard !error.isCancellation else { return }
            session.handle(error)
            if details == nil { self.error = error.localizedDescription }
        }
    }

    /// How many comments and likes the album has, where it is shared and they are on; nothing where the server
    /// cannot say.
    private func loadActivity() async {
        guard let details, details.shared, details.isActivityEnabled == true else {
            activity = nil
            return
        }
        activity = try? await session.client.albumActivityStatistics(album.id, assetID: nil)
    }

    /// A change to the album itself (its name, description, cover or order), then the page and the albums' list.
    private func apply(_ update: AlbumUpdate) async throws {
        let updated = try await session.client.updateAlbum(album.id, update)
        session.albumActions.details[album.id] = updated
        details = updated
        await read(in: AlbumOrders.order(of: updated, stored: storedOrders))
        await session.reloadAlbums()
    }

    /// Photos joined the album: its grid and its header read again, and every page showing it follows.
    private func photosChanged() async {
        session.invalidateAlbumGrid(album.id)
        await model.reload()
        await load()
        await session.reloadAlbums()
    }

    private func perform(_ action: () async throws -> Void) async {
        do {
            try await action()
        } catch {
            session.handle(error)
            self.error = error.localizedDescription
        }
    }

    private func close(leaving: Bool) {
        Task {
            do {
                if leaving {
                    // Immich takes the account's own id; v4 refuses the shortcut `me`. Leaving is offered to a signed-in member.
                    guard let me = userID else { return }
                    try await session.client.removeAlbumUser(album.id, userID: me)
                } else {
                    try await session.client.deleteAlbum(album.id)
                }
                closed = true
                session.discardAlbumGrid(album.id)
                await session.reloadAlbums()
                dismiss()
            } catch {
                session.handle(error)
                self.error = error.localizedDescription
            }
        }
    }
}

/// The album's header above its photos, as the Mac's: how many and the days they span, the description, and a row of
/// statuses and actions (DESIGN.md, "A page header's controls are statuses"). The name is the bar's large title.
private struct AlbumPageHeader: View {
    let session: LibrarySession
    let album: Album
    let details: AlbumDetails?
    let activity: AlbumActivityStatistics?
    let share: () -> Void
    let addPhotos: () -> Void
    let showActivity: () -> Void
    let describe: (String) -> Void

    private var userID: String? { session.user?.id }
    private var isOwner: Bool { details?.isOwner(userID) == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            facts
            AlbumDescriptionField(text: details?.description ?? album.description ?? "", editable: isOwner,
                                  commit: describe)
            statuses
                .padding(.leading, -8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 14)
    }

    /// How many, and the days they span.
    private var facts: some View {
        let count = details?.assetCount ?? album.assetCount
        let counted = tr(one: "{count} item", other: "{count} items", count: count,
                         comment: "How many photos and videos a page or album holds, under its title or on its card. {count} is the number, as 12,345.")
        let days = AlbumsDateRange.text(start: details?.startDate ?? album.startDate, end: details?.endDate ?? album.endDate)
        return Text(days.map { "\(counted) · \($0)" } ?? counted)
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    /// How far it reaches with whom it is shared beside it, its comments and likes, and then Add Photos.
    private var statuses: some View {
        HeaderStatusRow {
            Button(action: share) {
                Label {
                    Text(reach.title)
                } icon: {
                    AlbumsShareReachIcon(reach: reach)
                }
            }
            .accessibilityHint(tr("Shows whom the album is shared with, and its links",
                                  comment: "VoiceOver's hint for the status in an album's header that says how far it is shared."))
            members
            if let activity, details?.shared == true, details?.isActivityEnabled == true {
                Button(action: showActivity) {
                    Label(activityTitle(activity), systemImage: "bubble.left.and.bubble.right")
                }
                .accessibilityHint(tr("Shows the album's comments and likes",
                                      comment: "VoiceOver's hint for the status in a shared album's header that counts its comments and likes."))
            }
            if details?.canEdit(userID) == true {
                HeaderStatusRule()
                Button(tr("Add Photos",
                          comment: "A button that opens the sheet choosing photos from the library to add to the album or link."), systemImage: "photo.badge.plus", action: addPhotos)
            }
        }
        .buttonStyle(.headerStatus)
    }

    private func activityTitle(_ activity: AlbumActivityStatistics) -> String {
        var parts: [String] = []
        if activity.comments > 0 {
            parts.append(tr(one: "{count} comment", other: "{count} comments", count: activity.comments,
                            comment: "In a shared album's header: how many comments it has, as 3 comments."))
        }
        if activity.likes > 0 {
            parts.append(tr(one: "{count} like", other: "{count} likes", count: activity.likes,
                            comment: "In a shared album's header: how many likes it has, as 5 likes."))
        }
        return parts.isEmpty
            ? tr("No Comments",
                 comment: "In a shared album's header, where its comments and likes are counted, when it has none.")
            : parts.joined(separator: ", ")
    }

    private var links: [SharedLink] { session.sharing.links.filter { $0.album?.id == album.id } }

    private var reach: SharingReach {
        if let details {
            return .album(people: (details.albumUsers ?? []).filter { $0.role != "owner" }.count, links: links)
        }
        return album.reach(links: links)
    }

    /// The owner and the people it is shared with, as circles, four and then how many more; for the owner, a plus that
    /// shares it with more. Nothing where the album is the owner's alone and another's to share.
    @ViewBuilder private var members: some View {
        let members = details?.albumUsers ?? album.albumUsers ?? []
        let owner = members.first { $0.role == "owner" }?.user
        let others = members.filter { $0.role != "owner" }.map(\.user)
        let everyone: [User] = [owner].compactMap { $0 } + others
        if !others.isEmpty || isOwner {
            Button(action: share) {
                HStack(spacing: -6) {
                    ForEach(everyone.prefix(4)) { user in
                        AlbumsMemberAvatar(user: user, client: session.client, size: 26)
                            .overlay { Circle().stroke(Color(uiColor: .systemBackground), lineWidth: 1.5) }
                    }
                    if everyone.count > 4 {
                        Text(verbatim: "+\(everyone.count - 4)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 26, height: 26)
                            .background(Color(uiColor: .tertiarySystemFill), in: .circle)
                            .overlay { Circle().stroke(Color(uiColor: .systemBackground), lineWidth: 1.5) }
                    }
                    if isOwner {
                        Image(systemName: "plus")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tint)
                            .frame(width: 26, height: 26)
                            .background(Color(uiColor: .tertiarySystemFill), in: .circle)
                            .overlay { Circle().stroke(Color(uiColor: .systemBackground), lineWidth: 1.5) }
                            .padding(.leading, 10)
                    }
                }
                .padding(.vertical, 2)
                .padding(.horizontal, 4)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(everyone.map(\.name).formatted(.list(type: .and))))
            .accessibilityHint(isOwner
                               ? tr("Shares the album with more people",
                                    comment: "VoiceOver's hint for the faces in an album's header, for its owner: they open its sharing.")
                               : tr("Shows whom the album is shared with",
                                    comment: "VoiceOver's hint for the faces in an album's header: they show whom it is shared with."))
            .accessibilityAddTraits(.isButton)
        }
    }
}

/// An album's description, written where it shows, as Immich's web app and the Mac have it: for the owner a field that
/// is the text itself, "Add a Description" where there is none, saved when the keyboard's Done or a tap elsewhere ends
/// it; for anyone else the text, or nothing.
private struct AlbumDescriptionField: View {
    let text: String
    let editable: Bool
    let commit: (String) -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        if editable {
            TextField(tr("Add a Description",
                         comment: "The placeholder of the field in an album's header where its owner writes its description."),
                      text: $draft, axis: .vertical)
                .font(.body)
                .focused($focused)
                .onAppear { draft = text }
                .onChange(of: text) { _, now in if !focused { draft = now } }
                .onChange(of: focused) { _, now in if !now { finish() } }
                .toolbar {
                    if focused {
                        ToolbarItemGroup(placement: .keyboard) {
                            Spacer()
                            Button(tr("Done",
                                      comment: "A button that closes a sheet or ends editing, keeping what was done.")) { focused = false }
                        }
                    }
                }
        } else if !text.isEmpty {
            Text(verbatim: text)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Saves the description once it changed; an emptied one clears it.
    private func finish() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        draft = trimmed
        guard trimmed != text else { return }
        commit(trimmed)
    }
}
