// Sharing an album, one way in, as on the Mac and Linux: one sheet with the people it is shared with and their roles,
// Add People from the server's users, and its links with how far each reaches and until when, to copy, share, change
// or delete, and Create Link. Only the album's owner changes who may see it.

import SwiftUI

struct AlbumSharingSheet: View {
    let session: LibrarySession
    let albumID: String

    @Environment(\.dismiss) private var dismiss
    @State private var album: AlbumDetails?
    @State private var users: [User] = []
    /// The server lists no users to share with, such as when sharing is off for the account.
    @State private var usersUnavailable = false
    @State private var busy = false
    @State private var error: String?
    @State private var creatingLink = false
    @State private var editingLink: SharedLink?
    @State private var deletingLink: SharedLink?
    @State private var copied = false

    private var isOwner: Bool { album?.isOwner(session.user?.id) == true }
    private var links: [SharedLink] { session.sharing.links.filter { $0.album?.id == albumID } }
    private var members: [AlbumMember] { (album?.albumUsers ?? []).filter { $0.role != "owner" } }
    private var candidates: [User] {
        users.filter { user in user.id != album?.albumOwner?.id && !members.contains { $0.id == user.id } }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let album {
                    form(album)
                } else if let error {
                    ContentUnavailableView {
                        Label(tr("Couldn't Load the Album",
                                 comment: "The title of the sheet that shares an album when the album could not be read; the error is under it."),
                              systemImage: "rectangle.stack.badge.minus")
                    } description: {
                        Text(error)
                    } actions: {
                        Button(tr("Try Again",
                                  comment: "A button that tries again what just failed.")) { Task { await load() } }
                    }
                } else {
                    ProgressView()
                }
            }
            .navigationTitle(tr("Share Album",
                                comment: "The title of the sheet, and a menu item opening it, that shares an album with people on the server and by links."))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done",
                              comment: "A button that closes a sheet or ends editing, keeping what was done.")) { dismiss() }
                }
                if busy {
                    ToolbarItem(placement: .topBarLeading) { ProgressView() }
                }
            }
            .alert(tr("Sharing Failed",
                      comment: "The title of an alert that shows what went wrong sharing an album or changing a shared link."), isPresented: errorShown) {
                Button(tr("OK", comment: "A button that closes a message after it has been read.")) { error = nil }
            } message: {
                Text(error ?? "")
            }
            .confirmationDialog(tr("Delete Link?",
                                   comment: "The question asked before a shared link is deleted."), isPresented: deletingShown, titleVisibility: .visible,
                                presenting: deletingLink) { link in
                Button(tr("Delete Link",
                          comment: "A button or menu item, and the button that confirms it, that deletes a shared link, so it no longer opens."), role: .destructive) {
                    change { try await session.client.deleteSharedLink(link.id) }
                }
            } message: { _ in
                Text(tr("Anyone with the link loses access to the album.",
                        comment: "The message of the question asked before an album's shared link is deleted."))
            }
            .sheet(isPresented: $creatingLink, onDismiss: { Task { await session.sharing.reload() } }) {
                SharedLinkForm(session: session, albumID: albumID)
            }
            .sheet(item: $editingLink, onDismiss: { Task { await session.sharing.reload() } }) { link in
                SharedLinkForm(session: session, link: link)
            }
            .sensoryFeedback(.success, trigger: copied)
        }
        .task {
            await load()
            await SharedLinkAddresses.shared.read(session.client)
        }
    }

    private var errorShown: Binding<Bool> {
        Binding(get: { album != nil && error != nil }, set: { shown in if !shown { error = nil } })
    }

    private var deletingShown: Binding<Bool> {
        Binding(get: { deletingLink != nil }, set: { shown in if !shown { deletingLink = nil } })
    }

    private func form(_ album: AlbumDetails) -> some View {
        Form {
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(album.albumName).font(.headline)
                        Text(SharingReach.album(people: members.count, links: links).title)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    AlbumsShareReachIcon(reach: .album(people: members.count, links: links))
                        .foregroundStyle(.tint)
                }
            }
            peopleSection(album)
            linksSection
        }
        .disabled(busy)
        .refreshable { await load() }
    }

    // MARK: People

    @ViewBuilder private func peopleSection(_ album: AlbumDetails) -> some View {
        Section {
            if let owner = album.albumOwner {
                personRow(owner) {
                    Text(tr("Owner",
                            comment: "Beside the album's owner in the list of whom a shared album is shared with."))
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(members) { member in
                personRow(member.user) {
                    if isOwner {
                        Picker(tr("Role",
                                  comment: "The name of the choice of a person's role in a shared album: Viewer or Editor."), selection: roleBinding(member)) {
                            Text(tr("Viewer",
                                    comment: "The role of a person an album is shared with who may see it but not add to it.")).tag("viewer")
                            Text(tr("Editor",
                                    comment: "The role of a person an album is shared with who may also add their photos to it.")).tag("editor")
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                    } else {
                        Text(member.role == "editor" ? tr("Editor",
                                                          comment: "The role of a person an album is shared with who may also add their photos to it.")
                             : tr("Viewer",
                                  comment: "The role of a person an album is shared with who may see it but not add to it."))
                            .foregroundStyle(.secondary)
                    }
                }
                .swipeActions {
                    if isOwner {
                        Button(tr("Remove",
                                  comment: "A button or menu item that takes the chosen item out of where it is (an album, a list), without deleting it from the library."), role: .destructive) {
                            change { try await session.client.removeAlbumUser(albumID, userID: member.id) }
                        }
                    }
                }
                .contextMenu {
                    if isOwner {
                        Button(tr("Stop Sharing with {name}", ["name": member.user.name],
                                  comment: "A menu item on a person in a shared album's list that takes them out of it. {name} is the person's name, as Anna."),
                               systemImage: "person.crop.circle.badge.minus", role: .destructive) {
                            change { try await session.client.removeAlbumUser(albumID, userID: member.id) }
                        }
                    }
                }
            }
            if isOwner && !usersUnavailable {
                NavigationLink {
                    AlbumAddPeopleView(session: session, candidates: candidates) { chosen, role in
                        for user in chosen {
                            try await session.client.addAlbumUser(albumID, userID: user.id, role: role)
                        }
                        await reloadAfterChange()
                    }
                } label: {
                    Label(tr("Add People",
                             comment: "A row of the sheet sharing an album, and the title of the page it opens, that chooses people on the server to share it with."),
                          systemImage: "person.badge.plus")
                }
                .disabled(candidates.isEmpty)
            }
        } header: {
            Text(tr("People", context: "shared with",
                    comment: "The header of the list of the people an album is shared with, in the sheet that shares it."))
        } footer: {
            if isOwner {
                Text(tr("Viewers see the album in Immich and Verso. Editors can also add their photos to it.",
                        comment: "The footer under the people an album is shared with, saying what the roles Viewer and Editor allow."))
            }
        }
    }

    private func personRow<Trailing: View>(_ user: User, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 12) {
            AlbumsMemberAvatar(user: user, client: session.client, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(user.name)
                Text(user.email)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            trailing()
        }
    }

    private func roleBinding(_ member: AlbumMember) -> Binding<String> {
        Binding {
            member.role
        } set: { role in
            guard role != member.role else { return }
            change { try await session.client.updateAlbumUser(albumID, userID: member.id, role: role) }
        }
    }

    // MARK: Links

    @ViewBuilder private var linksSection: some View {
        Section {
            if links.isEmpty {
                Text(noLinks)
                    .foregroundStyle(.secondary)
            }
            ForEach(links) { link in
                linkRow(link)
            }
            if isOwner && session.sharing.linksAvailable {
                Button(tr("Create Link",
                          comment: "A button in the sheet sharing an album that makes a new shared link to it."),
                       systemImage: "link.badge.plus") { creatingLink = true }
            }
        } header: {
            Text(tr("Links",
                    comment: "The header of the list of an album's shared links, in the sheet that shares it."))
        }
    }

    private var noLinks: String {
        isOwner
            ? tr("No links yet. A link lets anyone who has it see the album.",
                 comment: "In the sheet sharing an album, where its links are listed, when its owner has made none.")
            : tr("You have no links to this album.",
                 comment: "In the sheet sharing an album another shares with you, where links are listed, when you have made none.")
    }

    private func linkRow(_ link: SharedLink) -> some View {
        let address = SharedLinkAddresses.shared.url(link, client: session.client)
        let expired = link.isExpired
        return HStack(spacing: 12) {
            Button { editingLink = link } label: {
                HStack(spacing: 12) {
                    AlbumsShareReachIcon(reach: .link(link))
                        .foregroundStyle(.tint)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(linkName(link))
                            .foregroundStyle(.primary)
                        Text(SharedLinkWords.expiry(link))
                            .font(.footnote)
                            .foregroundStyle(expired ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(tr("Edits the link",
                                  comment: "VoiceOver's hint for a shared link's card or row: it opens its settings."))
            Button {
                copy(link)
            } label: {
                Label(tr("Copy Link",
                         comment: "A button or menu item that copies a shared link's address."), systemImage: "doc.on.doc")
            }
            .labelStyle(.iconOnly)
            if let address {
                ShareLink(item: address) {
                    Label(tr("Share Link",
                             comment: "A button or menu item that opens the system's share sheet for a shared link's address."), systemImage: "square.and.arrow.up")
                }
                .labelStyle(.iconOnly)
            }
        }
        .buttonStyle(.borderless)
        .swipeActions {
            Button(tr("Delete",
                      comment: "A button or menu item that deletes the chosen item or photos; it may ask first."), systemImage: "trash", role: .destructive) { deletingLink = link }
            Button(tr("Edit",
                      comment: "A button or menu item that starts editing the item it is on."), systemImage: "pencil") { editingLink = link }
        }
        .contextMenu {
            Button(tr("Copy Link",
                      comment: "A button or menu item that copies a shared link's address."), systemImage: "doc.on.doc") { copy(link) }
            if let address {
                ShareLink(item: address) { Label(tr("Share Link",
                                                    comment: "A button or menu item that opens the system's share sheet for a shared link's address."), systemImage: "square.and.arrow.up") }
            }
            Button(tr("Edit Link",
                      comment: "A button or menu item that opens a shared link's settings: its password, expiry and what visitors may do."), systemImage: "pencil") { editingLink = link }
            Divider()
            Button(tr("Delete Link",
                      comment: "A button or menu item, and the button that confirms it, that deletes a shared link, so it no longer opens."), systemImage: "trash", role: .destructive) { deletingLink = link }
        }
    }

    /// A link to the album is named by its description, or by how far it reaches.
    private func linkName(_ link: SharedLink) -> String {
        if let description = link.description, !description.isEmpty { return description }
        return link.hasPassword
            ? tr("Link with a password",
                 comment: "The name of a shared link without a description, when it has a password.")
            : tr("Public link",
                 comment: "The name of an album's shared link without a description, when it has no password.")
    }

    private func copy(_ link: SharedLink) {
        Task {
            do {
                SharedLinkAddresses.copy(try await SharedLinkAddresses.shared.address(link, client: session.client))
                copied.toggle()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    // MARK: Loading and changing

    private func load() async {
        do {
            let details = try await session.client.albumDetails(albumID)
            album = details
            session.albumActions.details[albumID] = details
            error = nil
        } catch {
            session.handle(error)
            self.error = error.localizedDescription
            return
        }
        if session.sharing.links.isEmpty { await session.sharing.reload() }
        guard isOwner, users.isEmpty, !usersUnavailable else { return }
        do {
            users = try await session.client.albumUsers()
        } catch ImmichError.http(404, _) {
            usersUnavailable = true
        } catch {
            session.handle(error)
        }
    }

    private func change(_ action: @escaping () async throws -> Void) {
        busy = true
        Task {
            defer { busy = false }
            do {
                try await action()
                await reloadAfterChange()
            } catch {
                session.handle(error)
                self.error = error.localizedDescription
            }
        }
    }

    /// After a change: the album's people, the links, and the albums' list with its sharing.
    private func reloadAfterChange() async {
        if let details = try? await session.client.albumDetails(albumID) {
            album = details
            session.albumActions.details[albumID] = details
        }
        await session.sharing.reload()
        await session.reloadAlbums()
    }
}

/// Choosing people from the server's users to share the album with, and the role they get.
private struct AlbumAddPeopleView: View {
    let session: LibrarySession
    let candidates: [User]
    let add: ([User], String) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Set<String> = []
    @State private var role = "viewer"
    @State private var query = ""
    @State private var busy = false
    @State private var error: String?

    private var shown: [User] {
        guard !query.isEmpty else { return candidates }
        return candidates.filter { $0.name.localizedStandardContains(query) || $0.email.localizedStandardContains(query) }
    }

    var body: some View {
        List {
            Section {
                Picker(tr("Role",
                          comment: "The name of the choice of a person's role in a shared album: Viewer or Editor."), selection: $role) {
                    Text(tr("Viewer",
                            comment: "The role of a person an album is shared with who may see it but not add to it.")).tag("viewer")
                    Text(tr("Editor",
                            comment: "The role of a person an album is shared with who may also add their photos to it.")).tag("editor")
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } footer: {
                Text(role == "editor"
                     ? tr("Editors can see the album and add their photos to it.",
                          comment: "Under the choice of role on Add People, when Editor is chosen.")
                     : tr("Viewers can see the album.",
                          comment: "Under the choice of role on Add People, when Viewer is chosen."))
            }
            Section {
                ForEach(shown) { user in
                    Button { toggle(user) } label: {
                        HStack(spacing: 12) {
                            AlbumsMemberAvatar(user: user, client: session.client, size: 36)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(user.name).foregroundStyle(.primary)
                                Text(user.email).font(.footnote).foregroundStyle(.secondary)
                            }
                            .lineLimit(1)
                            Spacer(minLength: 8)
                            if chosen.contains(user.id) {
                                Image(systemName: "checkmark")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.tint)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosen.contains(user.id) ? .isSelected : [])
                }
            }
        }
        .overlay {
            if candidates.isEmpty {
                ContentUnavailableView(tr("No One to Add",
                                          comment: "The title of Add People when everyone on the server already has the album."),
                                       systemImage: "person.2",
                                       description: Text(tr("Everyone on the server can already see the album.",
                                                            comment: "The message of Add People when everyone on the server already has the album.")))
            } else if shown.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .searchable(text: $query,
                    prompt: tr("Name or Email",
                               comment: "The placeholder of the search field on Add People, which finds people on the server."))
        .navigationTitle(tr("Add People",
                            comment: "A row of the sheet sharing an album, and the title of the page it opens, that chooses people on the server to share it with."))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if busy {
                    ProgressView()
                } else {
                    Button(tr("Add",
                              comment: "A button that adds what is chosen or typed.")) { Task { await addChosen() } }
                        .disabled(chosen.isEmpty)
                }
            }
        }
        .alert(tr("Couldn't Add People",
                  comment: "The title of an alert when the people chosen could not be added to a shared album."),
               isPresented: Binding(get: { error != nil }, set: { shown in if !shown { error = nil } })) {
            Button(tr("OK", comment: "A button that closes a message after it has been read.")) { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private func toggle(_ user: User) {
        if chosen.contains(user.id) { chosen.remove(user.id) } else { chosen.insert(user.id) }
    }

    private func addChosen() async {
        busy = true
        defer { busy = false }
        do {
            try await add(candidates.filter { chosen.contains($0.id) }, role)
            dismiss()
        } catch {
            session.handle(error)
            self.error = error.localizedDescription
        }
    }
}
