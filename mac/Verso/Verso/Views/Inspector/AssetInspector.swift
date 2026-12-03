import MapKit
import SwiftUI

struct AssetInspector: View {
    @Environment(LibrarySession.self) private var session
    let assetID: String?
    /// In the Info panel; or below the open photo, as Photos has it, with its people and place first.
    var layout: Layout = .panel
    /// Below the photo: double-clicking its place's map opens the map out over the photo.
    var onExpandMap: (PhotoPlace) -> Void = { _ in }
    /// The grid the photo is shown from, so a face of the person whose grid it is closes the photo there.
    var source: GridSource?

    enum Layout { case panel, belowPhoto }

    @State private var state = AssetInspectorState()
    @State private var attempt = 0 // Retry
    @State private var peopleRevision = 0 // People

    var body: some View {
        Group {
            switch state.phase(for: assetID) {
            case .none:
                ContentUnavailableView(tr("No Selection", comment: "In the photo inspector (the panel of a photo's details) while no single photo is selected."), systemImage: "info.circle",
                                       description: Text(tr("Select a single photo to see its details.", comment: "In the photo inspector, under No Selection.")))
            case .failed:
                ContentUnavailableView {
                    Label(tr("Couldn't Load Info", comment: "In the photo inspector when the photo's details could not be read from the server."), systemImage: "exclamationmark.triangle")
                } actions: {
                    Button(tr("Try Again", comment: "A button that tries a failed action again.")) { attempt += 1 }
                }
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .current, .stale:
                if let asset = state.asset {
                    // The previous photo's details stay, read-only and dimmed, until the next one's arrive, instead
                    // of a spinner flashing at every step through the photos. Its editing controls go: they would
                    // write to the photo no longer selected.
                    let editable = state.canEdit(assetID)
                    Group {
                        // Below the photo, the photo's own scroll view scrolls them.
                        if layout == .panel { ScrollView { details(asset, editable: editable) } } else { details(asset, editable: editable) }
                    }
                    .opacity(editable ? 1 : 0.5)
                    .allowsHitTesting(editable)
                    .accessibilityHidden(!editable)
                    .overlay(alignment: .top) {
                        if !editable { ProgressView().controlSize(.small).padding(.top, 8) }
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .peopleChanged, object: session.services)) { _ in peopleRevision += 1 }
        .task(id: "\(assetID ?? "")-\(session.metadata.revision)-\(attempt)") { // Metadata: reload after edits.
            await AssetInspectorState.load(assetID, asset: { try await session.client.asset($0) },
                                           albums: { (try? await session.client.albums(containing: $0)) ?? [] },
                                           update: { $0(&state) })
        }
        .task(id: "\(assetID ?? "")-\(peopleRevision)") {
            guard peopleRevision > 0, let assetID else { return }
            if let loaded = try? await session.client.asset(assetID), !Task.isCancelled {
                state.loaded(loaded, for: assetID)
            }
        }
    }

    private func details(_ asset: AssetResponse, editable: Bool) -> some View {
        let exif = asset.exifInfo
        return VStack(alignment: .leading, spacing: 18) {
            if layout == .belowPhoto {
                if let people = asset.people, !people.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(tr("People", context: "noun", comment: "In the photo inspector: the heading of the people and pets recognised in the photo.")).font(.title2)
                        PhotoPeopleRow(assetID: asset.id, people: people, source: source)
                    }
                    .padding(.bottom, 10)
                }
                if let lat = exif?.latitude, let lon = exif?.longitude {
                    PhotoPlaceSection(assetID: asset.id, place: PhotoPlace(latitude: lat, longitude: lon, title: placeTitle(exif)),
                                      onExpand: onExpandMap)
                        .padding(.bottom, 10)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(asset.originalFileName)
                    .font(.headline)
                    .textSelection(.enabled)
                if let date = ImmichDate.parse(asset.localDateTime) {
                    Text(ImmichDate.long(date)).foregroundStyle(.secondary)
                }
            }

            if editable {
                MetadataInspectorControls(asset: asset).id(asset.id) // Metadata
            } else if let description = asset.exifInfo?.description, !description.isEmpty {
                Text(description)
            }

            if let exif, exif.make != nil || exif.model != nil || exif.lensModel != nil {
                card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text([exif.make, exif.model].compactMap { $0 }.joined(separator: " "))
                            .font(.callout.weight(.semibold))
                        if let lens = exif.lensModel {
                            Text(lens).font(.caption).foregroundStyle(.secondary)
                        }
                        let specs = exposureSpecs(exif)
                        if !specs.isEmpty {
                            HStack(spacing: 0) {
                                ForEach(Array(specs.enumerated()), id: \.offset) { i, spec in
                                    if i > 0 { Divider().frame(height: 14) }
                                    Text(spec).font(.caption.monospacedDigit()).frame(maxWidth: .infinity)
                                }
                            }
                            .padding(.top, 2)
                        }
                    }
                }
            }

            card {
                VStack(alignment: .leading, spacing: 6) {
                    row(tr("Type", comment: "In the photo inspector: the row with the file's type, as image/jpeg."), asset.originalMimeType ?? asset.type.rawValue.capitalized)
                    if let w = exif?.exifImageWidth ?? asset.width, let h = exif?.exifImageHeight ?? asset.height {
                        row(tr("Dimensions", comment: "In the photo inspector: the row with the photo's width and height in pixels."), "\(w) × \(h)")
                        row(tr("Resolution", comment: "In the photo inspector: the row with how many megapixels (MP) the photo has."), "\((Double(w * h) / 1_000_000).formatted(.number.precision(.fractionLength(1)))) MP")
                    }
                    if let bytes = exif?.fileSizeInByte {
                        row(tr("Size", comment: "In the photo inspector: the row with the size of the photo's file."), bytes.formatted(.byteCount(style: .file)))
                    }
                    if let duration = asset.duration?.milliseconds, asset.type == .video {
                        row(tr("Duration", comment: "In the photo inspector: the row with how long the video lasts."), Duration.formatMilliseconds(duration))
                    }
                }
            }

            if layout == .panel, let lat = exif?.latitude, let lon = exif?.longitude {
                VStack(alignment: .leading, spacing: 6) {
                    let coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                    PhotoLocationMap(coordinate: coordinate)
                    .frame(height: 180)
                    .clipShape(.rect(cornerRadius: 10))
                    .id("\(lat),\(lon)")
                    let place = placeTitle(exif)
                    if !place.isEmpty { Text(place).font(.callout) }
                }
            }

            if layout == .panel {
                section(tr("People", context: "noun", comment: "In the photo inspector: the heading of the people and pets recognised in the photo.")) {
                    InspectorPeopleList(assetID: asset.id, people: asset.people ?? [], source: source)
                }
            }

            if !state.albums.isEmpty {
                section(tr("Albums", context: "noun", comment: "In the photo inspector: the heading of the albums the photo is in.")) {
                    FlowText(state.albums.map(\.albumName), symbol: "rectangle.stack")
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func placeTitle(_ exif: Exif?) -> String {
        [exif?.city, exif?.state, exif?.country].compactMap { $0 }.joined(separator: ", ")
    }

    private func exposureSpecs(_ exif: Exif) -> [String] {
        var specs: [String] = []
        if let iso = exif.iso { specs.append("ISO \(iso)") }
        if let focal = exif.focalLength { specs.append("\(focal.formatted(.number.precision(.fractionLength(0...1)))) mm") }
        if let f = exif.fNumber { specs.append("ƒ\(f.formatted(.number.precision(.fractionLength(0...1))))") }
        if let t = exif.exposureTime { specs.append("\(t) s") }
        return specs
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
        .font(.callout)
    }
}

private struct FlowText: View {
    let items: [String]
    let symbol: String

    init(_ items: [String], symbol: String) {
        self.items = items
        self.symbol = symbol
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(items, id: \.self) { Label($0, systemImage: symbol).font(.callout) }
        }
    }
}

