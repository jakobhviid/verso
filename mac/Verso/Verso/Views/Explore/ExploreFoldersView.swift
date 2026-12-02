import SwiftUI
import VersoCore

/// The server's folders as cards, as Albums shows albums (ARCHITECTURE.md, "The server's folders"): the page opens past
/// the folders that hold one folder alone, whose path it names under its title; each card opens its folder's page.
/// View Options orders the cards by name, A to Z or Z to A, here and on every folder's page.
struct ExploreFoldersView: View {
    @Environment(LibrarySession.self) private var session
    @State private var error: String?
    @AppStorage(CardSize.key) private var cardSize = 0
    @State private var cardZoom = CardZoom()

    var body: some View {
        let tree = session.services.folderPreviews.tree
        ScrollView {
            LazyVGrid(columns: ExploreFolderCard.cards.columns(cardSize), spacing: 20) {
                ForEach(tree?.roots ?? []) { node in
                    NavigationLink(value: node) { ExploreFolderCard(node: node) }
                        .buttonStyle(.plain)
                        .cardZoomItem(node.id)
                }
            }
            .cardGrid(ExploreFolderCard.cards)
            .padding(20)
        }
        .cardZoom($cardSize, cardZoom)
        .navigationDestination(for: ExploreFolderNode.self) { node in
            ExploreFolderView(node: node)
        }
        .navigationSubtitle(tree?.start ?? "")
        .cardSizeCommands($cardSize, zoom: cardZoom)
        .pageToolbar("folders") {
            CardSizeToolbarItems(size: $cardSize, zoom: cardZoom)
            ToolbarItem(id: "viewOptions") { FolderViewOptions() }
        }
        .overlay { if let error { ContentUnavailableView(tr("Folders Unavailable", comment: "The title shown on the Folders page when the server's folders could not be read; the reason is shown under it."), systemImage: "folder", description: Text(error)) } }
        .task(id: session.services.reconnections) {
            do { try await session.services.folderPreviews.readTree(client: session.client); error = nil }
            catch { self.error = error.localizedDescription }
        }
    }
}

/// The Folders pages' View Options: the cards' order, remembered for every level. The folders are arranged again in it
/// (`FolderPreviews.arrange`), so each card takes its photos from the subfolders its page shows first.
struct FolderViewOptions: View {
    @Environment(LibrarySession.self) private var session
    @AppStorage(FolderOrder.key) private var order = FolderOrder.name

