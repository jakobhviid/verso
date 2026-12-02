// Smart albums on iOS (ARCHITECTURE.md, "Smart albums"), as on the Mac: a card among the albums with the first photos
// its search finds, its name and what it looks for; the search filters' sheet with its name, words and order to make
// or edit one; and its page, its search run anew each time it opens, with Edit and Delete in its menu. They are kept
// in iCloud and on the device (SmartAlbums), never on the server.

import SwiftUI

/// A smart album as a card: the first photos its search finds, on a fade at their foot its name and what it looks for,
/// and its symbol in the corner.
struct SmartAlbumCard: View {
    let session: LibrarySession
    let album: SmartAlbum

    var body: some View {
        let photos = session.services.smartAlbums.covers[album.id] ?? []
        cover(photos)
            .aspectRatio(1.3, contentMode: .fit)
            .overlay(alignment: .bottom) { foot }
            .clipShape(.rect(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .topTrailing) {
                Image(systemName: "gearshape.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(.black.opacity(0.45), in: Circle())
                    .padding(8)
            }
            .contentShape(.rect(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: album.name))
            .accessibilityValue(tr("Smart Album: {rules}", ["rules": album.summary],
                                   comment: "VoiceOver's value for a smart album's card. {rules} is what it looks for, as Beach, 2024, rated 4 or more."))
            .task(id: album.query) {
                await session.services.smartAlbums.readCover(album, client: session.client, smartSearch: session.features.smartSearch)
            }
    }

    /// The first photo large beside two more, the first alone, or the symbol while there is none.
    @ViewBuilder private func cover(_ photos: [String]) -> some View {
        if photos.count >= 3 {
            GeometryReader { geometry in
                HStack(spacing: 2) {
                    AlbumsThumbnail(pipeline: session.pipeline, assetID: photos[0], size: .preview)
                        .frame(width: geometry.size.width * 0.64)
                    VStack(spacing: 2) {
                        AlbumsThumbnail(pipeline: session.pipeline, assetID: photos[1])
                        AlbumsThumbnail(pipeline: session.pipeline, assetID: photos[2])
                    }
                }
            }
        } else {
            AlbumsThumbnail(pipeline: session.pipeline, assetID: photos.first, size: .preview, placeholderSystemImage: "gearshape")
        }
    }

    private var foot: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: album.name).font(.headline).lineLimit(1)
            Text(album.summary).font(.caption).opacity(0.85).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .padding(.horizontal, 12).padding(.top, 28).padding(.bottom, 10)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.62)], startPoint: .top, endPoint: .bottom))
    }
}

/// A smart album's name and rules in the search filters' sheet: Save keeps it, and tells `saved`.
struct SmartAlbumSheet: View {
    let session: LibrarySession
    let draft: SmartAlbumDraft
    var saved: (SmartAlbum) -> Void = { _ in }
    @State private var ratingsEnabled = false

    var body: some View {
        SearchFiltersSheet(session: session, query: draft.query, ratingsEnabled: ratingsEnabled, albumName: draft.name,
                           saveAlbum: { query, name in
                               guard let album = session.services.smartAlbums.save(id: draft.albumID, name: name, query: query) else { return false }
                               saved(album)
                               return true
                           },
                           apply: { _ in })
            .task { ratingsEnabled = (try? await session.client.searchPreferences())?.ratings?.enabled ?? false }
    }
}

/// A smart album's page: what its search finds, read anew each time it opens, under what it looks for; Edit Smart
/// Album and Delete Smart Album in its menu.
struct SmartAlbumPage: View {
    let session: LibrarySession
    let id: String
    @Environment(\.dismiss) private var dismiss
    @State private var editing: SmartAlbumDraft?
    @State private var deleting = false

    var body: some View {
        if let album = session.services.smartAlbums.album(id) {
            let source = GridSource.filteredSearch(album.query)
            AssetGridPage(session: session, source: source, title: album.name,
                          header: AnyView(
                            Label(album.summary, systemImage: "gearshape")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)))
                .id(source)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button(tr("Edit Smart Album",
                                      comment: "A menu item that opens a smart album's rules to change them."), systemImage: "slider.horizontal.3") {
                                editing = SmartAlbumDraft(editing: album)
                            }
                            Button(tr("Delete Smart Album",
                                      comment: "A menu item, and the button that confirms it, that deletes a smart album; the photos it shows stay in the library."), systemImage: "trash", role: .destructive) {
                                deleting = true
                            }
                        } label: {
                            Label(tr("Smart Album",
                                     comment: "VoiceOver's name for the menu in a smart album's page bar that edits or deletes it."),
                                  systemImage: "gearshape")
                        }
                    }
                }
                // Filled again each time it opens: a grid kept from before reads its search anew.
                .task(id: album.query) {
                    let model = session.gridModel(for: source)
                    if model.state == .loaded { await model.reload() }
                }
                .sheet(item: $editing) { draft in SmartAlbumSheet(session: session, draft: draft) }
                .confirmationDialog(tr("Delete “{album}”?", ["album": album.name],
                                       comment: "The question asked before a smart album is deleted. {album} is its name, as Beach Days."), isPresented: $deleting, titleVisibility: .visible) {
                    Button(tr("Delete Smart Album",
                              comment: "A menu item, and the button that confirms it, that deletes a smart album; the photos it shows stay in the library."), role: .destructive) {
                        session.services.smartAlbums.delete(id)
                        dismiss()
                    }
                } message: {
                    Text(tr("The smart album goes from your Apple devices. The photos it shows stay in your library.",
                            comment: "The message of the question asked before a smart album is deleted. Smart albums are kept in iCloud, on the person's Apple devices alone."))
                }
        } else {
            ContentUnavailableView(tr("No Smart Album",
                                      comment: "The title of a smart album's page after the smart album was deleted."),
                                   systemImage: "gearshape",
                                   description: Text(tr("This smart album was deleted.",
                                                        comment: "The message of a smart album's page after the smart album was deleted.")))
        }
    }
}
