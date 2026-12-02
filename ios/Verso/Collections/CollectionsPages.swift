// The pages Collections opens that no other area of the iOS app has: Tags, Folders (CollectionsFolders.swift) and
// Duplicates, as the Mac's Explore and Utilities have them, and the Locked Folder (CollectionsLockedFolderPage.swift).
// Each is a `Route` (`.collections`), and their photos open as `Route.photos` in AssetGridPage, which opens the viewer.

import SwiftUI

/// The pages of Collections' own that are not a grid of photos, as `Route.collections` pushes them.
enum CollectionsRoute: Hashable {
    case tags
    case folders
    /// A folder with subfolders: its own photos first, where it holds any, then the subfolders, as cards.
    case folder(ExploreFolderNode)
    case duplicates
    case lockedFolder
}

/// The page a Collections route leads to.
struct CollectionsRouteDestination: View {
    let session: LibrarySession
    let route: CollectionsRoute

    var body: some View {
        switch route {
        case .tags: CollectionsTagsPage(session: session)
        case .folders: CollectionsFoldersPage(session: session)
        case .folder(let opened):
            // As the tree has it now, its subfolders in the order last chosen.
            let folder = session.services.folderPreviews.current(opened)
            CollectionsFolderCards(session: session, nodes: folder.children ?? [], folder: folder)
                .navigationTitle(folder.name)
                .navigationSubtitle(folder.id)
        case .duplicates: CollectionsDuplicatesPage(session: session)
        case .lockedFolder: CollectionsLockedFolderPage(session: session)
        }
    }
}

/// Every tag, by its full name, each opening its photos.
struct CollectionsTagsPage: View {
    let session: LibrarySession
    @State private var filter = ""

    var body: some View {
        let tags = session.exploreTags.filter { filter.isEmpty || $0.value.localizedCaseInsensitiveContains(filter) }
        List(tags) { tag in
            NavigationLink(value: Route.photos(.explore(.tag(tag.id)), title: tag.value)) {
                Label { Text(verbatim: tag.value) } icon: { Image(systemName: "tag") }
            }
        }
        .overlay {
            if session.exploreTags.isEmpty {
                ContentUnavailableView(tr("No Tags",
                                          comment: "The title of the Tags page when the library has no tags."),
                                       systemImage: "tag",
                                       description: Text(tr("Tags you give photos in Immich show here.",
                                                            comment: "The message of the Tags page when the library has no tags.")))
            } else if tags.isEmpty {
                ContentUnavailableView.search(text: filter)
            }
        }
        .searchable(text: $filter,
                    prompt: tr("Find a Tag",
                               comment: "The placeholder of the search field on the Tags page, which filters the tags by name."))
        .navigationTitle(tr("Tags", comment: "A page or row with the tags given to photos in Immich."))
        .refreshable { await session.loadExploreTags(refresh: true) }
    }
}

/// Immich's duplicate groups, as the Mac's Duplicates page: each group's photos, those to keep ticked (Immich's
/// suggestion at first), then Keep Selected, which moves the others to Recently Deleted, or Not Duplicates.
struct CollectionsDuplicatesPage: View {
    let session: LibrarySession
    @State private var groups: [AssetsDuplicate]?
    @State private var keep: [String: Set<String>] = [:]
    @State private var busy = false
    @State private var error: String?
    /// The group whose action waits for its confirmation, and whether it is Not Duplicates.
    @State private var pending: AssetsDuplicate?
    @State private var dismissing = false
    @AppStorage("duplicates.sortBy") private var sortBy = DuplicatesSortBy.server

