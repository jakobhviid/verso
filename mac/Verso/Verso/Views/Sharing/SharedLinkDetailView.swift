import SwiftUI

/// A link to chosen photos, as an album's page is, as on Linux (ARCHITECTURE.md, "Verso on the Mac"): its photos in
/// the grid, newest first, to look at, select and take out of it (Remove from Link; ⌫ takes them out, as in an
/// album, and never deletes them, as they are the library's). Above them its title, what it is (until when, what
/// visitors may do), how far it reaches, and its actions where the eye already is for the link: using it (Copy Link,
/// Open Link) apart from changing it (Add Photos, Edit). Delete Link is in the Link menu, and closes the page.
struct SharedLinkDetailView: View {
    @Environment(LibrarySession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let id: String
    @State private var link: SharedLink?
    @State private var error: String?
    @State private var editing = false
    @State private var adding = false
    @State private var deleting = false
    @State private var deleted = false

    private var model: AssetGridModel { session.gridModel(for: .sharedLink(id)) }

    var body: some View {
        Group {
            if deleted {
                ContentUnavailableView(tr("Link Deleted", comment: "On a shared link's page, after it was deleted."), systemImage: "link")
            } else if let link {
                AssetGridContainer(source: .sharedLink(id), title: Text(verbatim: link.title), headerScrolls: true) {
                    header(link)
                }
                .environment(\.gridEmptyAddPhotos, GridAddPhotos(id: id) { adding = true })
                .environment(\.gridPageControls, GridPageControls(key: link.id, view: AnyView(linkMenu(link))))
            } else if let error {
                ContentUnavailableView { Label(tr("Couldn't Load Link", comment: "On a shared link's page, when it could not be loaded."), systemImage: "link") }
                description: { Text(error) } actions: { Button(tr("Try Again", comment: "A button that tries a failed action again.")) { Task { await load() } } }
                .pageToolbar("sharedLinkError")
            } else {
                ProgressView().pageToolbar("sharedLinkLoading")
            }
        }
        .task(id: id) { await load() }
        // A photo taken out in the grid (Remove from Link, ⌫): the header's count and the picker's photos follow.
        .onChange(of: model.totalCount) { Task { await load() } }
        .sheet(isPresented: $editing, onDismiss: { Task { await load() } }) {
            if let link { SharedLinkEditor(link: link) }
        }
        .sheet(isPresented: $adding) {
            PhotoPicker(title: tr("Add Photos to “{name}”", ["name": link?.title ?? ""], comment: "The title of the picker that adds photos to a shared link or an album. {name} is its name."), present: Set(link?.assets.map(\.id) ?? [])) { ids in
                try await session.client.changeSharedLinkAssets(id, assetIDs: ids, adding: true)
                session.services.linkPreviews.forget(id)
                await load()
                await model.reload()
                await session.sharing.reload()
            }
        }
        .confirmationDialog(tr("Delete Link?", comment: "On a shared link's page: the question before deleting the link."), isPresented: $deleting, titleVisibility: .visible) {
            Button(tr("Delete Link", comment: "The button that deletes a shared link, in the question before."), role: .destructive) { deleteLink() }
        } message: { Text(tr("Anyone with the link loses access to its photos. They stay in your library.", comment: "On a shared link's page: under the question before deleting the link.")) }
        .alert(tr("Link Error", comment: "On a shared link's page: the title of a message when something failed."), isPresented: Binding(get: { link != nil && error != nil }, set: { if !$0 { error = nil } })) {
            Button(tr("OK", comment: "A button that closes a message once it is read.")) { error = nil }
        } message: { Text(error ?? "") }
    }

    private func header(_ link: SharedLink) -> some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                Text(link.title).font(.largeTitle.bold()).lineLimit(2).textSelection(.enabled)
                HStack(spacing: 6) {
                    Text(tr(one: "{count} photo", other: "{count} photos", count: link.assets.count, comment: "On a shared link's page: how many photos the link shares."))
                    Text(verbatim: "·")
                    if link.isExpired {
                        Text(tr("Expired", comment: "On a shared link's card or page: the link no longer works.")).foregroundStyle(.red)
                    } else if let date = link.expiresAt.flatMap(ImmichDate.parse) {
                        Text(tr("Works until {date}", ["date": date.formatted(date: .long, time: .omitted)], comment: "On a shared link's page: the day the link stops working."))
                    } else {
                        Text(tr("Never expires", comment: "On a shared link's page: the link has no end date."))
                    }
                }
                Text(visitorsMay(link))
                // A row of the link's status and actions under its details, as an album's (DESIGN.md, "The apps'
                // interfaces"): how far it reaches, named, opens its settings; then using it, apart from changing it.
                HStack(spacing: 4) {
                    Button { editing = true } label: { SharingReachLabel(reach: .link(link)) }
                        .help(tr("Edit Link…", comment: "A menu item or tooltip that opens the sheet to edit a shared link."))
                    Divider().frame(height: 18).padding(.horizontal, 8)
                    Button { Task { await copy(link) } } label: { Label(tr("Copy Link", comment: "A button or menu item that copies a web address to the clipboard."), systemImage: "doc.on.doc") }
                    Button { Task { await open(link) } } label: { Label(tr("Open Link", comment: "On a shared link's card or page: a button that opens the link's web page in the browser."), systemImage: "safari") }
                        .help(tr("Open the link's web page", comment: "On a shared link's card: the tooltip of Open Link."))
                    Divider().frame(height: 18).padding(.horizontal, 8)
                    Button { adding = true } label: { Label(tr("Add Photos", comment: "On a shared link's page: a toolbar button that adds photos to the link."), systemImage: "photo.badge.plus") }
                    Button { editing = true } label: { Label(tr("Edit", comment: "A button or menu item that starts editing the item it belongs to."), systemImage: "pencil") }
                }
                .buttonStyle(.headerStatus)
                .padding(.leading, -8)
                .padding(.top, 4)
            }
            .font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 12)
    }

    /// What matters less on this page, in the top bar's Link menu (DESIGN.md, "The toolbar's places").
    private func linkMenu(_ link: SharedLink) -> some View {
        Menu {
            Button(tr("Delete Link…", comment: "A menu item that deletes a shared link, after asking."), role: .destructive) { deleting = true }
        } label: { Label(tr("Link", comment: "On a shared link's page: the toolbar menu of what can be done to the link; also its tooltip."), systemImage: "link") }
        .menuIndicator(.hidden)
        .help(tr("Link", comment: "On a shared link's page: the toolbar menu of what can be done to the link; also its tooltip."))
    }

    /// What visitors may do besides looking, in one line.
    private func visitorsMay(_ link: SharedLink) -> String {
        var abilities: [String] = []
        if link.showMetadata { abilities.append(tr("see each photo's details", comment: "On a shared link's page: one thing visitors may do, in a list after Visitors may. Lower case.")) }
        if link.allowDownload { abilities.append(tr("download", context: "ability", comment: "On a shared link's page: one thing visitors may do, in a list after Visitors may. Lower case.")) }
        if link.allowUpload { abilities.append(tr("add photos", comment: "On a shared link's page: one thing visitors may do, in a list after Visitors may. Lower case.")) }
        guard !abilities.isEmpty else { return tr("Visitors may only look", comment: "On a shared link's page: what visitors may do, when they may only see the photos.") }
        return tr("Visitors may {abilities}", ["abilities": abilities.formatted(.list(type: .and))], comment: "On a shared link's page: what visitors may do. {abilities} is a list, as see each photo's details and download.")
    }

    private func load() async {
        do {
            link = try await session.client.sharedLink(id)
            error = nil
        } catch {
            session.handle(error)
            self.error = error.localizedDescription
        }
    }

    private func copy(_ link: SharedLink) async {
        do { SharingClipboard.copy(try await session.client.sharingPublicURL(link)) }
        catch { self.error = error.localizedDescription }
    }

    private func open(_ link: SharedLink) async {
        do { openURL(try await session.client.sharingPublicURL(link)) }
        catch { self.error = error.localizedDescription }
    }

    private func deleteLink() {
        Task {
            do {
                try await session.client.deleteSharedLink(id)
                deleted = true
                await session.sharing.reload()
                dismiss()
            } catch {
                session.handle(error)
                self.error = error.localizedDescription
            }
        }
    }
}
