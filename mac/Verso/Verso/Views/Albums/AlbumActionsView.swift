import SwiftUI

struct AlbumSelectionMenu: View {
    let session: LibrarySession
    let model: AssetGridModel?
    let ids: [String]
    /// The menu bar's Image menu shows the keys, which a context menu leaves out.
    var menuBarShortcuts = false
    /// New Album with Selection…, which the photo menu leaves to the menu bar and the album chooser.
    var offersNewAlbum = true
    /// A right-click menu leaves out what does not apply to the photos chosen, as Apple's guidelines keep a context menu;
    /// the menu bar's dims it.
    var hidesUnavailable = false

    /// Add to Album: the account's own photos and its partners' (`AssetGridModel.canAddToAlbum`).
    private var addsToAlbum: Bool { model?.canAddToAlbum(ids) ?? !ids.isEmpty }

    /// Photos come out of an album its owner or an editor may change, as in Immich; the album's details where read,
    /// else the albums listed.
    private func canRemove(from albumID: String) -> Bool {
        let userID = session.user?.id
        if let details = session.albumActions.details[albumID] { return details.canEdit(userID) }
        return session.albums.first { $0.id == albumID }?.canEdit(userID) == true
    }

    /// The album's owner alone may change its cover, as in Immich.
    private func canChangeCover(of albumID: String) -> Bool {
        let userID = session.user?.id
        if let details = session.albumActions.details[albumID] { return details.isOwner(userID) }
        return userID != nil && session.albums.first { $0.id == albumID }?.albumOwner?.id == userID
    }

    var body: some View {
        // A chooser with a search field rather than a submenu of every album, which grows too long to use.
        if !hidesUnavailable || addsToAlbum {
            Button(tr("Add to Album…", comment: "The menu item that opens a chooser with a search field to add the selected photos to one of the albums on the server.")) { session.albumActions.chooseAlbum(ids: ids, model: model) }
                .disabled(!addsToAlbum)
        }
        if offersNewAlbum, !hidesUnavailable || addsToAlbum {
            Button(tr("New Album with Selection…", comment: "A menu item or button that opens a sheet to name a new album that will hold the selected photos.")) { session.albumActions.newAlbum(ids: ids, model: model) }
                .disabled(!addsToAlbum)
        }
        if model?.source.linkID != nil, !ids.isEmpty || !hidesUnavailable {
            Button(tr("Remove from Link", comment: "The menu item that takes the selected photos out of the shared link whose page is shown (Immich's Shared Links), without deleting them.")) { Task { await model?.removeFromLink(ids) } }
                .disabled(ids.isEmpty)
        }
        if model?.source.memoryID != nil, !ids.isEmpty || !hidesUnavailable {
            Button(tr("Remove from Memory", comment: "The menu item that takes the selected photos out of the memory whose page is shown (Immich's Memories), without deleting them.")) { Task { await model?.removeFromMemory(ids) } }
                .disabled(ids.isEmpty)
        }
        if let id = model?.source.albumID {
            let removes = !ids.isEmpty && canRemove(from: id)
            if !hidesUnavailable || removes {
                Button(tr("Remove from Album", comment: "The menu item that takes the selected photos out of the album whose page is shown, without deleting them.")) {
                    session.albumActions.perform(session: session, albumID: id) { try await model?.removeFromAlbum(ids) }
                }
                .disabled(!removes)
            }
            let covers = ids.count == 1 && canChangeCover(of: id)
            if !hidesUnavailable || covers {
                let cover = Button(tr("Use as Album Cover", comment: "The menu item that makes the one selected photo the album's cover, the picture its card shows.")) {
                    guard let assetID = ids.first else { return }
                    session.albumActions.perform(session: session, albumID: id, reloadTimeline: false) {
                        _ = try await session.client.updateAlbum(id, AlbumUpdate(albumThumbnailAssetId: assetID))
                    }
                }
                .disabled(!covers)
                if menuBarShortcuts { cover.keyboardShortcut("k", modifiers: [.command, .shift]) } else { cover } // Photos' Make Key Photo
            }
        }
        if let path = model?.source.folderPath, ids.count == 1 || !hidesUnavailable {
            // A folder's page holds the photos directly in it: one of them becomes its cards' first photo, kept on the
            // person's devices (FolderCovers).
            Button(tr("Use as Folder Cover", comment: "The menu item that makes the one selected photo the cover of the folder whose page is shown, the picture its card shows.")) {
                guard let assetID = ids.first else { return }
                session.services.folderCovers.choose(assetID, for: path)
            }
            .disabled(ids.count != 1)
        }
    }
}

