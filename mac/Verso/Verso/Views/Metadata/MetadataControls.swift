import SwiftUI

struct MetadataMenuItems: View {
    @Environment(LibrarySession.self) private var session
    let ids: [String]
    var canEditImage = false
    var menuBarShortcuts = false

    var body: some View {
        Group {
            Button(tr("Adjust Date and Time…", comment: "A menu item that opens the sheet to change the date and time of the selected photos.")) { session.metadata.present(.date, ids: ids) }
            Button(tr("Assign Location…", comment: "A menu item that opens the sheet to give the selected photos a place on the map.")) { session.metadata.present(.location, ids: ids) }
            if canEditImage, ids.count == 1, let id = ids.first,
               session.metadata.imageEligibility[id] == true, !session.metadata.unavailableEdits,
               session.version?.supportsMetadataEdits == true {
                Divider()
                rotateButton(tr("Rotate Left", comment: "A menu item that turns the selected photos a quarter to the left, in Immich."), clockwise: false)
                rotateButton(tr("Rotate Right", comment: "A menu item that turns the selected photos a quarter to the right, in Immich."), clockwise: true)
                Button(tr("Crop…", comment: "A menu item that opens the sheet to crop the photo.")) { session.metadata.present(.crop, ids: ids) }
            }
        }
    }

    @ViewBuilder private func rotateButton(_ title: String, clockwise: Bool) -> some View {
        let button = Button(title) { rotate(clockwise) }
        if menuBarShortcuts {
            button.keyboardShortcut("r", modifiers: clockwise ? [.command, .option] : [.command, .shift])
        } else { button }
    }

    private func rotate(_ clockwise: Bool) {
        guard let id = ids.first else { return }
        Task { await session.metadata.rotate(id, clockwise: clockwise, session: session) }
    }
}

struct MetadataInspectorControls: View {
    @Environment(LibrarySession.self) private var session
    let asset: AssetResponse
    /// Started for this photo, and saved to it even when the selection has moved on by the time it is finished.
    @State private var draft: DescriptionDraft
    @State private var ratingsEnabled = false
    @FocusState private var descriptionFocused: Bool

    init(asset: AssetResponse) {
        self.asset = asset
        _draft = State(initialValue: DescriptionDraft(assetID: asset.id, saved: asset.exifInfo?.description ?? ""))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(tr("Add a Description", comment: "The placeholder of the field for a photo's description, in its details."), text: $draft.text, axis: .vertical)
                .lineLimit(2...6)
                .focused($descriptionFocused)
                .onSubmit { saveDescription() }
                .onKeyPress(keys: [.return], phases: .down) { key in
                    guard !key.modifiers.contains(.shift) else { return .ignored }
                    saveDescription()
                    descriptionFocused = false
                    return .handled
                }
            if draft.text != (asset.exifInfo?.description ?? "") {
                Button(tr("Save Description", comment: "A button that saves the description typed for the photo."), action: saveDescription)
            }
            if ratingsEnabled {
                HStack(spacing: 5) {
                    ForEach(1...5, id: \.self) { rating in
                        Button {
                            Task { _ = await session.metadata.update(.init(ids: [asset.id], rating: rating), session: session) }
                        } label: {
                            Image(systemName: rating <= (asset.exifInfo?.rating ?? 0) ? "star.fill" : "star")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(tr(one: "{count} star", other: "{count} stars", count: rating, comment: "The accessibility label of one of the five stars that rate a photo: rates it this many stars."))
                    }
                    Button(tr("Clear", context: "rating", comment: "A button that takes away the photo's star rating.")) {
                        Task { _ = await session.metadata.update(.init(ids: [asset.id], clearRating: true), session: session) }
                    }
                }
            }
            Menu(tr("Edit Metadata", comment: "A submenu of the photo's menu with Adjust Date and Time, Assign Location and Crop.")) {
                MetadataMenuItems(ids: [asset.id], canEditImage: asset.type == .image && asset.livePhotoVideoId == nil)
            }
        }
        .animation(.smooth(duration: 0.2), value: draft.text != (asset.exifInfo?.description ?? ""))
        .animation(.smooth(duration: 0.2), value: ratingsEnabled)
        .disabled(session.metadata.busy || asset.isTrashed || session.user?.id == nil || asset.ownerId != session.user?.id)
        .task(id: asset.id) {
            if draft.assetID != asset.id { draft = DescriptionDraft(assetID: asset.id, saved: asset.exifInfo?.description ?? "") }
            ratingsEnabled = (try? await session.client.metadataPreferences().ratings?.enabled) == true
        }
        .onChange(of: descriptionFocused) { if !descriptionFocused { saveDescription() } }
        .onDisappear { saveDescription() }
    }

    private func saveDescription() {
        guard let change = draft.takeChange() else { return }
        let saved = asset.exifInfo?.description ?? ""
        Task {
            if !(await session.metadata.update(.init(ids: [change.assetID], description: change.description), session: session)) {
                draft.saveFailed(change.description, saved: saved)
            }
        }
    }
}

struct MetadataHost: ViewModifier {
    @Environment(LibrarySession.self) private var session
    let model: AssetGridModel

    func body(content: Content) -> some View {
        @Bindable var metadata = session.metadata
        content
            .sheet(item: $metadata.presentation) { request in
                MetadataSheet(request: request)
            }
            .alert(tr("Metadata", comment: "The title of the message when a change to a photo's date, place, description or rating failed."), isPresented: Binding(get: { metadata.error != nil }, set: { if !$0 { metadata.error = nil } })) {
                Button(tr("OK", comment: "A button that closes a message once it is read.")) { metadata.error = nil }
            } message: { Text(metadata.error ?? "") }
            .task(id: model.viewerID.map { [$0] } ?? Array(model.selection).sorted()) {
                await metadata.checkImageEligibility(model.viewerID.map { [$0] } ?? Array(model.selection), session: session)
            }
            .task(id: metadata.revision) {
                guard let id = model.viewerID, let asset = try? await session.client.asset(id), !Task.isCancelled else { return }
                metadata.viewerSnapshot = AssetItem(asset)
            }
            .task(id: metadata.gridRevision) {
                guard metadata.gridRevision > 0 else { return }
                do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                let month = metadata.viewerSnapshot?.date.map(ImmichDate.monthKey)
                await model.reload()
                guard !Task.isCancelled else { return }
                if let month, let index = model.sections.firstIndex(where: { $0.id.hasPrefix(String(month.prefix(7))) }) {
                    model.ensureLoaded(index)
                }
            }
    }
}
