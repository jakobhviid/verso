import SwiftUI

struct AlbumDetailView: View {
    @Environment(LibrarySession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let id: String
    var onClose: (() -> Void)?
    @State private var album: AlbumDetails?
    @State private var error: String?
    @State private var editing = false
    /// The Share sheet, on its own page, or on the one about the album's reach when nil.
    @State private var sharing: SharingRequest?
    @State private var deleting = false
    @State private var leaving = false
    @State private var showActivity = false
    @State private var removed = false
    @State private var adding = false
    @AppStorage(AlbumOrders.storageKey) private var storedOrders = "{}"

    private var model: AssetGridModel { session.gridModel(for: .album(id)) }

    var body: some View {
        Group {
            if removed {
                ContentUnavailableView(tr("Album Closed", comment: "Shown on an album's page for a moment after the album was deleted or left, before the page goes."),
                                       systemImage: "rectangle.stack")
            } else if let album {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        // As in Immich, the album's header is where it is named, described and shared; it scrolls away
                        // with the photos, and the toolbar shows the name once it has.
                        AssetGridContainer(source: .album(id), title: Text(verbatim: album.albumName), headerScrolls: true) {
                            header(album)
                        }
                        // A grid of its own for each order, which opens at its top: the first photo of the order.
                        .id(model.albumOrder)
                        .environment(\.gridEmptyAddPhotos, album.canEdit(session.user?.id) ? GridAddPhotos(id: id) { adding = true } : nil)
                .environment(\.gridPageControls, pageControls(album))
                        if showActivity && album.shared && album.isActivityEnabled == true {
                            Divider()
                            AlbumActivityPanel(album: album, assetID: model.viewerID)
                                .id(model.viewerID ?? "album")
                                .frame(width: 280)
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                    }
                }

            } else if let error {
                ContentUnavailableView {
                    Label(tr("Couldn't Load Album", comment: "The title shown on an album's page when the album could not be loaded from the server; the reason is shown under it."),
                          systemImage: "rectangle.stack.badge.minus")
                }
                description: { Text(error) } actions: { Button(tr("Try Again", comment: "A button that tries a failed action again.")) { Task { await load() } } }
                .pageToolbar("albumError")
            } else { ProgressView().pageToolbar("albumLoading") }
        }
        // Files dropped on the page join the album, and File > Import… adds to it, for those who may add; on an album
        // they may only view, a drop is refused rather than falling to the library, and Import… imports to the library.
        .modifier(UploadDropModifier(queue: session.upload, albumID: id,
                                     viewOnly: album.flatMap { $0.canEdit(session.user?.id) ? nil : $0.albumName })) // Upload
        .focusedSceneValue(\.importAlbum, album.flatMap { $0.canEdit(session.user?.id) ? ImportAlbum(id: id, name: $0.albumName) : nil })
        .task(id: id) { await load() }
        .onChange(of: session.albumActions.revisions[id, default: 0]) {
            guard !removed else { return }
            Task { await load(); await model.reload() }
        }
        .sheet(isPresented: $editing) {
            if let album {
                AlbumNameSheet(title: tr("Edit Album", comment: "The title of the sheet that changes an album's name and description."), name: album.albumName, description: album.description ?? "") { name, description in
                    self.album = try await session.client.updateAlbum(id, AlbumUpdate(albumName: name, description: description))
                    session.albumActions.details[id] = self.album
                    await session.reloadAlbums()
                }
            }
        }
        .sheet(isPresented: $adding) {
            // The album's own photos are not listed in its details, so the picker dims none; adding one already
            // there is no failure.
            PhotoPicker(title: tr("Add Photos to “{name}”", ["name": album?.albumName ?? ""],
                                  comment: "The title of the sheet that picks photos from the library to add to an album; {name} is the album's name.")) { ids in
                try await session.client.changeAlbumAssets(id, ids: ids)
                session.invalidateAlbumGrid(id)
                session.albumActions.revisions[id, default: 0] += 1
                await session.reloadAlbums()
            }
        }
        .sheet(item: $sharing, onDismiss: { Task { await load() } }) { request in
            if let album { AlbumSharingSheet(album: album, page: request.page) }
        }
        .confirmationDialog(tr("Delete Album?", comment: "The title of the confirmation that asks before deleting the album whose page is shown."),
                            isPresented: $deleting, titleVisibility: .visible) {
            Button(tr("Delete Album", comment: "The button in the confirmation that deletes the album for everyone."), role: .destructive) { closeAlbum(leaving: false) }
        } message: { Text(tr("The album will be deleted for everyone. Its photos and videos stay in the library.", comment: "The message of the confirmation that asks before deleting an album.")) }
        .confirmationDialog(tr("Leave Album?", comment: "The title of the confirmation that asks before leaving an album another person shared with you."),
                            isPresented: $leaving, titleVisibility: .visible) {
            Button(tr("Leave Album", comment: "The button in the confirmation that leaves an album another person shared with you."), role: .destructive) { closeAlbum(leaving: true) }
        } message: { Text(tr("You will lose access to this album until the owner invites you again.", comment: "The message of the confirmation that asks before leaving a shared album.")) }
        .alert(tr("Album Error", comment: "The title of the message shown when a change to an album failed on the server; the message under it says why."),
               isPresented: Binding(get: { album != nil && error != nil }, set: { if !$0 { error = nil } })) {
            Button(tr("OK", comment: "A button that closes a message once it is read.")) { error = nil }
        } message: { Text(error ?? "") }
    }

