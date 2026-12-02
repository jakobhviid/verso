// Add to Album on iOS: a sheet of the albums one may add to, most recently changed first, each with its cover, a search
// field that narrows them by name, and New Album at the top, as Photos' own sheet has it. The photo menu's Add To opens
// it for the account's own albums that are not shared (Album…) or for the albums shared with people that it may add to
// (Shared Album…: its own, and others' where it is an editor, as Immich's viewers cannot add). A tap adds the photos and
// closes the sheet; the album's grid and the albums read again (AlbumsActions), as on the Mac.

import SwiftUI

struct AddToAlbumSheet: View {
    /// Which albums it lists.
    enum Albums {
        /// Every album the account may add to.
        case all
        /// The account's own albums that are not shared.
        case own
        /// Albums shared with people that the account may add to.
        case shared
    }

    let session: LibrarySession
    let ids: [String]
    var albums: Albums = .all
    /// Called with the album's name once the photos are on their way into it, new or not.
    let onAdded: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var naming = false
    @State private var newName = ""
    @State private var creating = false
    @State private var errorMessage: String?

    private var listed: [Album] {
        let userID = session.user?.id
        let editable = session.albums.filter { album in
            switch albums {
            case .all: album.canEdit(userID)
            case .own: !album.shared && (album.albumOwner.map { $0.id == userID } ?? true)
            case .shared: album.shared && album.canEdit(userID)
            }
        }
        let words = query.trimmingCharacters(in: .whitespaces)
        return words.isEmpty ? editable : editable.filter { $0.albumName.localizedStandardContains(words) }
    }

    private var title: String {
        if albums == .shared {
            return tr(one: "Add {count} Item to a Shared Album", other: "Add {count} Items to a Shared Album", count: ids.count,
                      comment: "The title of the sheet that adds the chosen photos and videos to one of the albums shared with other people.")
        }
        return tr(one: "Add {count} Item to an Album", other: "Add {count} Items to an Album", count: ids.count,
                  comment: "The title of the sheet that adds the chosen photos and videos to one of the account's albums.")
    }

    var body: some View {
        let albums = listed
        NavigationStack {
            List {
                // A new shared album is Add To's New Shared Album, which goes on to its sharing.
                if query.isEmpty, self.albums != .shared {
                    Section {
                        Button {
                            newName = ""
                            naming = true
                        } label: {
                            Label(tr("New Album",
                                     comment: "The title of the sheet or question that makes a new album, and the button that opens it."), systemImage: "plus.rectangle.on.rectangle")
                        }
                        .disabled(creating)
                    }
                }
                Section {
                    ForEach(albums) { album in
                        Button { add(to: album) } label: { row(album) }
                            .buttonStyle(.plain)
                    }
                } footer: {
                    if albums.isEmpty {
                        Text(query.isEmpty
                             ? tr("No albums to add to.",
                                  comment: "Shown on the Add to Album sheet when the account has no album it may add photos to.")
                             : tr("No album named “{name}”.", ["name": query],
                                  comment: "Shown on the Add to Album sheet when no album has the name searched for. {name} is what was typed, as Holiday."))
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: tr("Search Albums",
                                                                                                        comment: "The placeholder of the search field that finds albums by name on the Add to Album sheet."))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel",
                              comment: "A button that closes a sheet, dialog or question without doing anything."), systemImage: "xmark", role: .cancel) { dismiss() }
                }
            }
            .alert(tr("New Album",
                      comment: "The title of the sheet or question that makes a new album, and the button that opens it."), isPresented: $naming) {
                TextField(tr("Title", comment: "A text field for a new album's name."), text: $newName)
                Button(tr("Cancel",
                          comment: "A button that closes a sheet, dialog or question without doing anything."), role: .cancel) {}
                Button(tr("Save",
                          comment: "A button that keeps the changes made on the sheet or page it is on.")) { createAlbum() }
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            } message: {
                Text(tr("Enter a name for this album.", comment: "The message of the question that asks for a new album's name."))
            }
            .alert(tr("Can't Create the Album",
                      comment: "The title of an alert when a new album could not be made; the server's reason is under it."),
                   isPresented: errorShown) {
                Button(tr("OK", comment: "A button that closes a message after it has been read.")) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private var errorShown: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { shown in if !shown { errorMessage = nil } })
    }

    /// An album: its cover, its name and how many items it holds.
    private func row(_ album: Album) -> some View {
        HStack(spacing: 12) {
            GridThumbnailImage(pipeline: session.pipeline, assetID: album.albumThumbnailAssetId)
                .frame(width: 52, height: 52)
                .clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(album.albumName)
                    .lineLimit(1)
                Text(tr(one: "{count} item", other: "{count} items", count: album.assetCount,
                        comment: "Under an album's name in a list of albums: how many photos and videos it holds."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if album.shared {
                Image(systemName: "person.2.fill")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(tr("Shared",
                                           comment: "VoiceOver's label for the symbol beside an album that is shared with other people."))
            }
        }
        .contentShape(Rectangle())
    }

    private func add(to album: Album) {
        let ids = ids
        let session = session
        let albumID = album.id
        session.albumActions.perform(session: session, albumID: albumID) {
            try await session.client.changeAlbumAssets(albumID, ids: ids)
        }
        onAdded(album.albumName)
        dismiss()
    }

    private func createAlbum() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let ids = ids
        let session = session
        creating = true
        Task {
            do {
                _ = try await session.client.createAlbum(name: name, assetIDs: ids)
                await session.reloadAlbums()
                onAdded(name)
                dismiss()
            } catch {
                session.handle(error)
                errorMessage = error.localizedDescription
            }
            creating = false
        }
    }
}

