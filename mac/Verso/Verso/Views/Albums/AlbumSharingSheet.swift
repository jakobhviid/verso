import SwiftUI

/// Sharing an album, one way in, as on Linux (ARCHITECTURE.md, "Verso on the Mac"): one sheet with two pages. People
/// has each member with their picture and role, and for the owner Add People and Stop Sharing; Links has each of the
/// album's links with how far it reaches, until when and its password, Copy Link, Open Link, Edit and Delete, and for
/// the owner Create Link. It opens on Links, as on Linux, or on People from the + beside the album's people.
struct AlbumSharingSheet: View {
    enum Page: Hashable { case people, links }

    @Environment(LibrarySession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State var album: AlbumDetails
    @State var page: Page
    @State private var users: [User] = []
    @State private var selectedUser = ""
    @State private var role = "viewer"
    @State private var busy = false
    @State private var error: String?
    @State private var unavailable = false
    @State private var editingLink: SharedLink?
    @State private var creatingLink = false
    @State private var deletingLink: SharedLink?

    /// Opens on Links, unless `page` says.
    init(album: AlbumDetails, page: Page? = nil) {
        _album = State(initialValue: album)
        _page = State(initialValue: page ?? .links)
    }

    private var owner: Bool { album.isOwner(session.user?.id) }
    private var candidates: [User] {
        users.filter { user in user.id != album.albumOwner?.id && album.albumUsers?.contains(where: { $0.id == user.id }) != true }
    }
    private var links: [SharedLink] { session.sharing.links.filter { $0.album?.id == album.id } }
    private var reach: SharingReach {
        SharingReach.album(people: (album.albumUsers ?? []).filter { $0.role != "owner" }.count, links: links)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr("Share “{name}”", ["name": album.albumName], comment: "The title of the sheet that shares an album with people on the server and by links; {name} is the album's name."))
                    .font(.title2.bold()).lineLimit(1)
                Spacer()
                SharingReachLabel(reach: reach).font(.callout).foregroundStyle(.secondary)
            }
            Picker(tr("Page", comment: "The hidden name of the switch between the People and Links pages of an album's Share sheet, read by VoiceOver."), selection: $page) {
                Text(tr("People", context: "noun", comment: "A tab of an album's Share sheet: the accounts on the server the album is shared with."))
                    .tag(Page.people)
                Text(tr("Links", comment: "A tab of an album's Share sheet: the shared links to the album (Immich's Shared Links)."))
                    .tag(Page.links)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 260)
            .frame(maxWidth: .infinity)
            switch page {
            case .people: peoplePage
            case .links: linksPage
            }
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                if busy { ProgressView().controlSize(.small) }
                Spacer()
                Button(tr("Done", comment: "A button that closes a sheet or ends editing, keeping what was done.")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 580).disabled(busy)
        .task {
            guard owner else { return }
            do { users = try await session.client.albumUsers() }
            catch {
                if case ImmichError.http(404, _) = error { unavailable = true }
                session.handle(error); self.error = error.localizedDescription
            }
        }
        .sheet(item: $editingLink, onDismiss: { Task { await session.sharing.reload() } }) { link in
            SharedLinkEditor(link: link)
        }
        .sheet(isPresented: $creatingLink, onDismiss: { Task { await session.sharing.reload() } }) {
            SharedLinkEditor(albumID: album.id)
        }
        .confirmationDialog(tr("Delete Link?", comment: "The title of the confirmation that asks before deleting a shared link to an album."),
                            isPresented: Binding(get: { deletingLink != nil }, set: { if !$0 { deletingLink = nil } }),
                            titleVisibility: .visible) {
            Button(tr("Delete Link", comment: "The button in the confirmation that deletes a shared link."), role: .destructive) {
                guard let link = deletingLink else { return }
                mutate { try await session.client.deleteSharedLink(link.id) }
            }
        } message: { Text(tr("Anyone with the link loses access to the album.", comment: "The message of the confirmation that asks before deleting a shared link to an album.")) }
    }

    // MARK: People

    private var peoplePage: some View {
        VStack(alignment: .leading, spacing: 12) {
            List {
                if let owner = album.albumOwner {
                    HStack {
                        UserAvatar(user: owner, size: 28)
                        VStack(alignment: .leading) { Text(owner.name); Text(owner.email).font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Text(tr("Owner", comment: "Beside the album's owner in the People page of an album's Share sheet: their role in the album."))
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach((album.albumUsers ?? []).filter { $0.role != "owner" }) { member in
                    HStack {
                        UserAvatar(user: member.user, size: 28)
                        VStack(alignment: .leading) { Text(member.user.name); Text(member.user.email).font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        if owner {
                            Picker(Self.roleLabel, selection: Binding(get: { member.role }, set: { role in
                                mutate { try await session.client.updateAlbumUser(album.id, userID: member.id, role: role) }
                            })) {
                                Text(Self.roleName("viewer")).tag("viewer")
                                Text(Self.roleName("editor")).tag("editor")
                            }.labelsHidden().frame(width: 105)
                            Button(tr("Stop Sharing", comment: "The button beside a person in an album's Share sheet that stops sharing the album with them."), role: .destructive) {
                                mutate { try await session.client.removeAlbumUser(album.id, userID: member.id) }
                            }
                        } else { Text(Self.roleName(member.role)).foregroundStyle(.secondary) }
                    }
                }
            }
            .frame(height: 220)
            if owner && !unavailable {
                HStack {
                    Picker(tr("Add People", comment: "The label of the menu in an album's Share sheet that chooses an account on the server to share the album with."), selection: $selectedUser) {
                        Text(tr("Choose Someone", comment: "The first choice of the Add People menu in an album's Share sheet, before an account is chosen."))
                            .tag("")
                        ForEach(candidates) { Text(verbatim: "\($0.name) (\($0.email))").tag($0.id) }
                    }
                    Picker(Self.roleLabel, selection: $role) { Text(Self.roleName("viewer")).tag("viewer"); Text(Self.roleName("editor")).tag("editor") }
                        .labelsHidden().frame(width: 105)
                    Button(tr("Add", comment: "A button that adds what was typed or chosen.")) {
                        mutate {
                            try await session.client.addAlbumUser(album.id, userID: selectedUser, role: role)
                            selectedUser = ""
                        }
                    }.disabled(selectedUser.isEmpty)
                }
            }
        }
    }

    // MARK: Links

    private var linksPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            List {
                if links.isEmpty {
                    Text(owner
                         ? tr("No links yet. Create one to share the album with anyone who has it.", comment: "Shown in the Links page of an album's Share sheet, for the album's owner, when the album has no shared links.")
                         : tr("You have no links to this album.", comment: "Shown in the Links page of an album's Share sheet, for someone the album is shared with, when they made no shared links to it."))
                        .foregroundStyle(.secondary)
                }
                ForEach(links) { link in
                    HStack(spacing: 10) {
                        SharingReachIcon(reach: .link(link)).frame(width: 22).foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(link.description.flatMap { $0.isEmpty ? nil : $0 } ?? (link.hasPassword
                                ? tr("Link with a password", comment: "The name of a shared link that has no description of its own and needs a password to open.")
                                : tr("Public link", comment: "The name of a shared link that has no description of its own and opens for anyone who has it.")))
                            Group {
                                if link.isExpired { Text(tr("Expired", comment: "Under a shared link: it has expired and no longer opens.")).foregroundStyle(.red) }
                                else if let date = link.expiresAt.flatMap(ImmichDate.parse) {
                                    Text(tr("Works until {date}", ["date": date.formatted(date: .abbreviated, time: .omitted)],
                                            comment: "Under a shared link: the last day it opens; {date} is that day."))
                                }
                                else { Text(tr("Never expires", comment: "Under a shared link: it has no expiry date.")) }
                            }
                            .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { Task { await copy(link) } } label: { Image(systemName: "doc.on.doc") }
                            .help(tr("Copy Link", comment: "A button or menu item that copies a web address to the clipboard."))
                        Button { Task { await open(link) } } label: { Image(systemName: "safari") }
                            .help(tr("Open Link", comment: "The tooltip of the button that opens a shared link in the web browser."))
                        Button { editingLink = link } label: { Image(systemName: "pencil") }
                            .help(tr("Edit Link…", comment: "The tooltip of the button that opens a sheet to change a shared link's description, expiry and password."))
                        Button(role: .destructive) { deletingLink = link } label: { Image(systemName: "trash") }
                            .help(tr("Delete Link…", comment: "The tooltip of the button that asks, then deletes a shared link."))
                    }
                    .buttonStyle(.borderless)
                    .padding(.vertical, 2)
                }
            }
            .frame(height: 220)
            if owner && session.sharing.linksAvailable {
                Button { creatingLink = true } label: {
                    Label(tr("Create Link…", comment: "The button in an album's Share sheet that opens a sheet to make a new shared link to the album."), systemImage: "plus")
                }
            }
        }
    }

    /// The hidden name of a menu of roles, read by VoiceOver.
    private static var roleLabel: String {
        tr("Role", comment: "The hidden name of the menu that chooses whether a person may only view a shared album or also add to it.")
    }

    /// An album member's role by its name in Immich: viewer or editor.
    private static func roleName(_ role: String) -> String {
        switch role {
        case "viewer": tr("Viewer", comment: "A role in a shared album: the person may see its photos but not add or remove any.")
        case "editor": tr("Editor", comment: "A role in a shared album: the person may also add photos to it.")
        default: role.capitalized // Untranslated: a role Immich added after this version, by its name on the server.
        }
    }

    private func copy(_ link: SharedLink) async {
        do { SharingClipboard.copy(try await session.client.sharingPublicURL(link)) }
        catch { self.error = error.localizedDescription }
    }

    private func open(_ link: SharedLink) async {
        do { NSWorkspace.shared.open(try await session.client.sharingPublicURL(link)) }
        catch { self.error = error.localizedDescription }
    }

    private func mutate(_ action: @escaping () async throws -> Void) {
        busy = true
        Task {
            defer { busy = false }
            do {
                try await action()
                album = try await session.client.albumDetails(album.id)
                await session.sharing.reload()
                await session.reloadAlbums()
                error = nil
            } catch { session.handle(error); self.error = error.localizedDescription }
        }
    }
}