    /// The album's actions, in a toolbar menu of their own beside the photos' controls: what Immich puts in its
    /// album page's menu.
    /// What matters less on this page, in the top bar's Album menu (DESIGN.md, "The toolbar's places").
    private func albumMenu(_ album: AlbumDetails) -> some View {
        let isOwner = album.isOwner(session.user?.id)
        let isMember = album.albumUsers?.contains(where: { $0.id == session.user?.id }) == true
        return Menu {
            Button(tr("Download Album as ZIP…", comment: "The menu item that downloads every photo and video of the album to this Mac as one ZIP file.")) {
                AssetsDownloader.start(album: album.id, session: session)
            }
            if isOwner, album.isActivityEnabled != nil {
                Toggle(tr("Comments and Likes", comment: "The menu item, with a check mark, that lets the people an album is shared with comment on it and like it (Immich's activity)."), isOn: Binding(get: { album.isActivityEnabled == true },
                                                           set: { update(AlbumUpdate(isActivityEnabled: $0)) }))
            }
            if album.canPin(session.user?.id) {
                Toggle(tr("Pin Album", comment: "The menu item, for an album's owner, that pins the album: it comes first on the Albums page, for everyone it is shared with too."),
                       isOn: Binding(get: { album.isPinned == true }, set: { pin($0) }))
            }
            if isOwner || isMember {
                Divider()
                if isOwner {
                    Button(tr("Delete Album…", comment: "The menu item that asks, then deletes the album for everyone; its photos stay in the library."), role: .destructive) { deleting = true }
                } else {
                    Button(tr("Leave Album…", comment: "The menu item that asks, then leaves an album another person shared with you."), role: .destructive) { leaving = true }
                }
            }
        } label: { Label(tr("Album", comment: "The name and tooltip of the toolbar menu with an album's actions (download, comments, delete), on the album's page."), systemImage: "rectangle.stack") }
        .menuIndicator(.hidden)
        .help(tr("Album", comment: "The name and tooltip of the toolbar menu with an album's actions (download, comments, delete), on the album's page."))
    }

    /// The album's own top bar items, after the zoom in a box of their own: its order, its comments shown or not, and
    /// its menu.
    private func pageControls(_ album: AlbumDetails) -> GridPageControls {
        let isOwner = album.isOwner(session.user?.id)
        let comments = album.shared && album.isActivityEnabled == true
        let key = [album.id, AlbumOrders.order(of: album, stored: storedOrders), String(isOwner), String(comments),
                   String(showActivity), String(album.isActivityEnabled == true)].joined(separator: "|")
        return GridPageControls(key: key, view: AnyView(HStack(spacing: 0) {
            sortMenu(album, isOwner: isOwner)
            if comments {
                Toggle(isOn: $showActivity.animation(.smooth(duration: 0.3))) {
                    Label(tr("Comments", comment: "The name of the toolbar button that shows or hides the panel of a shared album's comments and likes."),
                          systemImage: "bubble.left.and.bubble.right")
                }
                .help(showActivity
                      ? tr("Hide Comments", comment: "The tooltip of the toolbar button that hides the panel of a shared album's comments and likes.")
                      : tr("Show Comments", comment: "The tooltip of the toolbar button that shows the panel of a shared album's comments and likes."))
            }
            albumMenu(album)
        }))
    }

