import SwiftUI

struct AssetsContextMenu: View {
    @Environment(LibrarySession.self) private var session
    let model: AssetGridModel
    let ids: [String]
    var body: some View {
        if ids.count > 1, model.canMutate(ids) {
            Button(tr("Stack Selection", comment: "A menu item that makes one stack of the selected photos (Immich's stacks, photos kept together as one).")) {
                Task {
                    do {
                        _ = try await session.client.assetsCreateStack(ids)
                        session.invalidateGrids()
                        await model.reload()
                    } catch { session.handle(error); model.lastError = error.localizedDescription }
                }
            }
        }
    }
}

/// What the grid's More menu and its confirmations share: the menu sits in the grid's toolbar, so it groups with the
/// view options as in Photos.
@MainActor @Observable final class AssetsUtilities {
    var trashAction: String?
    var busy = false
    var trashDays: Int?
    var similarPhotos = false
}

struct AssetsUtilitiesMenu: View {
    @Environment(LibrarySession.self) private var session
    let model: AssetGridModel
    let utilities: AssetsUtilities

    static func supportsLocation(_ source: GridSource) -> Bool {
        switch source {
        case .library, .favorites, .videos, .archive, .largeFiles, .geolocation, .person, .locked: true
        case .album, .sharedLink, .memory, .search, .filteredSearch, .partner, .explore, .trash: false
        }
    }

    /// Pages where the menu would be empty leave it out. An album's actions are in its own menu.
    static func hasItems(for source: GridSource) -> Bool {
        source == .trash || (supportsLocation(source) && source != .geolocation) || SimilarPhotosMenuButton.isAvailable(source)
    }

    var body: some View {
        Menu {
            if model.source == .trash {
                if let trashDays = utilities.trashDays { Text(tr(one: "Items are deleted after {count} day.", other: "Items are deleted after {count} days.", count: trashDays, comment: "In the Utilities menu of the Recently Deleted page: how long the server keeps deleted photos.")) }
                Button(tr("Restore All…", comment: "In the Utilities menu of the Recently Deleted page: brings every photo back, after asking.")) { utilities.trashAction = "restore" }
                Button(tr("Empty Trash…", comment: "In the Utilities menu of the Recently Deleted page: deletes every photo in Recently Deleted for good, after asking."), role: .destructive) { utilities.trashAction = "empty" }
            } else {
                // Assign Location's own page has it as its main button.
                if Self.supportsLocation(model.source), model.source != .geolocation {
                    Button(tr("Assign Location…", comment: "A menu item that opens the sheet to give the selected photos a place on the map.")) { session.metadata.present(.location, ids: model.selection.sorted()) }.disabled(!model.canMutate(model.selection.sorted()))
                }
                if SimilarPhotosMenuButton.isAvailable(model.source) {
                    SimilarPhotosMenuButton(isPresented: Bindable(utilities).similarPhotos)
                }
            }
        } label: { Label(tr("Utilities", comment: "A toolbar menu of a photo grid with tools for the page (stack, assign a location, empty trash); also its tooltip."), systemImage: "wrench.and.screwdriver") }
        .menuIndicator(.hidden)
        .help(tr("Utilities", comment: "A toolbar menu of a photo grid with tools for the page (stack, assign a location, empty trash); also its tooltip."))
        .disabled(utilities.busy)
    }
}

struct AssetsGridUtilities: ViewModifier {
    @Environment(LibrarySession.self) private var session
    let model: AssetGridModel
    let utilities: AssetsUtilities

    func body(content: Content) -> some View {
        let trashAction = utilities.trashAction
        content
            .similarPhotosSheet(isPresented: Bindable(utilities).similarPhotos, model: model)
            .task {
                if model.source == .trash {
                    let config: AssetsServerConfig? = try? await session.client.get("server/config")
                    utilities.trashDays = config?.trashDays
                }
            }
            .confirmationDialog(trashAction == "empty" ? tr("Permanently delete every item in Recently Deleted?", comment: "In the Utilities menu of the Recently Deleted page: the question before emptying it.") : tr("Restore every item in Recently Deleted?", comment: "In the Utilities menu of the Recently Deleted page: the question before restoring every photo."),
                                isPresented: Binding(get: { utilities.trashAction != nil }, set: { if !$0 { utilities.trashAction = nil } }), titleVisibility: .visible) {
                let action = trashAction ?? "restore"
                Button(action == "empty" ? tr("Empty Trash", comment: "In the Utilities menu of the Recently Deleted page: the button that empties it, in the question before.") : tr("Restore All", comment: "In the Utilities menu of the Recently Deleted page: the button that restores every photo, in the question before."), role: action == "empty" ? .destructive : nil) {
                    utilities.busy = true
                    Task {
                        defer { utilities.busy = false }
                        do {
                            try await session.client.send("POST", "trash/\(action)")
                            session.invalidateGrids()
                            await model.reload()
                            await session.reloadAlbums()
                        } catch { session.handle(error); model.lastError = error.localizedDescription }
                    }
                }
            } message: { Text(trashAction == "empty" ? tr("This cannot be undone.", comment: "In the Utilities menu of the Recently Deleted page: under the question before emptying it.") : tr("This restores all trashed items, including items that are not loaded in this view.", comment: "In the Utilities menu of the Recently Deleted page: under the question before restoring every photo.")) }
    }
}

struct AssetsExportMenu: View {
    @Environment(LibrarySession.self) private var session
    let ids: [String]
    var body: some View {
        Menu(tr("Export", comment: "A submenu of the selected photos' menu with Export Unmodified Original, Export as JPEG and Download as ZIP.")) {
            Button(tr("Export Unmodified Original…", comment: "A menu item or tooltip: saves the selected photos' original files in a folder chosen on the Mac.")) { Exporter.exportOriginals(ids, session: session) }
            Button(tr("Export as JPEG…", comment: "A menu item in the Export submenu of photos and in the File menu: saves the selected photos in a folder chosen on the Mac, HEIC and AVIF photos as JPEG and the others as their original files.")) { Exporter.exportAsJPEG(ids, session: session) }
            Button(tr("Download as ZIP…", comment: "A menu item that downloads the selected photos as ZIP archives into a folder chosen on the Mac.")) { AssetsDownloader.start(ids: ids, session: session) }
        }
    }
}
