import SwiftUI

struct PartnersView: View {
    @Environment(LibrarySession.self) private var session
    @State private var users: [User] = []
    @State private var picking = false
    @State private var removing: SharingPartner?

    var body: some View {
        let sharing = session.sharing
        List {
            Section {
                Text(tr("Partner sharing gives another user access to your library and its metadata, including locations. Sharing is one-way.", comment: "On the Partner Sharing page (Immich's Partner Sharing: a whole library shared with another account): at the top.")).foregroundStyle(.secondary)
            }
            Section(tr("Shared with Me", comment: "On the Partner Sharing page (Immich's Partner Sharing: a whole library shared with another account): the heading of the accounts that share their library with this one.")) {
                if sharing.receivedPartners.isEmpty { Text(tr("No partners are sharing with you.", comment: "On the Partner Sharing page (Immich's Partner Sharing: a whole library shared with another account): when no one shares with the account.")).foregroundStyle(.secondary) }
                ForEach(sharing.receivedPartners) { partner in
                    HStack {
                        NavigationLink(partner.name, value: GridRoute(source: .partner(partner.id), title: partner.name))
                        Toggle(tr("Show in timeline", comment: "On the Partner Sharing page (Immich's Partner Sharing: a whole library shared with another account): a switch that shows a partner's photos among the library's own."), isOn: Binding(get: {
                            session.sharing.receivedPartners.first { $0.id == partner.id }?.inTimeline ?? false
                        }, set: { value in
                            Task {
                                await sharing.perform { try await session.client.updateSharingPartner(partner.id, inTimeline: value) }
                                session.invalidateGrids()
                            }
                        })).disabled(sharing.busy)
                    }
                }
            }
            Section(tr("Sharing My Library With", comment: "On the Partner Sharing page (Immich's Partner Sharing: a whole library shared with another account): the heading of the accounts this one shares its library with.")) {
                if sharing.outgoingPartners.isEmpty { Text(tr("You aren't sharing your library with anyone.", comment: "On the Partner Sharing page (Immich's Partner Sharing: a whole library shared with another account): when the account shares with no one.")).foregroundStyle(.secondary) }
                ForEach(sharing.outgoingPartners) { partner in
                    HStack {
                        VStack(alignment: .leading) { Text(partner.name); Text(partner.email).font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Button(tr("Remove…", comment: "On the Partner Sharing page (Immich's Partner Sharing: a whole library shared with another account): a button that stops sharing the library with a partner, after asking."), role: .destructive) { removing = partner }.disabled(sharing.busy)
                    }
                }
            }
        }
        .navigationTitle(tr("Partner Sharing", comment: "The name of the page of the partners the library is shared with (Immich's Partner Sharing), in the sidebar and as the window's title."))
        .pageToolbar("partners") {
            ToolbarItem(id: "addPartner") {
                Button(tr("Add Partner…", comment: "On the Partner Sharing page (Immich's Partner Sharing: a whole library shared with another account): a toolbar button that shares the library with another account."), systemImage: "person.badge.plus") {
                    Task {
                        do { users = try await session.client.sharingUsers(); picking = true }
                        catch { sharing.error = error.localizedDescription }
                    }
                }.disabled(sharing.busy || !sharing.partnersAvailable)
            }
        }
        .sheet(isPresented: $picking) {
            VStack(alignment: .leading, spacing: 16) {
                Text(tr("Share Your Library", comment: "On the Partner Sharing page (Immich's Partner Sharing: a whole library shared with another account): the title of the sheet that chooses a partner.")).font(.title2.bold())
                Text(tr("The selected user will be able to view and download your photos and their metadata.", comment: "On the Partner Sharing page (Immich's Partner Sharing: a whole library shared with another account): under Share Your Library."))
                List(users.filter { user in user.id != session.user?.id && !sharing.outgoingPartners.contains { $0.id == user.id } }) { user in
                    Button {
                        Task {
                            if await sharing.perform({ try await session.client.addSharingPartner(user.id) }) { picking = false }
                        }
                    } label: { VStack(alignment: .leading) { Text(user.name); Text(user.email).font(.caption) } }
                    .disabled(sharing.busy)
                }
                Button(tr("Cancel", comment: "A button that closes a dialog or sheet without doing anything.")) { picking = false }.keyboardShortcut(.cancelAction)
            }.padding(24).frame(width: 440, height: 400).sharingError()
        }
        .confirmationDialog(tr("Stop sharing your library?", comment: "On the Partner Sharing page (Immich's Partner Sharing: a whole library shared with another account): the question before removing a partner."), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
            Button(tr("Remove Partner", comment: "On the Partner Sharing page (Immich's Partner Sharing: a whole library shared with another account): the button that stops sharing, in the question before."), role: .destructive) {
                if let partner = removing { Task { await sharing.perform { try await session.client.removeSharingPartner(partner.id) }; session.invalidateGrids() } }
            }
        }
        .sharingError()
        .task { await sharing.reload() }
    }
}
