import SwiftUI

struct AssetsStackButton: View {
    @Environment(LibrarySession.self) private var session
    let item: AssetItem
    let model: AssetGridModel
    @State private var stack: AssetsStackSummary?
    @State private var presented = false
    @State private var loading = false
    var body: some View {
        if let count = item.stackCount {
            Button {
                loading = true
                Task {
                    defer { loading = false }
                    do {
                        stack = try await session.client.asset(item.id).stack
                        presented = stack != nil
                    } catch { session.handle(error); model.lastError = error.localizedDescription }
                }
            } label: { Label(tr("Browse Stack ({count})", ["count": count.formatted()], comment: "A button on a photo in a stack that opens the stack's sheet. {count} is how many photos the stack holds."), systemImage: "square.stack.3d.up") }
                .disabled(loading)
                .buttonStyle(.bordered).padding()
                .sheet(isPresented: $presented) {
                    if let stack { AssetsStackBrowser(stackID: stack.id, model: model) }
                }
        }
    }
}

struct AssetsStackBrowser: View {
    @Environment(LibrarySession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let stackID: String
    let model: AssetGridModel
    var didMutate: () -> Void = {}
    @State private var mutationTask: Task<Void, Never>?
    @State private var isPresented = true
    @State private var stack: AssetsStack?
    @State private var selected: String?
    @State private var error: String?
    @State private var busy = false
    @State private var unstack = false
    @State private var trashOthers = false
    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text(tr("Stack", comment: "In the sheet of a stack (Immich's stacks, photos kept together as one, with a cover on top): its title.")).font(.title2)
                Spacer()
                Button(tr("Done", comment: "A button that closes a sheet or ends editing, keeping what was done.")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let stack, let asset = stack.assets.first(where: { $0.id == selected }) {
                AssetsPreview(asset: asset).frame(maxWidth: .infinity, maxHeight: .infinity)
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(stack.assets) { member in
                            Button { withAnimation(.easeInOut(duration: 0.2)) { selected = member.id } } label: {
                                ThumbnailCell(asset: AssetItem(member), isSelected: selected == member.id, size: .thumbnail)
                                    .frame(width: 80, height: 80)
                            }.buttonStyle(.plain).help(member.originalFileName)
                        }
                    }
                }
                HStack {
                    Text(asset.originalFileName).lineLimit(1)
                    Spacer()
                    Button(tr("Set Primary", comment: "In the sheet of a stack (Immich's stacks, photos kept together as one, with a cover on top): a menu item that makes the photo the stack's cover.")) { perform { _ = try await session.client.assetsSetPrimary(stack: stackID, asset: asset.id) } }
                        .disabled(asset.id == stack.primaryAssetId)
                    Button(tr("Remove from Stack", comment: "In the sheet of a stack (Immich's stacks, photos kept together as one, with a cover on top): a menu item that takes the photo out of the stack.")) { perform { try await session.client.assetsRemoveFromStack(stackID, asset: asset.id) } }
                        .disabled(asset.id == stack.primaryAssetId)
                    Button(tr("Unstack…", comment: "In the sheet of a stack (Immich's stacks, photos kept together as one, with a cover on top): a button that breaks the stack up, after asking.")) { unstack = true }
                    // Find Similar Photos (#41): keep the cover, move the rest to Recently Deleted. Never permanent.
                    if session.features.trash && model.source != .locked && model.source != .trash {
                        Button(tr("Move Others to Recently Deleted…", comment: "In the sheet of a stack (Immich's stacks, photos kept together as one, with a cover on top): a button that keeps the cover and moves the stack's other photos to Recently Deleted, after asking.")) { trashOthers = true }.disabled(stack.assets.count < 2)
                    }
                }.disabled(busy || model.source == .trash || stack.assets.contains { $0.ownerId != session.user?.id })
            } else if error == nil { ProgressView() }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .padding(20).frame(minWidth: 700, idealWidth: 900, minHeight: 550, idealHeight: 700)
        .task { await load() }
        .onDisappear {
            isPresented = false
            mutationTask?.cancel()
            mutationTask = nil
            Task { await model.reload() }
        }
        .confirmationDialog(tr("Unstack all members?", comment: "In the sheet of a stack (Immich's stacks, photos kept together as one, with a cover on top): the question before breaking the stack up."), isPresented: $unstack, titleVisibility: .visible) {
            Button(tr("Unstack", comment: "In the sheet of a stack (Immich's stacks, photos kept together as one, with a cover on top): the button that breaks the stack up, in the question before.")) { perform { try await session.client.assetsUnstack(stackID); dismiss() } }
        } message: { Text(tr("All photos remain in your library.", comment: "In the sheet of a stack (Immich's stacks, photos kept together as one, with a cover on top): under the question before breaking the stack up.")) }
        .confirmationDialog(tr(one: "Move {count} photo to Recently Deleted?", other: "Move {count} photos to Recently Deleted?", count: max((stack?.assets.count ?? 1) - 1, 0), comment: "In the sheet of a stack (Immich's stacks, photos kept together as one, with a cover on top): the question before moving the photos other than the cover to Recently Deleted."), isPresented: $trashOthers, titleVisibility: .visible) {
            Button(tr("Move to Recently Deleted", comment: "In the sheet of a stack (Immich's stacks, photos kept together as one, with a cover on top): the button that moves the photos other than the cover to Recently Deleted."), role: .destructive) { perform { try await self.trashOthersThanCover() } }
        } message: { Text(tr("Only the cover stays in the stack. You can restore the others from Recently Deleted.", comment: "In the sheet of a stack (Immich's stacks, photos kept together as one, with a cover on top): under the question before moving the others to Recently Deleted.")) }
    }
    private func load() async {
        do {
            let loaded = try await session.client.assetsStack(stackID)
            guard canMutate else { return }
            stack = AssetsStack(id: loaded.id, primaryAssetId: loaded.primaryAssetId, assets: loaded.assets.filter { ($0.visibility == "locked") == (model.source == .locked) })
            if stack?.assets.contains(where: { $0.id == selected }) != true { selected = stack?.primaryAssetId }
        } catch ImmichError.http(404, _) { if canMutate { dismiss() } }
        catch { guard canMutate else { return }; session.handle(error); self.error = error.localizedDescription }
    }
    /// Reads the stack again and moves only members that are still in it, still yours and still not the cover.
    private func trashOthersThanCover() async throws {
        guard let shown = stack, let userID = session.user?.id, !userID.isEmpty else { return }
        try await AssetsStackMutation.trashOthers(client: session.client, stackID: stackID, shown: shown,
                                                  userID: userID, isCurrent: { canMutate })
        guard canMutate else { return }
        await session.reloadAlbums()
        guard canMutate else { return }
        dismiss()
    }

    private var canMutate: Bool {
        isPresented && !Task.isCancelled && MacIntegrationRouter.shared.app?.services === session.services
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard canMutate, !busy else { return }
        busy = true
        mutationTask = Task {
            defer { busy = false }
            do {
                guard canMutate else { return }
                try await action()
                didMutate()
                guard canMutate else { return }
                session.invalidateGrids()
                await load()
            } catch { guard canMutate else { return }; session.handle(error); self.error = error.localizedDescription }
        }
    }
}

struct AssetsPreview: View {
    @Environment(LibrarySession.self) private var session
    let asset: AssetResponse
    var clickToPlay = false
    @State private var playing = false
    @State private var image: CGImage?
    /// Which photo `image` is, so choosing another one cross-fades between them.
    @State private var imageID: String?
    var body: some View {
        Group {
            if asset.type == .video && (!clickToPlay || playing) {
                VideoPlayerView(client: session.client, id: asset.id).id(asset.id)
            } else if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
                    .id(imageID)
                    .transition(.opacity)
            } else { ProgressView() }
        }
        .overlay {
            if clickToPlay && asset.type == .video && !playing {
                Button { playing = true } label: { Label(tr("Play Video", comment: "In the sheet of a stack (Immich's stacks, photos kept together as one, with a cover on top): a button that plays the video."), systemImage: "play.circle.fill") }.buttonStyle(.borderedProminent)
            }
        }
        .task(id: "\(asset.id)-\(session.metadata.imageRevision)") {
            // The previous photo stays until the next has loaded, then they cross-fade, instead of a spinner between.
            playing = false
            let loaded = await session.pipeline.thumbnail(asset.id, size: .preview)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) { image = loaded; imageID = asset.id }
        }
    }
}
