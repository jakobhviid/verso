import AppKit

/// ⌘C (Edit > Copy) on the grid's selection or the open photo, and Copy as File: the photos' originals on the pasteboard
/// as files, under their own names, as Finder copies files, so any app that takes files takes them. The files stay in the
/// temporary directory until the next copy or launch; the Locked Folder's in its own folder, which goes, as the
/// pasteboard's address of them does, when it locks.
@MainActor enum OriginalClipboard {
    /// Photos one copy takes: a whole library selected by mistake is not downloaded.
    static let limit = 200
    /// The copy under way: a later one takes its place.
    private static var current: Task<Void, Never>?

    /// Copies the originals of `ids`, all or none. `picture`, for one open photo, goes beside its file, for an app that
    /// takes a picture and no files.
    static func copy(_ ids: [String], model: AssetGridModel, session: LibrarySession, picture: String? = nil) {
        guard (1...limit).contains(ids.count) else { return }
        current?.cancel()
        // Emptied at once: a paste before the files are here gives nothing, rather than what was copied before.
        let pasteboard = NSPasteboard.general
        let emptied = pasteboard.clearContents()
        let client = session.client
        let base = client.transferRoot?.appendingPathComponent("Clipboard", isDirectory: true) ?? root
        let folder = base.appendingPathComponent(UUID().uuidString, isDirectory: true)
        current = Task {
            do {
                let files = try await OriginalFiles.download(ids, client: client, to: folder)
                var preview: Data?
                if let picture { preview = await session.pipeline.thumbnail(picture, size: .preview).flatMap { NSImage(cgImage: $0, size: .zero).tiffRepresentation } }
                try Task.checkCancellation()
                // Something copied meanwhile, here or in another app, stays.
                guard session.lockedFolder?.isDiscarded != true, pasteboard.changeCount == emptied else { throw CancellationError() }
                pasteboard.clearContents()
                pasteboard.writeObjects(files.map { file in
                    let item = NSPasteboardItem()
                    item.setString(file.absoluteString, forType: .fileURL)
                    if let preview { item.setData(preview, forType: .tiff) }
                    return item
                })
                session.lockedFolder?.pasteboardChangeCount = pasteboard.changeCount
                PasteImport.noteOwnWrite() // in Immich already: never pasted back
                prune(base, keeping: folder)
            } catch {
                try? FileManager.default.removeItem(at: folder)
                guard !Task.isCancelled, !error.isCancellation else { return }
                model.lastError = error.localizedDescription
                session.handle(error)
            }
        }
    }

    private nonisolated static let root = FileManager.default.temporaryDirectory.appendingPathComponent("ViewerClipboard", isDirectory: true)

    /// Something else was copied in Verso (a picture): a copy under way stops, and the files go.
    static func replaced() {
        current?.cancel()
        prune()
    }

    /// Files of a run before this one, at launch.
    nonisolated static func prune() { try? FileManager.default.removeItem(at: root) }

    /// The files of the copies before the one in `folder`.
    private static func prune(_ base: URL, keeping folder: URL) {
        for old in (try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? []
        where old.lastPathComponent != folder.lastPathComponent {
            try? FileManager.default.removeItem(at: old)
        }
    }
}