    var body: some View {
        Group {
            if let groups, !groups.isEmpty {
                List {
                    ForEach(sortBy.sorted(groups)) { group in
                        Section {
                            groupPhotos(group)
                            Button(session.features.trash
                                   ? tr("Keep Selected, Trash Others",
                                        comment: "A button under a group of alike photos on the Duplicates page: keeps the ticked ones and moves the others to Recently Deleted.")
                                   : tr("Keep Selected, Delete Others",
                                        comment: "A button under a group of alike photos on the Duplicates page: keeps the ticked ones and deletes the others for good.")) {
                                dismissing = false
                                pending = group
                            }
                            .disabled(keep[group.id, default: []].isEmpty || keep[group.id]?.count == group.assets.count)
                            Button(tr("Not Duplicates",
                                      comment: "A button under a group of alike photos on the Duplicates page that tells Immich they are not duplicates, keeping them all.")) {
                                dismissing = true
                                pending = group
                            }
                        } header: {
                            Text(tr(one: "{count} similar item", other: "{count} similar items", count: group.assets.count,
                                    comment: "The header of a group of alike photos on the Duplicates page: how many photos or videos it holds, as 3 similar items."))
                        }
                    }
                }
            } else if groups != nil || error != nil {
                ContentUnavailableView(error ?? tr("No Duplicates",
                                                   comment: "Shown on the Duplicates page when Immich found no alike photos."),
                                       systemImage: "square.on.square")
            } else {
                ProgressView()
            }
        }
        .navigationTitle(tr("Duplicates",
                            comment: "A page or row with the groups of photos Immich found to be alike, to keep one of each."))
        .disabled(busy)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker(tr("Sort By",
                              comment: "The heading of the choice of order in a page's View Options menu."), selection: $sortBy) {
                        ForEach(DuplicatesSortBy.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label(tr("Sort",
                             comment: "The name of the menu in a page's bar that chooses the order of what the page shows; read by VoiceOver."),
                          systemImage: "arrow.up.arrow.down")
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .confirmationDialog(dialogTitle, isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible, presenting: pending) { group in
            Button(dismissing
                   ? tr("Not Duplicates",
                        comment: "A button under a group of alike photos on the Duplicates page that tells Immich they are not duplicates, keeping them all.")
                   : session.features.trash
                   ? tr("Trash Others",
                        comment: "The button that confirms moving the unticked photos of a group of alike photos to Recently Deleted.")
                   : tr("Delete Permanently",
                        comment: "The button that confirms deleting the unticked photos of a group of alike photos for good."),
                   role: dismissing ? nil : .destructive) {
                Task { await act(on: group, dismissing: dismissing) }
            }
        } message: { _ in
            Text(dismissing
                 ? tr("All items remain in your library and will no longer be suggested as this duplicate group.",
                      comment: "The message of the question asked before a group of alike photos is marked as not duplicates.")
                 : session.features.trash
                 ? tr("Selected items stay in your library. The other items are moved to Recently Deleted.",
                      comment: "The message of the question asked before the unticked photos of a group of alike photos are moved to Recently Deleted.")
                 : tr("Selected items stay in your library. The other items are permanently deleted. This cannot be undone.",
                      comment: "The message of the question asked before the unticked photos of a group of alike photos are deleted for good."))
        }
        .alert(tr("Duplicates", comment: "The title of an alert that shows what went wrong on the Duplicates page."),
               isPresented: Binding(get: { error != nil && groups?.isEmpty == false }, set: { if !$0 { error = nil } })) {
            Button(tr("OK", comment: "A button that closes a message after it has been read.")) { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private var dialogTitle: String {
        if dismissing {
            return tr("Dismiss this duplicate group?",
                      comment: "The question asked before a group of alike photos on the Duplicates page is marked as not duplicates.")
        }
        return session.features.trash
            ? tr("Move unselected items to Recently Deleted?",
                 comment: "The question asked before the unticked photos of a group of alike photos are moved to Recently Deleted.")
            : tr("Permanently delete unselected items?",
                 comment: "The question asked before the unticked photos of a group of alike photos are deleted for good.")
    }

    /// The group's photos in a row, each with its size; a tap ticks it to keep or not.
    private func groupPhotos(_ group: AssetsDuplicate) -> some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(group.assets) { asset in
                    let kept = keep[group.id, default: []].contains(asset.id)
                    Button {
                        if kept { keep[group.id, default: []].remove(asset.id) } else { keep[group.id, default: []].insert(asset.id) }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            CollectionsThumbnail(pipeline: session.pipeline, assetID: asset.id)
                                .frame(width: 120, height: 120)
                                .clipShape(.rect(cornerRadius: 8))
                                .overlay(alignment: .bottomTrailing) {
                                    Image(systemName: kept ? "checkmark.circle.fill" : "circle")
                                        .font(.title2)
                                        .foregroundStyle(kept ? AnyShapeStyle(.tint) : AnyShapeStyle(.white))
                                        .background(Circle().fill(kept ? .white : .black.opacity(0.25)).padding(2))
                                        .padding(6)
                                }
                            Text(verbatim: asset.originalFileName)
                                .font(.caption)
                                .lineLimit(1)
                            Text(asset.exifInfo?.fileSizeInByte.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
                                 ?? tr("Size unavailable",
                                       comment: "Under a photo on the Duplicates page, in place of its file size, when the server does not give it."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: 120, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: asset.originalFileName))
                    .accessibilityValue(kept
                                        ? tr("Keep",
                                             comment: "VoiceOver's value for a ticked photo on the Duplicates page: it is kept.")
                                        : tr("Remove", context: "duplicates",
                                             comment: "VoiceOver's value for an unticked photo on the Duplicates page: it goes when the group is resolved."))
                }
            }
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
    }

    private func load() async {
        do {
            let loaded = try await session.client.assetsDuplicates()
            for group in loaded where keep[group.id] == nil {
                keep[group.id] = group.keptAtFirst
            }
            groups = loaded
            error = nil
        } catch ImmichError.http(404, _) {
            groups = []
            error = tr("Duplicates are unavailable on this server.",
                       comment: "Shown on the Duplicates page when the server does not offer Immich's duplicate detection.")
        } catch {
            session.handle(error)
            self.error = error.localizedDescription
        }
    }

    private func act(on group: AssetsDuplicate, dismissing: Bool) async {
        busy = true
        defer { busy = false }
        do {
            if dismissing {
                try await session.client.assetsDismissDuplicate(group.id)
            } else {
                try await session.client.assetsResolveDuplicate(group, keep: keep[group.id, default: []])
            }
            session.invalidateGrids()
            await session.reloadAlbums()
            groups?.removeAll { $0.id == group.id }
            keep[group.id] = nil
        } catch {
            session.handle(error)
            self.error = error.localizedDescription
        }
    }
}