/// The account's album sheets for the window, as the Mac's AlbumPresentation has them: Add to Album for the photos in
/// `AlbumsActions.choosing`, and New Album (`creating`) with the photos given to `newAlbum(ids:model:)`, if any. Adding
/// ends the selection the photos came from; a new album opens through `navigationAlbumID`, as on the Mac.
struct GridAlbumActionsPresentation: ViewModifier {
    let session: LibrarySession
    let chrome: LibraryChrome

    func body(content: Content) -> some View {
        @Bindable var actions = session.albumActions
        content
            .sheet(item: $actions.choosing) { choice in
                AddToAlbumSheet(session: session, ids: choice.ids) { _ in chrome.finishSelection(of: choice.model) }
            }
            .sheet(isPresented: $actions.creating) {
                GridNewAlbumSheet(session: session)
            }
    }
}

/// New Album: its name and description, in a sheet of iOS's own; the photos it was asked with go into it.
struct GridNewAlbumSheet: View {
    let session: LibrarySession
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var description = ""
    @State private var busy = false
    @State private var errorMessage: String?
    @FocusState private var nameFocused: Bool

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let count = session.albumActions.initialAssetIDs.count
        NavigationStack {
            Form {
                Section {
                    TextField(tr("Title", comment: "A text field for a new album's name."), text: $name)
                        .focused($nameFocused)
                        .submitLabel(.done)
                        .onSubmit(create)
                    TextField(tr("Description",
                                 comment: "A text field for a new album's description."), text: $description, axis: .vertical)
                        .lineLimit(2...6)
                } footer: {
                    if count == 1 {
                        Text(tr("The item selected goes into the new album.",
                                comment: "A note under the new album's name and description: the photo chosen before goes into it."))
                    } else if count > 1 {
                        Text(tr(one: "The {count} item selected goes into the new album.",
                                other: "The {count} items selected go into the new album.", count: count,
                                comment: "A note under the new album's name and description: the photos and videos chosen before go into it."))
                    }
                }
                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(tr("New Album",
                                comment: "The title of the sheet or question that makes a new album, and the button that opens it."))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel",
                              comment: "A button that closes a sheet, dialog or question without doing anything."), systemImage: "xmark", role: .cancel) { dismiss() }
                        .disabled(busy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Create",
                              comment: "A button on the New Album sheet that makes the album."), systemImage: "checkmark", role: .confirm,
                           action: create)
                        .disabled(busy || trimmedName.isEmpty)
                }
            }
            .disabled(busy)
        }
        .interactiveDismissDisabled(busy)
        .onAppear { nameFocused = true }
    }

    private func create() {
        let title = trimmedName
        guard !title.isEmpty, !busy else { return }
        let actions = session.albumActions
        let ids = actions.initialAssetIDs
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        busy = true
        errorMessage = nil
        Task {
            do {
                let album = try await session.client.createAlbum(name: title, description: text.isEmpty ? nil : text, assetIDs: ids)
                await session.reloadAlbums()
                actions.didCreate(album.id)
                dismiss()
            } catch {
                session.handle(error)
                errorMessage = error.localizedDescription
            }
            busy = false
        }
    }
}