    var body: some View {
        Menu {
            Picker(tr("Sort By", comment: "The heading of the choices in a View Options or Sort menu that set the order cards or photos are shown in."), selection: Binding(get: { order }, set: { chosen in
                order = chosen
                session.services.folderPreviews.arrange(chosen)
            })) {
                ForEach(FolderOrder.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            Label(tr("View Options", comment: "The name and tooltip of the toolbar menu that sets how a page's cards or photos are ordered and shown."), systemImage: "line.3.horizontal.decrease")
        }
        .menuIndicator(.hidden)
        .help(tr("View Options", comment: "The name and tooltip of the toolbar menu that sets how a page's cards or photos are ordered and shown."))
    }
}

/// A folder's page: its photos under its name, its path and its subfolders' cards.
struct ExploreFolderView: View {
    @Environment(LibrarySession.self) private var session
    let opened: ExploreFolderNode
    @AppStorage(CardSize.key) private var cardSize = 0

    init(node: ExploreFolderNode) {
        opened = node
    }

    /// The folder as the tree has it now, its subfolders in the order last chosen.
    private var node: ExploreFolderNode { session.services.folderPreviews.current(opened) }

    var body: some View {
        // Like an album's or a person's page: the folder's name, its path and its subfolders head the page and scroll
        // away with its photos, and the toolbar shows the name once they have.
        AssetGridContainer(source: .explore(.folder(node.id)), title: Text(verbatim: node.name), headerScrolls: true) {
            header
        }
        // The subfolders are what a folder without photos of its own holds, so its empty page only says so quietly.
        .environment(\.gridEmptyNote, node.children == nil ? nil : tr("No photos directly in this folder", comment: "A quiet note on the page of a server folder that holds only subfolders and no photos of its own, under the subfolders' cards."))
        // The subfolders' order, beside the photos' own buttons.
        .environment(\.gridPageControls, node.children == nil ? nil : GridPageControls(key: "folders", view: AnyView(FolderViewOptions())))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: node.name).font(.largeTitle.bold()).lineLimit(1)
                .help(node.name)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: node.id).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                .textSelection(.enabled)
            if let children = node.children {
                // The subfolders as the Folders page's cards, at the cards' size; the page's − and + are its photos'.
                LazyVGrid(columns: ExploreFolderCard.cards.columns(cardSize), spacing: 20) {
                    ForEach(children) { child in
                        NavigationLink(value: child) { ExploreFolderCard(node: child) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(.top, 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 12)
    }
}

/// A folder as a card, as an album's (`AlbumCard`): its newest photo large beside two more, from its own photos or its
/// first subfolders' (`ExploreFolderNode.coverFrom`), the cover the person chose first, a folder's symbol until they
/// are read; on a fade at their foot its name and how many folders and items it holds; and a folder's sign in the
/// corner when it holds folders, where a smart album shows its gear. Its folders are read as it comes into view and
/// kept for the session (`FolderPreviews`). Its menu offers Use Automatic Cover once a cover is chosen for it.
struct ExploreFolderCard: View {
    @Environment(LibrarySession.self) private var session
    let node: ExploreFolderNode

    /// The cards at each size, as Albums'.
    static let cards = CardLayout(widths: [200, 240, 300, 370, 450])

    var body: some View {
        let previews = session.services.folderPreviews
        let covers = session.services.folderCovers
        let photos = previews.photos(from: node.coverFrom)
        let items = node.hasPhotos ? previews.contents(of: node.id).map { Int($0.count) } : nil
        self.photos(photos)
            .aspectRatio(1.3, contentMode: .fit)
            .overlay(alignment: .bottom) { foot(ExploreFolderNode.facts(subfolders: node.children?.count ?? 0, items: items)) }
            .clipShape(.rect(cornerRadius: 12))
            .overlay(alignment: .topTrailing) {
                if node.children != nil {
                    Image(systemName: "folder.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(.black.opacity(0.45), in: Circle())
                        .padding(8)
                }
            }
            .contentShape(Rectangle())
            .help(node.id)
            .contextMenu {
                if covers.cover(of: node.id) != nil {
                    Button(tr("Use Automatic Cover", comment: "A card's menu item that drops the cover photo the person chose, so the card shows its newest photos again.")) { covers.useAutomatic(for: node.id) }
                }
            }
            // Again when the order changes which subfolders it takes its photos from; those read before are kept.
            .task(id: node.coverFrom) {
                await previews.read(node.coverFrom, client: session.client)
            }
    }

    /// The cover large beside two more, or the cover alone.
    @ViewBuilder private func photos(_ photos: [String]) -> some View {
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
        } else if let cover = photos.first {
            RemoteThumbnail(pipeline: session.pipeline, assetID: cover, size: .preview)
        } else {
            Rectangle().fill(.quaternary)
                .overlay { Image(systemName: "folder").font(.largeTitle).foregroundStyle(.tertiary) }
        }
    }

    private func foot(_ facts: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: node.name).font(.headline).lineLimit(1)
            if !facts.isEmpty {
                Text(verbatim: facts).font(.caption).opacity(0.85).lineLimit(1)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.top, 28).padding(.bottom, 10)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.62)], startPoint: .top, endPoint: .bottom))
    }
}

/// The folders whose names hold the words searched for (ARCHITECTURE.md, "The server's folders"), as the Folders page's
/// cards in a row above a search's results, under the heading Folders; each opens its folder's page.
struct SearchFolderCards: View {
    let folders: [ExploreFolderNode]
    /// A card's width; its height follows from the cards' shape.
    private static let width: CGFloat = 180

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Folders", context: "page", comment: "The name of the page of the server's folders (Immich's Folders), in the sidebar, as its title, and as the heading of the folder cards above a search's results.")).font(.headline).accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 14) {
                    ForEach(folders) { node in
                        NavigationLink(value: node) { ExploreFolderCard(node: node) }
                            .buttonStyle(.plain)
                            .frame(width: Self.width)
                    }
                }
            }
            // As tall as a card: a sideways scroll view would otherwise take all the height the header is offered.
            .frame(height: Self.width / 1.3)
            .scrollIndicators(.never)
        }
    }
}
