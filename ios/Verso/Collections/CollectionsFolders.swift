// The server's folders, as Collections' Folders opens them: cards, as Albums' (ARCHITECTURE.md, "The server's folders"),
// in the card sizes every card page shares (CardSize). The page opens past the folders that hold one folder alone and
// names their path under its title. A folder with folders in it opens a page of their cards, its own photos first as a
// card of their own; one without opens its photos (Route.photos). A card reads its folders' photos as it comes into view
// (FolderPreviews, shared with the Mac), shows the cover chosen for it first (FolderCovers), and a folder's sign in its
// corner when it holds folders. View Options orders the cards by name, A to Z or Z to A, at every level: the tree is
// made again in that order, so a card's photos come from the subfolders its page shows first.

import SwiftUI

/// The folders the library's originals sit in, as Immich's Folders view has them.
struct CollectionsFoldersPage: View {
    let session: LibrarySession
    @State private var error: String?

    var body: some View {
        let tree = session.services.folderPreviews.tree
        Group {
            if let tree {
                CollectionsFolderCards(session: session, nodes: tree.roots, folder: nil, refresh: { await load() })
            } else if let error {
                ContentUnavailableView(tr("Folders Unavailable",
                                          comment: "The title of the Folders page when the server's folders could not be read; the error is shown under it."),
                                       systemImage: "folder", description: Text(error))
            } else {
                ProgressView()
            }
        }
        .navigationTitle(tr("Folders",
                            comment: "The Folders page and heading: the library's photos by the folders they were uploaded from."))
        .navigationSubtitle(tree?.start ?? "")
        .cardPageTop()
        .task(id: session.services.reconnections) { await load() }
    }

    private func load() async {
        do {
            try await session.services.folderPreviews.readTree(client: session.client)
            error = nil
        } catch is CancellationError {
        } catch {
            session.handle(error)
            if session.services.folderPreviews.tree == nil { self.error = error.localizedDescription }
        }
    }
}

/// A folder's cards: its own photos first where it holds any, then its subfolders in the order View Options chose; the
/// top's folders for none.
struct CollectionsFolderCards: View {
    let session: LibrarySession
    /// The folders, in the order the tree was made in (`folders.order`).
    let nodes: [ExploreFolderNode]
    let folder: ExploreFolderNode?
    var refresh: (() async -> Void)? = nil
    @AppStorage(CardSize.key) private var cardSize = 0
    @AppStorage(FolderOrder.key) private var order = FolderOrder.name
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
                ? AnyView(ContentUnavailableView(tr("No Folders",
                                                    comment: "Shown on the Folders page, or a folder's page, when it holds no folders."),
                                                 systemImage: "folder")
                    .frame(maxWidth: .infinity).padding(.top, 48)) : nil,
            ladder: Self.ladder, size: $cardSize, regular: horizontalSizeClass == .regular,
            contentKey: nodes.map(\.id), top: 16, refresh: refresh)
        .cardPageWidth($page, regular: horizontalSizeClass == .regular)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    CardZoomControls(size: $cardSize, ladder: Self.ladder, page: cardPage)
                    // The folders arranged again in the order chosen, so each card takes its photos from the subfolders
                    // its page shows first.
                    Picker(selection: Binding(get: { order }, set: { chosen in
                        order = chosen
                        session.services.folderPreviews.arrange(chosen)
                    })) {
                        ForEach(FolderOrder.allCases) { Text($0.title).tag($0) }
                    } label: {
                        Label(tr("Sort By",
                                 comment: "The heading of the choice of order in a page's View Options menu."), systemImage: "arrow.up.arrow.down")
                    }
                    .pickerStyle(.menu)
                } label: {
                    Label(tr("View Options",
                             comment: "The name of the menu in a page's bar with the page's sizes, sorting and filters; read by VoiceOver."),
                          systemImage: "line.3.horizontal.decrease")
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
/// first subfolders' (`ExploreFolderNode.coverFrom`), the cover chosen for it first, a folder's symbol until they are
/// read; on a fade at their foot its name and how many folders and items it holds; a folder's sign in the corner when it
/// holds folders, where a smart album shows its gear. `ownPhotos` makes it the card of the folder's own photos, titled
/// so. Its long press offers Use Automatic Cover once a cover is chosen for the folder.
struct CollectionsFolderCard: View {
    let session: LibrarySession
    let node: ExploreFolderNode
    var ownPhotos = false

    var body: some View {
        let previews = session.services.folderPreviews
        let covers = session.services.folderCovers
        let coverFrom = ownPhotos ? [node.id] : node.coverFrom
        let items = node.hasPhotos ? previews.contents(of: node.id).map { Int($0.count) } : nil
        let facts = ExploreFolderNode.facts(subfolders: ownPhotos ? 0 : node.children?.count ?? 0, items: items)
        let title = ownPhotos ? tr("Photos in This Folder",
                                        comment: "The first card on a folder's page, which opens the photos in the folder itself, not in its subfolders.") : node.name
        let holdsFolders = !ownPhotos && node.children != nil
        photos(previews.photos(from: coverFrom))
            .aspectRatio(1.3, contentMode: .fit)
            .overlay(alignment: .bottom) { foot(title: title, facts: facts) }
            .clipShape(.rect(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if holdsFolders {
                    Image(systemName: "folder.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(.black.opacity(0.45), in: Circle())
                        .padding(8)
                }
            }
            .contentShape(.rect(cornerRadius: 12, style: .continuous))
            .contextMenu {
                if covers.cover(of: node.id) != nil {
                    Button(tr("Use Automatic Cover",
                              comment: "A menu item on a folder's card that drops the cover chosen for it, so its newest photos show again."),
                           systemImage: "photo.on.rectangle") { covers.useAutomatic(for: node.id) }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: title))
            .accessibilityValue(Text(verbatim: facts))
            // For UI tests, which find a folder's card by its path; VoiceOver does not read it.
            .accessibilityIdentifier((ownPhotos ? "folderPhotos:" : "folder:") + node.id)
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

/// The folders whose names hold the words searched for (ARCHITECTURE.md, "The server's folders"), as Folders' cards in a
/// row above a search's results, under the heading Folders; each opens as on Folders. The grid's header has no
/// environment of the page's, so the page hands its `pushRoute` over.
struct SearchFolderCards: View {
    let session: LibrarySession
    let folders: [ExploreFolderNode]
    let pushRoute: PushRoute
    /// A card's width; its height follows from the cards' shape.
    private static let width: CGFloat = 200

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("Folders",
                    comment: "The Folders page and heading: the library's photos by the folders they were uploaded from."))
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 16)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(folders) { node in
                        CollectionsFolderCard(session: session, node: node)
                            .frame(width: Self.width)
                            .cardOpens { pushRoute(CollectionsFolderCards.route(node)) }
                    }
                }
            }
            // As tall as a card: a sideways scroll view would otherwise take all the height the header is offered.
            .frame(height: Self.width / 1.3)
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .scrollIndicators(.hidden)
        }
    }
}
