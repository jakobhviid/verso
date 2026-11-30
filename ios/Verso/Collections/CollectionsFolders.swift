// The server's folders, as Collections' Folders opens them: cards, as Albums' (ARCHITECTURE.md, "The server's folders"),
// in the card sizes every card page shares (CardSize). The page opens past the folders that hold one folder alone and
// names their path under its title. A folder with folders in it opens a page of their cards, its own photos first as a
// card of their own; one without opens its photos (Route.photos). A card reads its folders' photos as it comes into view
// (FolderPreviews, shared with the Mac).

import SwiftUI

/// The folders the library's originals sit in, as Immich's Folders view has them.
struct CollectionsFoldersPage: View {
    let session: LibrarySession
    @State private var tree: ExploreFolderTree?
    @State private var error: String?

    var body: some View {
        Group {
            if let tree {
                CollectionsFolderCards(session: session, nodes: tree.roots, folder: nil, refresh: { await load() })
            } else if let error {
                ContentUnavailableView("Folders Unavailable", systemImage: "folder", description: Text(error))
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Folders")
        .navigationSubtitle(tree?.start ?? "")
        .cardPageTop()
        .task(id: session.services.reconnections) { await load() }
    }

    private func load() async {
        do {
            tree = ExploreFolderNode.tree(try await session.client.explorePaths())
            error = nil
        } catch is CancellationError {
        } catch {
            session.handle(error)
            if tree == nil { self.error = error.localizedDescription }
        }
    }
}

/// A folder's cards: its own photos first where it holds any, then its subfolders; the top's folders for none.
struct CollectionsFolderCards: View {
    let session: LibrarySession
    let nodes: [ExploreFolderNode]
    let folder: ExploreFolderNode?
    var refresh: (() async -> Void)? = nil
    @AppStorage(CardSize.key) private var cardSize = 0
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.pushRoute) private var pushRoute
    @State private var page = CardPageWidth()

    /// The card sizes on this page: Albums'.
    static let ladder = CardLadder(compactColumns: [2, 2, 1, 1, 1], widths: [240, 240, 300, 370, 450], spacing: 14)

    var body: some View {
        let own = folder.flatMap { $0.hasPhotos ? $0 : nil }
        let first = own == nil ? 0 : 1
        CardGrid(
            sections: [CardGridSection(id: "folders", count: first + nodes.count)],
            card: { _, item, _ in
                if let own, item == 0 {
                    return AnyView(CollectionsFolderCard(session: session, node: own, ownPhotos: true)
                        .cardOpens { pushRoute(.photos(.explore(.folder(own.id)), title: own.name)) })
                }
                let node = nodes[item - first]
                return AnyView(CollectionsFolderCard(session: session, node: node)
                    .cardOpens { pushRoute(Self.route(node)) })
            },
            footer: nodes.isEmpty && own == nil
                ? AnyView(ContentUnavailableView("No Folders", systemImage: "folder").frame(maxWidth: .infinity).padding(.top, 48)) : nil,
            ladder: Self.ladder, size: $cardSize, regular: horizontalSizeClass == .regular,
            contentKey: nodes.map(\.id), top: 16, refresh: refresh)
        .cardPageWidth($page, regular: horizontalSizeClass == .regular)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    CardZoomControls(size: $cardSize, ladder: Self.ladder, page: cardPage)
                } label: {
                    Label("View Options", systemImage: "line.3.horizontal.decrease")
                }
            }
        }
    }

    /// A folder with folders in it opens their cards; one with photos alone opens its photos.
    static func route(_ node: ExploreFolderNode) -> Route {
        node.children == nil ? .photos(.explore(.folder(node.id)), title: node.name) : .collections(.folder(node))
    }

    /// The width the cards share: the page's, less its margins.
    private var cardPage: CardPageWidth {
        CardPageWidth(width: max(0, page.width - 32), regular: page.regular)
    }
}

/// A folder as a card, as an album's (AlbumCard): its newest photo large beside two more, from its own photos or its
/// first subfolders' (`ExploreFolderNode.coverFrom`), a folder's symbol until they are read; on a fade at their foot its
/// name and how many folders and items it holds. `ownPhotos` makes it the card of the folder's own photos, titled so.
struct CollectionsFolderCard: View {
    let session: LibrarySession
    let node: ExploreFolderNode
    var ownPhotos = false

    var body: some View {
        let previews = session.services.folderPreviews
        let coverFrom = ownPhotos ? [node.id] : node.coverFrom
        let items = node.hasPhotos ? previews.contents(of: node.id).map { Int($0.count) } : nil
        let facts = ExploreFolderNode.facts(subfolders: ownPhotos ? 0 : node.children?.count ?? 0, items: items)
        let title = ownPhotos ? String(localized: "Photos in This Folder") : node.name
        photos(previews.photos(from: coverFrom))
            .aspectRatio(1.3, contentMode: .fit)
            .overlay(alignment: .bottom) { foot(title: title, facts: facts) }
            .clipShape(.rect(cornerRadius: 12, style: .continuous))
            .contentShape(.rect(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: title))
            .accessibilityValue(Text(verbatim: facts))
            .task(id: coverFrom) {
                await previews.read(coverFrom, client: session.client)
            }
    }

    /// The cover large beside two more, or the cover alone.
    @ViewBuilder private func photos(_ photos: [String]) -> some View {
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
            AlbumsThumbnail(pipeline: session.pipeline, assetID: photos.first, size: .preview, placeholderSystemImage: "folder")
        }
    }

    private func foot(title: String, facts: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title)
                .font(.headline)
                .lineLimit(1)
            Text(verbatim: facts)
                .font(.caption)
                .opacity(0.85)
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.top, 28)
        .padding(.bottom, 10)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.62)], startPoint: .top, endPoint: .bottom))
    }
}
