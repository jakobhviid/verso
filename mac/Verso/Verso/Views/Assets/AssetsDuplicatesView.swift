import SwiftUI

struct AssetsDuplicatesView: View {
    @Environment(LibrarySession.self) private var session
    @State private var groups: [AssetsDuplicate] = []
    @State private var keep: [String: Set<String>] = [:]
    @State private var loading = true
    @State private var busy = false
    @State private var error: String?
    @State private var pending: AssetsDuplicate?
    @State private var dismissGroup = false
    @AppStorage("duplicates.sortBy") private var sortBy = DuplicatesSortBy.server
    var body: some View {
        Group {
            if loading { ProgressView() }
            else if groups.isEmpty {
                ContentUnavailableView(error ?? tr("No Duplicates", comment: "On the Duplicates page (photos Immich found to be duplicates), when there are none."), systemImage: "square.on.square")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 28) {
                        ForEach(sortBy.sorted(groups)) { group in
                            VStack(alignment: .leading) {
                                Text(tr(one: "{count} similar item", other: "{count} similar items", count: group.assets.count, comment: "On the Duplicates page (photos Immich found to be duplicates): the heading of a group of duplicates, and how many it has.")).font(.headline)
                                ScrollView(.horizontal) {
                                    HStack(alignment: .top, spacing: 16) {
                                        ForEach(group.assets) { asset in
                                            VStack(alignment: .leading, spacing: 8) {
                                                AssetsPreview(asset: asset, clickToPlay: true).id(asset.id).frame(width: 280, height: 240)
                                                Text(asset.originalFileName).lineLimit(1)
                                                Text(asset.exifInfo?.fileSizeInByte.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? tr("Size unavailable", comment: "On the Duplicates page (photos Immich found to be duplicates): under a photo whose file size the server does not say."))
                                                    .foregroundStyle(.secondary)
                                                Toggle(tr("Keep", comment: "On the Duplicates page (photos Immich found to be duplicates): a checkbox under a photo of a group: keep this one."), isOn: Binding(get: { keep[group.id, default: []].contains(asset.id) }, set: { value in
                                                    if value { keep[group.id, default: []].insert(asset.id) }
                                                    else { keep[group.id, default: []].remove(asset.id) }
                                                }))
                                            }.frame(width: 280)
                                        }
                                    }
                                }
                                HStack {
                                    Button(session.features.trash ? tr("Keep Selected, Trash Others…", comment: "On the Duplicates page (photos Immich found to be duplicates): a button that keeps the photos checked and moves the others to Recently Deleted, after asking.") : tr("Keep Selected, Delete Others…", comment: "On the Duplicates page (photos Immich found to be duplicates): a button that keeps the photos checked and deletes the others for good, after asking.")) { dismissGroup = false; pending = group }
                                        .disabled(keep[group.id, default: []].isEmpty || keep[group.id]?.count == group.assets.count)
                                    Button(tr("Dismiss Group…", comment: "On the Duplicates page (photos Immich found to be duplicates): a button that tells Immich the group is not duplicates, after asking.")) { dismissGroup = true; pending = group }
                                }
                            }
                            Divider()
                        }
                    }.padding(24)
                }
            }
        }
        .navigationTitle(tr("Duplicates", comment: "The name of the page of photos Immich found to be duplicates, in the sidebar and as the window's title."))
        .disabled(busy)
        .pageToolbar("duplicates") {
            ToolbarItem(id: "viewOptions") {
                Menu {
                    Picker(tr("Sort By", comment: "The label of a menu that chooses the order of a list."), selection: $sortBy.animation(.smooth(duration: 0.35))) {
                        ForEach(DuplicatesSortBy.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label(tr("View Options", comment: "The toolbar menu of a photo grid's choices: what shows, the order, month headings and the date scroller; also its tooltip."), systemImage: "line.3.horizontal.decrease")
                }
                .menuIndicator(.hidden)
                .help(tr("View Options", comment: "The toolbar menu of a photo grid's choices: what shows, the order, month headings and the date scroller; also its tooltip."))
            }
            ToolbarItem(id: "reload") { Button(tr("Reload", comment: "On the Duplicates page (photos Immich found to be duplicates): a toolbar button that asks the server for the duplicates again."), systemImage: "arrow.clockwise") { Task { await load() } } }
        }
        .task { await load() }
        .confirmationDialog(dismissGroup ? tr("Dismiss this duplicate group?", comment: "On the Duplicates page (photos Immich found to be duplicates): the question before telling Immich a group is not duplicates.") : (session.features.trash ? tr("Move unselected items to Recently Deleted?", comment: "On the Duplicates page (photos Immich found to be duplicates): the question before moving the photos not checked to Recently Deleted.") : tr("Permanently delete unselected items?", comment: "On the Duplicates page (photos Immich found to be duplicates): the question before deleting the photos not checked for good.")),
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible) {
            if let group = pending {
                Button(dismissGroup ? tr("Dismiss Group", comment: "On the Duplicates page (photos Immich found to be duplicates): the button that tells Immich a group is not duplicates, in the question before.") : (session.features.trash ? tr("Trash Others", comment: "On the Duplicates page (photos Immich found to be duplicates): the button that moves the photos not checked to Recently Deleted, in the question before.") : tr("Delete Permanently", comment: "The button in the question before deleting photos for good (from Recently Deleted or the Locked Folder).")), role: dismissGroup ? nil : .destructive) {
                    let dismissing = dismissGroup
                    busy = true
                    Task {
                        defer { busy = false }
                        do {
                            if dismissing { try await session.client.assetsDismissDuplicate(group.id) }
                            else { try await session.client.assetsResolveDuplicate(group, keep: keep[group.id, default: []]) }
                            session.invalidateGrids()
                            await session.reloadAlbums()
                            // The resolved group closes up, as a deleted photo does.
                            withAnimation(.smooth(duration: 0.35)) { groups.removeAll { $0.id == group.id } }
                            keep[group.id] = nil
                        } catch { session.handle(error); self.error = error.localizedDescription }
                    }
                }
            }
        } message: { Text(dismissGroup ? tr("All items remain in your library and will no longer be suggested as this duplicate group.", comment: "On the Duplicates page (photos Immich found to be duplicates): under the question before dismissing a group.") : (session.features.trash ? tr("Selected items stay in your library. The other items are moved to Recently Deleted.", comment: "On the Duplicates page (photos Immich found to be duplicates): under the question before moving the photos not checked to Recently Deleted.") : tr("Selected items stay in your library. The other items are permanently deleted. This cannot be undone.", comment: "On the Duplicates page (photos Immich found to be duplicates): under the question before deleting the photos not checked for good."))) }
        .alert(tr("Duplicates", context: "title", comment: "On the Duplicates page (photos Immich found to be duplicates): the title of a message when something failed."), isPresented: Binding(get: { error != nil && !groups.isEmpty }, set: { if !$0 { error = nil } })) {
            Button(tr("OK", comment: "A button that closes a message once it is read.")) { error = nil }
        } message: { Text(error ?? "") }
    }
    private func load() async {
        error = nil
        defer { loading = false }
        do {
            groups = try await session.client.assetsDuplicates()
            for group in groups where keep[group.id] == nil { keep[group.id] = group.keptAtFirst }
        } catch ImmichError.http(404, _) { error = tr("Duplicates are unavailable on this server.", comment: "On the Duplicates page (photos Immich found to be duplicates), when the server's version has no duplicates.") }
        catch { session.handle(error); self.error = error.localizedDescription }
    }
}
