import CoreTransferable
import OSLog
import SwiftUI
import UniformTypeIdentifiers

// macOS 15 fallbacks for the few macOS 26 APIs the app uses.
// On macOS 26+ every helper calls the original API, so behavior there is unchanged.

extension View {
    /// Liquid Glass on macOS 26+, a regular material on earlier systems.
    @ViewBuilder
    func adaptiveGlass(in shape: some Shape, interactive: Bool = false) -> some View {
        if #available(macOS 26, *) {
            glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
    }

    /// Standalone original drag (no container). Both branches keep a stable view
    /// identity when `isEnabled` flips, so zooming doesn't recreate the view.
    @ViewBuilder
    func macOriginalDraggable(_ item: OriginalTransfer, isEnabled: Bool) -> some View {
        if #available(macOS 26, *) {
            draggable(OriginalTransfer.self, item: isEnabled ? item : nil)
        } else {
            // Parent gestures use their own content shape, so they still get events.
            legacyAssetDrag(original: item).allowsHitTesting(isEnabled)
        }
    }
}

extension AssetGridModel {
    var macOrderedSelection: [String] {
        sections.flatMap { $0.assets ?? [] }.filter { selection.contains($0.id) }.map(\.id)
    }

    /// The selection as a drag brings it: in the grid's order, then any selected photo not loaded. Sorted by each
    /// photo's place, so it costs the selection's size, not the library's.
    var macDragSelection: [String] {
        let placed = selection.compactMap { id in order(of: id).map { (id: id, order: $0) } }
            .sorted { ($0.order.section, $0.order.item) < ($1.order.section, $1.order.item) }
        return placed.map(\.id) + selection.filter { order(of: $0) == nil }.sorted()
    }
}

extension View {
    /// The viewer's drag on macOS 15, where a `Transferable` with a file representation is exported as a file promise
    /// only, without the in-app marker: this provider carries the photo's original (for the Finder), downloaded on
    /// demand, and the marker.
    func legacyAssetDrag(original: OriginalTransfer) -> some View {
        onDrag {
            let provider = NSItemProvider()
            // The Finder names the file when the drag starts, before the original is downloaded.
            let file = original.file.resolved
            provider.suggestedName = file.name
            // The original first: the Finder takes the first representation it can save.
            provider.registerFileRepresentation(forTypeIdentifier: file.type.identifier, fileOptions: [], visibility: .all) { completion in
                Task {
                    do { completion(try await original.file.download(original.id, client: original.client), false, nil) }
                    catch { completion(nil, false, error) }
                }
                return nil
            }
            // For an app that takes files and no promises, as in `OriginalTransfer`.
            provider.registerDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier, visibility: .all) { completion in
                Task {
                    do { completion(try await original.file.download(original.id, client: original.client).dataRepresentation, nil) }
                    catch { completion(nil, error) }
                }
                return nil
            }
            provider.registerDataRepresentation(forTypeIdentifier: UTType.immichOriginalDrag.identifier, visibility: .all) { completion in
                completion(try? JSONEncoder().encode(OriginalDragMarker()), nil)
                return nil
            }
            return provider
        }
    }
}

/// Album sidebar rows accept file drops (upload into the album) and photos dragged from the grid or the viewer (added
/// to the album), in one drop target on every macOS: only the innermost drop target of a view receives a drop, and
/// SwiftUI matches no drop type to the grid's AppKit drag, whose asset-ID type AppKit lowercases on the drag pasteboard
/// (seen on macOS 15 and 27), so the IDs are read from the pasteboard itself; otherwise its files are uploaded.
struct AlbumRowUploadDrop: ViewModifier {
    let queue: UploadQueue
    let albumID: String
    /// The album's name, when the account may only view it (see `UploadDropModifier`).
    var viewOnly: String?
    let addAssets: ([String]) -> Bool
    @State private var targeted = false

    func body(content: Content) -> some View {
        content
            .onDrop(of: [.fileURL, .item], delegate: AlbumRowDrop(queue: queue, albumID: albumID, viewOnly: viewOnly,
                                                                addAssets: addAssets, targeted: $targeted))
            .overlay { if targeted { RoundedRectangle(cornerRadius: 8).stroke(Color.accentColor, lineWidth: 3).allowsHitTesting(false) } }
            .animation(.easeOut(duration: 0.15), value: targeted)
    }

    /// Asset IDs from an in-app drag, matched case-insensitively (see above).
    static func draggedAssetIDs() -> [String] {
        let identifier = UTType.albumAssetIDs.identifier.lowercased()
        var seen = Set<String>()
        return (NSPasteboard(name: .drag).pasteboardItems ?? []).flatMap { item -> [String] in
            guard let type = item.types.first(where: { $0.rawValue.lowercased() == identifier }),
                  let data = item.data(forType: type),
                  let transfer = try? JSONDecoder().decode(AlbumAssetTransfer.self, from: data) else { return [] }
            return transfer.ids
        }.filter { seen.insert($0).inserted }
    }
}

/// The album row's drop: photos dragged in Verso join the album, files from other apps are uploaded into it. An album
/// the account may only view takes neither, and the pointer says so, as Finder's over a folder it cannot write.
private struct AlbumRowDrop: DropDelegate {
    let queue: UploadQueue
    let albumID: String
    let viewOnly: String?
    let addAssets: ([String]) -> Bool
    @Binding var targeted: Bool

    private func files(_ info: DropInfo) -> [NSItemProvider] {
        guard info.hasItemsConforming(to: [.fileURL]) else { return [] }
        let providers = info.itemProviders(for: [.fileURL])
        return UploadDropPolicy.isInternal(providers) ? [] : providers
    }

    func validateDrop(info: DropInfo) -> Bool {
        !AlbumRowUploadDrop.draggedAssetIDs().isEmpty || !files(info).isEmpty
    }

    func dropEntered(info: DropInfo) { targeted = viewOnly == nil && validateDrop(info: info) }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: viewOnly == nil ? .copy : .forbidden) }
    func dropExited(info: DropInfo) { targeted = false }

    func performDrop(info: DropInfo) -> Bool {
        targeted = false
        let ids = AlbumRowUploadDrop.draggedAssetIDs()
        if !ids.isEmpty {
            Logger(subsystem: "dev.hviid.Verso", category: "app").info("\(ids.count, privacy: .public) photos dropped on an album")
            return viewOnly == nil && addAssets(ids)
        }
        let providers = files(info)
        guard !providers.isEmpty else { return false }
        return UploadDropModifier.enqueue(providers, queue: queue, albumID: albumID, viewOnly: viewOnly)
    }
}

import MapKit

extension MKMapItem {
    /// `location` on macOS 26+, the (since deprecated) placemark on earlier systems.
    var adaptiveCoordinate: CLLocationCoordinate2D {
        if #available(macOS 26, *) { location.coordinate } else { placemark.coordinate }
    }
}