struct AlbumPresentation: ViewModifier {
    @Environment(LibrarySession.self) private var session

    func body(content: Content) -> some View {
        @Bindable var actions = session.albumActions
        content
            .sheet(item: $actions.choosing) { choice in AlbumChooser(choice: choice) }
            .sheet(isPresented: $actions.creating) {
                AlbumNameSheet(title: tr("New Album", comment: "The title of the sheet that names a new album, and the name of the toolbar button that opens it."), name: "", description: "") { name, description in
                    let album = try await session.client.createAlbum(name: name, description: description, assetIDs: actions.initialAssetIDs)
                    await session.reloadAlbums()
                    actions.didCreate(album.id)
                }
            }
            .alert(tr("Album Error", comment: "The title of the message shown when a change to an album failed on the server; the message under it says why."), isPresented: Binding(get: { actions.error != nil }, set: { if !$0 { actions.error = nil } })) {
                Button(tr("OK", comment: "A button that closes a message once it is read.")) { actions.error = nil }
            } message: { Text(actions.error ?? "") }
    }
}

struct AlbumNameSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    @State var name: String
    @State var description: String?
    let save: (String, String?) async throws -> Void
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.title2.bold())
            TextField(tr("Album Name", comment: "The placeholder of the field in which an album's name is typed, in the sheet that creates or edits an album."), text: $name)
            if description != nil {
                TextField(tr("Description", comment: "The placeholder of the field in which an album's description is typed, in the sheet that edits an album."), text: Binding(get: { description ?? "" }, set: { description = $0 }), axis: .vertical)
                    .lineLimit(3...6)
            }
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                Spacer()
                Button(tr("Cancel", comment: "A button that closes a dialog or sheet without doing anything.")) { dismiss() }.keyboardShortcut(.cancelAction).disabled(busy)
                Button(tr("Save", comment: "A button that saves the changes made in a sheet or form.")) {
                    busy = true
                    Task {
                        do { try await save(name.trimmingCharacters(in: .whitespacesAndNewlines), description); dismiss() }
                        catch { self.error = error.localizedDescription; busy = false }
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(busy || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(24).frame(width: 420)
        .interactiveDismissDisabled(busy)
    }
}

struct AlbumSidebarRows: View {
    @Environment(LibrarySession.self) private var session
    @Environment(\.sidebarRowSize) private var rowSize

    let shared: Bool
    @Binding var storedLayout: String

    var body: some View {
        let layout = SidebarLayout(stored: storedLayout)
        ForEach(session.sidebarAlbums(in: (shared ? SidebarGroup.sharedAlbums : .myAlbums).rawValue, layout: layout)) { album in
            Label {
                Text(album.albumName)
            } icon: {
                if let assetID = album.albumThumbnailAssetId {
                    RemoteThumbnail(pipeline: session.pipeline, assetID: assetID,
                                    placeholderSystemImage: shared ? "person.2.crop.square.stack" : "rectangle.stack")
                        .frame(width: thumbnailSize, height: thumbnailSize)
                        .clipShape(.rect(cornerRadius: 4))
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: shared ? "person.2.crop.square.stack" : "rectangle.stack")
                }
            }
                .tag(SidebarItem.album(album.id))
                .modifier(AlbumRowUploadDrop(queue: session.upload, albumID: album.id, viewOnly: album.canEdit(session.user?.id) ? nil : album.albumName,
                                              addAssets: { add($0, to: album) })) // Upload
                .contextMenu {
                    MacAlbumWindowMenu(albumID: album.id)
                    CrosslinkMenuItems(item: .album(album.id)) // Crosslink
                }
                .modifier(AlbumRowAssetDrop { add($0, to: album) })
        }
    }

    /// The cover fills the space of a sidebar icon at the system's sidebar icon size.
    private var thumbnailSize: CGFloat {
        switch rowSize {
        case .small: 16
        case .large: 24
        default: 20
        }
    }

    private func add(_ ids: [String], to album: Album) -> Bool {
        guard album.canEdit(session.user?.id),
              !ids.isEmpty, ids.allSatisfy({ UUID(uuidString: $0) != nil }) else { return false }
        session.albumActions.perform(session: session, albumID: album.id) {
            try await session.client.changeAlbumAssets(album.id, ids: ids)
        }
        return true
    }
}