    /// The album's order, in the top bar as sorting always is: its owner's, kept on the server for everyone who sees
    /// it, or anyone else's, on this Mac for this album alone (AlbumOrders).
    private func sortMenu(_ album: AlbumDetails, isOwner: Bool) -> some View {
        let order = Binding {
            AlbumOrders.order(of: album, stored: storedOrders)
        } set: { order in
            guard order != AlbumOrders.order(of: album, stored: storedOrders) else { return }
            if isOwner {
                storedOrders = AlbumOrders.choosing(nil, for: album, in: storedOrders)
                update(AlbumUpdate(order: order))
            } else {
                storedOrders = AlbumOrders.choosing(order, for: album, in: storedOrders)
                model.albumOrder = order
                Task { await model.reload() }
            }
        }
        return Menu {
            Picker(tr("Sort", comment: "The name of the toolbar menu that chooses the order of the photos on a page."), selection: order) {
                Text(tr("Newest First", comment: "A choice in the Sort menu: the newest photos first.")).tag(AlbumOrders.newestFirst)
                Text(tr("Oldest First", comment: "A choice in the Sort menu: the oldest photos first.")).tag(AlbumOrders.oldestFirst)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: { Label(tr("Sort", comment: "The name of the toolbar menu that chooses the order of the photos on a page."), systemImage: "arrow.up.arrow.down") }
        .menuIndicator(.hidden)
        .help(tr("Sort Photos", comment: "The tooltip of the toolbar menu that chooses the order of the photos on a page."))
    }

    /// What the album is, and under it a row of its statuses and actions (DESIGN.md, "The apps' interfaces"): how far it
    /// reaches, its state named, which opens the Share sheet, with whom it is shared just beside it; then changing it
    /// (Add Photos, Edit).
    private func header(_ album: AlbumDetails) -> some View {
        let isOwner = album.isOwner(session.user?.id)
        return VStack(alignment: .leading, spacing: 10) {
            headerText(album)
            HStack(spacing: 4) {
                Button { sharing = SharingRequest(page: nil) } label: { SharingReachLabel(reach: reach(album)) }
                    .help(tr("Share…", comment: "A menu item or button that opens the system's sharing menu for what is chosen."))
                members(album, isOwner: isOwner)
                Divider().frame(height: 18).padding(.horizontal, 8)
                if album.canEdit(session.user?.id) {
                    Button { adding = true } label: {
                        Label(tr("Add Photos", comment: "The button in an album's header that opens a sheet to pick photos from the library to add to the album."), systemImage: "photo.badge.plus")
                    }
                    .help(tr("Add Photos…", comment: "The tooltip of the button in an album's header that opens a sheet to pick photos from the library to add to the album."))
                }
                if isOwner {
                    Button { editing = true } label: { Label(tr("Edit", comment: "A button or menu item that starts editing the item it belongs to."), systemImage: "pencil") }
                        .help(tr("Edit the album's name and description", comment: "The tooltip of the Edit button in an album's header."))
                }
            }
            .buttonStyle(.headerStatus)
            .padding(.leading, -8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 12)
    }

    /// Immich's album header: the name and description, the dates and count, and who the album is shared with. The
    /// name and description are text, changed with Edit (AlbumActionsView), not in place: a field there took the keys
    /// the grid answers (Space, the arrows) while one typed, and the page has the Edit button for them.
    private func headerText(_ album: AlbumDetails) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: album.albumName)
                .font(.largeTitle.bold())
            HStack(spacing: 6) {
                Text(tr(one: "{count} item", other: "{count} items", count: album.assetCount,
                        comment: "How many photos and videos an album holds, on its card or in a list of albums."))
                if let start = album.startDate.flatMap(ImmichDate.parse) {
                    Text(verbatim: "·")
                    Text(start, style: .date)
                    if let end = album.endDate.flatMap(ImmichDate.parse), end != start { Text(verbatim: "–"); Text(end, style: .date) }
                }
            }
            .font(.callout).foregroundStyle(.secondary)
            if let description = album.description, !description.isEmpty {
                Text(verbatim: description)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: 640, alignment: .leading)
            }
        }
    }

    /// The owner and the people the album is shared with, and, for the owner, a button to share it with more.
    private func members(_ album: AlbumDetails, isOwner: Bool) -> some View {
        let owner = album.albumOwner
        let others = (album.albumUsers ?? []).filter { $0.user.id != owner?.id }.map(\.user)
        return HStack(spacing: 6) {
            ForEach([owner].compactMap { $0 } + others) { user in
                UserAvatar(user: user, size: 26)
                    .help(user.id == owner?.id
                          ? Text(tr("{name} (owner)", ["name": user.name], comment: "The tooltip of the album owner's picture in an album's header; {name} is the owner's name."))
                          : Text(verbatim: user.name))
                    .accessibilityLabel(Text(verbatim: user.name))
            }
            if isOwner {
                Button { sharing = SharingRequest(page: .people) } label: {
                    Image(systemName: "plus").font(.callout.weight(.semibold))
                        .frame(width: 26, height: 26)
                        .background(.quaternary, in: Circle())
                }
                .buttonStyle(.plain)
                .help(tr("Share with People…", comment: "The tooltip and spoken name of the plus button beside an album's members, which opens the sheet to share the album with other people on the server."))
                .accessibilityLabel(tr("Share with People…", comment: "The tooltip and spoken name of the plus button beside an album's members, which opens the sheet to share the album with other people on the server."))
            }
        }
        .padding(.top, 2)
    }

    private func reach(_ album: AlbumDetails) -> SharingReach {
        SharingReach.album(people: (album.albumUsers ?? []).filter { $0.role != "owner" }.count,
                           links: session.sharing.links.filter { $0.album?.id == album.id })
    }

    private func load() async {
        do {
            let detail = try await session.client.albumDetails(id)
            // This Mac's order for the album, else its owner's.
            let order = AlbumOrders.order(of: detail, stored: storedOrders)
            if model.albumOrder != order { model.markStale() }
            model.albumOrder = order
            session.albumActions.details[id] = detail
            album = detail
            error = nil
        } catch { session.handle(error); self.error = error.localizedDescription }
    }

    private func update(_ update: AlbumUpdate) {
        Task {
            do {
                album = try await session.client.updateAlbum(id, update)
                session.albumActions.details[id] = album
                model.albumOrder = album.map { AlbumOrders.order(of: $0, stored: storedOrders) } ?? AlbumOrders.newestFirst
                await model.reload()
                await session.reloadAlbums()
            } catch { session.handle(error); self.error = error.localizedDescription }
        }
    }

    /// Pinned or not: only the albums' order changes, not the photos shown.
    private func pin(_ pinned: Bool) {
        Task {
            do {
                album = try await session.client.updateAlbum(id, AlbumUpdate(isPinned: pinned))
                session.albumActions.details[id] = album
                await session.reloadAlbums()
            } catch { session.handle(error); self.error = error.localizedDescription }
        }
    }

    private func closeAlbum(leaving: Bool) {
        Task {
            do {
                if leaving {
                    // Immich takes the account's own id; v4 refuses the shortcut `me`. Leaving is offered to a signed-in member.
                    guard let me = session.user?.id else { return }
                    try await session.client.removeAlbumUser(id, userID: me)
                }
                else { try await session.client.deleteAlbum(id) }
                removed = true
                session.discardAlbumGrid(id)
                await session.reloadAlbums()
                if let onClose { onClose() } else { dismiss() }
            } catch { session.handle(error); self.error = error.localizedDescription }
        }
    }
}

/// The Share sheet asked for, on a page of its own or on the one about the album's reach.
struct SharingRequest: Identifiable {
    let id = UUID()
    let page: AlbumSharingSheet.Page?
}
