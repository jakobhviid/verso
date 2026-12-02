import SwiftUI

struct MetadataCropEditor: View {
    @Environment(LibrarySession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let asset: AssetResponse
    @State private var image: CGImage?
    @State private var edits: [MetadataEdit] = []
    @State private var crop = MetadataEditList.wholePicture
    @State private var initialCrop = MetadataEditList.wholePicture
    @State private var error: String?
    @State private var loaded = false

    private var width: Int { asset.exifInfo?.metadataDimensions?.width ?? 0 }
    private var height: Int { asset.exifInfo?.metadataDimensions?.height ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Crop", comment: "The title of the sheet that crops a photo.")).font(.title2)
            Text(tr("Drag a rectangle on the unedited preview. Existing rotation and mirror edits are preserved.", comment: "Under the title of the sheet that crops a photo.")).font(.caption)
            if let image {
                let ratio = CGFloat(image.width) / CGFloat(image.height)
                GeometryReader { geo in
                    Image(decorative: image, scale: 1).resizable()
                        .overlay {
                            Rectangle().stroke(.white, lineWidth: 2)
                                .background(.white.opacity(0.12))
                                .frame(width: crop.width * geo.size.width, height: crop.height * geo.size.height)
                                .position(x: crop.midX * geo.size.width, y: crop.midY * geo.size.height)
                        }
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 2).onChanged { value in
                            let startX = min(1, max(0, value.startLocation.x / geo.size.width))
                            let startY = min(1, max(0, value.startLocation.y / geo.size.height))
                            let endX = min(1, max(0, value.location.x / geo.size.width))
                            let endY = min(1, max(0, value.location.y / geo.size.height))
                            crop = CGRect(x: min(startX, endX), y: min(startY, endY), width: abs(startX - endX), height: abs(startY - endY))
                        })
                }
                .aspectRatio(ratio, contentMode: .fit)
                .frame(width: min(640, 420 * ratio), height: min(420, 640 / ratio))
                .background(.black)
            } else if !loaded { ProgressView() }
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Button(tr("Reset Crop", comment: "A button in the crop sheet that puts the crop back to the whole picture.")) { crop = MetadataEditList.wholePicture }
                Spacer()
                if session.metadata.busy { ProgressView().controlSize(.small) }
                Button(tr("Cancel", comment: "A button that closes a dialog or sheet without doing anything.")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("Save", comment: "A button that saves the changes made in a sheet or form.")) { save() }.keyboardShortcut(.defaultAction)
                    .disabled(!loaded || image == nil || width < 1 || height < 1 || crop.width * Double(width) < 1 || crop.height * Double(height) < 1)
            }
        }
        .disabled(session.metadata.busy)
        .task {
            do {
                edits = try await session.metadata.loadEdits(asset.id, session: session).edits
                image = await session.pipeline.thumbnail(asset.id, size: .preview, edited: false)
                crop = MetadataEditList.crop(in: edits, width: width, height: height)
                initialCrop = crop
                if width == 0 || height == 0 { error = tr("Original dimensions are unavailable for cropping.", comment: "An error in the crop sheet when the server does not say the photo's size.") }
                if image == nil { error = tr("Couldn't load the unedited preview.", comment: "An error in the crop sheet when the photo's picture could not be loaded.") }
            } catch {
                self.error = error.localizedDescription
            }
            loaded = true
        }
    }

    private func save() {
        guard crop != initialCrop else { dismiss(); return }
        // The crop first, in the original's upright pixels; the turns and mirrors stay as they are.
        let updated = MetadataEditList.cropped(edits, crop: crop, width: width, height: height)
        Task { if await session.metadata.saveEdits(asset.id, edits: updated, session: session) { dismiss() } }
    }
}
