import SwiftUI
import AppKit

@MainActor enum SharingClipboard {
    static func copy(_ url: URL) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
    }
}

struct SharedLinksView: View {
    @Environment(LibrarySession.self) private var session
    @State private var editing: SharedLink?
    @State private var sharingLink: SharedLink?
    @State private var deleting: SharedLink?
    @State private var showCreate = false
    @State private var albumID = ""
    // Shared links: the Immich web app's tabs, as view options.
    @AppStorage("sharedLinks.filter") private var filter = SharedLinksFilter.all
    @AppStorage("sharedLinks.hideExpired") private var hideExpired = false
    @AppStorage(CardSize.key) private var cardSize = 0
    @State private var cardZoom = CardZoom()
    /// The link cards at each size.
    private static let cards = CardLayout(widths: [260, 300, 360, 430, 500])

    /// Whether the view options leave some links out.
    private var isFiltered: Bool { filter != .all || hideExpired }

    var body: some View {
        @Bindable var sharing = session.sharing
        let links = filter.links(sharing.links, hideExpired: hideExpired)
        Group {
            if !sharing.linksAvailable {
                ContentUnavailableView(tr("Shared Links Unavailable", comment: "On the Shared Links page (links that share photos and albums on the web), when the server has them off."), systemImage: "link", description: Text(tr("Shared links are disabled or unavailable on this server.", comment: "On the Shared Links page (links that share photos and albums on the web): under Shared Links Unavailable.")))
            } else if links.isEmpty && !sharing.links.isEmpty {
                ContentUnavailableView {
                    Label(tr("No Matching Links", comment: "On the Shared Links page (links that share photos and albums on the web), when View Options hide every link."), systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text(tr("No links match the selected view options.", comment: "On the Shared Links page (links that share photos and albums on the web): under No Matching Links."))
                } actions: {
                    Button(tr("Show All Links", comment: "On the Shared Links page (links that share photos and albums on the web): a button that clears the view options.")) { filter = .all; hideExpired = false }
                }
            } else if sharing.links.isEmpty {
                ContentUnavailableView(tr("No Shared Links", comment: "On the Shared Links page (links that share photos and albums on the web), when there are none."), systemImage: "link",
                                       description: Text(tr("Select photos or choose an album to share with a public link.", comment: "On the Shared Links page (links that share photos and albums on the web): under No Shared Links.")))
            } else {
                // The links as cards, as Linux shows them (ARCHITECTURE.md, "Verso on the Mac").
                ScrollView {
                    LazyVGrid(columns: Self.cards.columns(cardSize), spacing: 24) {
                        ForEach(links) { link in
                            SharedLinkCard(link: link, edit: { editing = link }, delete: { deleting = link })
                                .contextMenu {
                                    Button(tr("Copy Link", comment: "A button or menu item that copies a web address to the clipboard.")) { Task { await copy(link) } }
                                    Button(tr("Share…", comment: "A menu item or button that opens the system's sharing menu for what is chosen.")) { sharingLink = link }
                                    Button(tr("Edit Link…", comment: "A menu item or tooltip that opens the sheet to edit a shared link.")) { editing = link }
                                    Divider()
                                    Button(tr("Delete Link…", comment: "A menu item that deletes a shared link, after asking."), role: .destructive) { deleting = link }
                                }
                                .cardZoomItem(link.id)
                        }
                    }
                    .cardGrid(Self.cards)
                    .padding(20)
                }
                .cardZoom($cardSize, cardZoom)
            }
        }
        .navigationTitle(tr("Shared Links", comment: "The name of the page of the links that share photos and albums (Immich's Shared Links), in the sidebar and as the window's title."))
        .navigationDestination(for: SharedLinkDestination.self) { destination in
            switch destination {
            case .album(let id): AlbumDetailView(id: id)
            case .link(let id): SharedLinkDetailView(id: id)
            }
        }
        .cardSizeCommands($cardSize, zoom: cardZoom)
        .pageToolbar("sharedLinks") {
            CardSizeToolbarItems(size: $cardSize, zoom: cardZoom)
            ToolbarItem(id: "viewOptions") { viewOptions.disabled(!sharing.linksAvailable) }
            ToolbarItem(id: "shareAlbum") {
                Menu(tr("Share Album", comment: "On the Shared Links page (links that share photos and albums on the web): a toolbar menu of the albums, to make a link that shares one."), systemImage: "link.badge.plus") {
                    ForEach(session.albums) { album in
                        Button(album.albumName) { albumID = album.id; showCreate = true }
                    }
                }
                .menuIndicator(.hidden)
                .disabled(!sharing.linksAvailable || session.albums.isEmpty)
            }
            ToolbarItem(id: "refresh") { Button(tr("Refresh", comment: "On the Shared Links page (links that share photos and albums on the web): a toolbar button that reads the links again from the server."), systemImage: "arrow.clockwise") { Task { await sharing.reload() } } }
        }
        .sheet(item: $sharingLink) { SharedLinkURLSheet(link: $0) }
        .sheet(item: $editing) { SharedLinkEditor(link: $0) }
        .sheet(isPresented: $showCreate) { SharedLinkEditor(albumID: albumID) }
        .confirmationDialog(tr("Delete public link?", comment: "On the Shared Links page (links that share photos and albums on the web): the question before deleting a link."), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button(tr("Delete Link", comment: "The button that deletes a shared link, in the question before."), role: .destructive) {
                if let link = deleting { Task { await sharing.perform { try await session.client.deleteSharedLink(link.id) } } }
            }
        } message: { Text(tr("Anyone with this link will lose access. The photos remain in your library.", comment: "On the Shared Links page (links that share photos and albums on the web): under the question before deleting a link.")) }
        .sharingError()
        .task { await sharing.reload() }
    }

    private var viewOptions: some View {
        Menu {
            Picker(tr("Show", context: "filter", comment: "In a View Options menu: the heading of the choices of what shows. A verb."), selection: $filter.animation(.smooth(duration: 0.35))) {
                ForEach(SharedLinksFilter.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
            Divider()
            Toggle(tr("Hide Expired Links", comment: "On the Shared Links page (links that share photos and albums on the web), in View Options: a switch that hides the links that no longer work."), isOn: $hideExpired.animation(.smooth(duration: 0.35)))
        } label: {
            Label(tr("View Options", comment: "The toolbar menu of a photo grid's choices: what shows, the order, month headings and the date scroller; also its tooltip."), systemImage: isFiltered ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
        }
        .menuIndicator(.hidden)
        .help(tr("View Options", comment: "The toolbar menu of a photo grid's choices: what shows, the order, month headings and the date scroller; also its tooltip."))
    }

    private func copy(_ link: SharedLink) async {
        do { SharingClipboard.copy(try await session.client.sharingPublicURL(link)) }
        catch { session.sharing.error = error.localizedDescription }
    }
}

private struct SharingErrorModifier: ViewModifier {
    @Environment(LibrarySession.self) private var session
    func body(content: Content) -> some View {
        content.alert(tr("Sharing Failed", comment: "The title of a message when sharing photos or an album failed."), isPresented: Binding(get: { session.sharing.error != nil }, set: { if !$0 { session.sharing.error = nil } })) {
            Button(tr("OK", comment: "A button that closes a message once it is read.")) { session.sharing.error = nil }
        } message: { Text(session.sharing.error ?? "") }
    }
}
extension View {
    func sharingError() -> some View { modifier(SharingErrorModifier()) }
}

private struct SharedLinkURLSheet: View {
    @Environment(LibrarySession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let link: SharedLink
    @State private var url: URL?
    @State private var error: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(link.title).font(.title2.bold())
            if let url {
                Text(url.absoluteString).textSelection(.enabled)
                HStack {
                    Button(tr("Copy Link", comment: "A button or menu item that copies a web address to the clipboard.")) { SharingClipboard.copy(url) }
                    ShareLink(item: url)
                }
            } else if let error { Text(error).foregroundStyle(.red) }
            else { ProgressView(tr("Loading Public URL…", comment: "In the sheet of a new shared link, while its web address comes from the server.")) }
            Button(tr("Done", comment: "A button that closes a sheet or ends editing, keeping what was done.")) { dismiss() }.keyboardShortcut(.defaultAction)
        }.padding(24).frame(width: 440)
        .task {
            do { url = try await session.client.sharingPublicURL(link) }
            catch { self.error = error.localizedDescription }
        }
    }
}
