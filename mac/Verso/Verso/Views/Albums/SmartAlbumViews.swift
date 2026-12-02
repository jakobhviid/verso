import SwiftUI

/// A smart album's page, pushed by the album's id, so an edit shows on it at once.
struct SmartAlbumLink: Hashable {
    let id: String
}

/// A smart album as a card among the albums, as an album's: the first photos its search finds, on a fade at their foot
/// its name and what it looks for, and its symbol in the corner.
struct SmartAlbumCard: View {
    @Environment(LibrarySession.self) private var session
    let album: SmartAlbum

    var body: some View {
        let photos = session.services.smartAlbums.covers[album.id] ?? []
        cover(photos)
            .aspectRatio(1.3, contentMode: .fit)
            .overlay(alignment: .bottom) { foot }
            .clipShape(.rect(cornerRadius: 12))
            .overlay(alignment: .topTrailing) {
                Image(systemName: "gearshape.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(.black.opacity(0.45), in: Circle())
                    .padding(8)
                    .help(tr("Smart Album", comment: "The tooltip of the symbol in the corner of a smart album's card: an album Verso fills by rules and keeps on the person's Apple devices."))
            }
            .contentShape(Rectangle())
            .task(id: album.query) {
                await session.services.smartAlbums.readCover(album, client: session.client, smartSearch: session.features.smartSearch)
            }
    }

    /// The first photo large beside two more, the first alone, or the symbol while there is none.
    @ViewBuilder private func cover(_ photos: [String]) -> some View {
        if photos.count >= 3 {
            GeometryReader { geometry in
                HStack(spacing: 2) {
                    RemoteThumbnail(pipeline: session.pipeline, assetID: photos[0], size: .preview)
                        .frame(width: geometry.size.width * 0.64)
                    VStack(spacing: 2) {
                        RemoteThumbnail(pipeline: session.pipeline, assetID: photos[1])
                        RemoteThumbnail(pipeline: session.pipeline, assetID: photos[2])
                    }
                }
            }
        } else {
            RemoteThumbnail(pipeline: session.pipeline, assetID: photos.first, size: .preview, placeholderSystemImage: "gearshape")
        }
    }

    private var foot: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(album.name).font(.headline).lineLimit(1)
            Text(album.summary).font(.caption).opacity(0.85).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .padding(.horizontal, 12).padding(.top, 28).padding(.bottom, 10)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.62)], startPoint: .top, endPoint: .bottom))
    }
}

/// A smart album's name and rules in the search filters' sheet: Save keeps it and, for a new one, opens it.
struct SmartAlbumEditor: View {
    @Environment(LibrarySession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State var draft: SmartAlbumDraft
    var saved: (SmartAlbum) -> Void = { _ in }
    @State private var ratingsEnabled = false

    var body: some View {
        SearchFiltersView(query: $draft.query, ratingsEnabled: ratingsEnabled, albumName: $draft.name) {
            guard let album = session.services.smartAlbums.save(id: draft.albumID, name: draft.name, query: draft.query) else { return }
            dismiss()
            saved(album)
        }
        .task { ratingsEnabled = (try? await session.client.searchPreferences())?.ratings?.enabled ?? false }
    }
}

/// A smart album's page: what its search finds, read anew each time it opens, under what it looks for, with Edit and
/// Delete beside it. Not in the toolbar: the grid's customizable toolbar is the window's, and a second one laid over it
/// put its search field in twice, which stopped the app and left the window's toolbar saved wrong (ToolbarRepair).
struct SmartAlbumView: View {
    @Environment(LibrarySession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var editing: SmartAlbumDraft?
    @State private var deleting = false

    var body: some View {
        if let album = session.services.smartAlbums.album(id) {
            AssetGridContainer(source: .filteredSearch(album.query), title: Text(album.name)) {
                HStack(spacing: 6) {
                    Image(systemName: "gearshape")
                    Text(album.summary).lineLimit(1)
                    Spacer()
                    Button(tr("Edit Smart Album…", comment: "A menu item or button that opens a sheet to change a smart album's name and rules."),
                           systemImage: "slider.horizontal.3") { editing = SmartAlbumDraft(editing: album) }
                        .labelStyle(.iconOnly)
                        .help(tr("Edit Smart Album", comment: "The tooltip of the button on a smart album's page that opens a sheet to change its name and rules."))
                    Button(tr("Delete Smart Album…", comment: "A menu item or button that asks, then deletes a smart album; the photos it shows stay in the library."),
                           systemImage: "trash") { deleting = true }
                        .labelStyle(.iconOnly)
                        .help(tr("Delete Smart Album", comment: "The tooltip of the button on a smart album's page that asks, then deletes the smart album."))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16).padding(.vertical, 8)
            }
            .navigationTitle(album.name)
            // Filled again each time it opens: a grid kept from before reads its search anew.
            .task(id: album.query) {
                let model = session.gridModel(for: .filteredSearch(album.query))
                if model.state == .loaded { await model.reload() }
            }
            .sheet(item: $editing) { draft in SmartAlbumEditor(draft: draft) }
            .confirmationDialog(tr("Delete “{name}”?", ["name": album.name],
                                   comment: "The title of the confirmation that asks before deleting a smart album; {name} is the smart album's name."),
                                isPresented: $deleting, titleVisibility: .visible) {
                Button(tr("Delete Smart Album", comment: "The button in the confirmation that deletes a smart album, an album Verso fills by rules and keeps on the person's Apple devices."),
                       role: .destructive) {
                    session.services.smartAlbums.delete(id)
                    dismiss()
                }
            } message: {
                Text(tr("The smart album goes from your Apple devices. The photos it shows stay in your library.", comment: "The message of the confirmation that asks before deleting a smart album."))
            }
        } else {
            ContentUnavailableView(tr("No Smart Album", comment: "The title shown on a smart album's page when the smart album no longer exists."), systemImage: "gearshape",
                                   description: Text(tr("This smart album was deleted.", comment: "Shown on a smart album's page under No Smart Album.")))
        }
    }
}
