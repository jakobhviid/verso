import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Paste (⌘V, Edit > Paste) on a page of photos or the open photo imports what the pasteboard holds, as a drop on it
/// does (`UploadDropModifier`): files copied in Finder as they are; a picture with no file (a screenshot to the
/// clipboard, Copy Image in Safari) saved under "Pasted Image <date> at <time>" in the format it came in, PNG, JPEG,
/// HEIC or GIF, and TIFF as PNG. Into the library, and into the album whose page it is pasted on; an album the account
/// may only view takes nothing, and the import at the sidebar's foot says why. What Verso copied itself (⌘C, Copy Image,
/// Copy Original Image, Copy as File, Share > Copy) is in Immich already, so it is never pasted back. Text fields keep their own
/// paste: the grid's view and the open photo answer the Edit menu's Paste only while they have the keys. As on Linux
/// (SPEC.md, "Verso's window on Linux").
@MainActor enum PasteImport {
    /// The pasteboard's change count after Verso's own last write: while it is unchanged, nothing is pasted.
    private static var ownChangeCount: Int?

    /// Says that Verso has just written the pasteboard itself.
    static func noteOwnWrite(_ pasteboard: NSPasteboard = .general) {
        ownChangeCount = pasteboard.changeCount
    }

    /// Whether the pasteboard holds something to import: files, or a picture.
    static func canPaste(_ pasteboard: NSPasteboard = .general) -> Bool {
        guard pasteboard.changeCount != ownChangeCount else { return false }
        return !fileURLs(pasteboard).isEmpty || picture(pasteboard) != nil
    }

    /// Imports what the pasteboard holds into the library, and into album `albumID` too; `viewOnly` is the name of an
    /// album the account may only view, which takes nothing. Says whether anything was taken.
    @discardableResult
    static func paste(into queue: UploadQueue, albumID: String?, viewOnly: String?, pasteboard: NSPasteboard = .general) -> Bool {
        guard canPaste(pasteboard) else { return false }
        if let viewOnly {
            queue.lastError = UploadDropModifier.viewOnlyRefusal(viewOnly)
            return false
        }
        // Finder's Copy carries each file's icon as a picture too: the files come first. Photos' Copy carries its JPEG
        // rendering (without the date taken or the place) as a picture and as a file of its library's under an
        // internal name: taken as the picture, named as a paste.
        let fromPhotos = pasteboard.types?.contains(NSPasteboard.PasteboardType("com.apple.photos.object-reference.asset")) == true
        let files = fromPhotos ? [] : fileURLs(pasteboard)
        if !files.isEmpty {
            queue.enqueue(files, albumID: albumID)
            return true
        }
        guard let type = picture(pasteboard), let data = pasteboard.data(forType: NSPasteboard.PasteboardType(type.identifier)) else {
            return false
        }
        do {
            queue.enqueue([try save(data, type: type)], albumID: albumID)
            return true
        } catch {
            queue.lastError = error.localizedDescription
            return false
        }
    }

    // MARK: What the pasteboard holds

    /// The picture formats taken as they come, in this order; TIFF, as AppKit copies a picture, is saved as PNG.
    private static let kept: [UTType] = [.png, .jpeg, .heic, .gif]

    private static func fileURLs(_ pasteboard: NSPasteboard) -> [URL] {
        pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    private static func picture(_ pasteboard: NSPasteboard) -> UTType? {
        let available = Set((pasteboard.types ?? []).map(\.rawValue))
        return (kept + [.tiff]).first { available.contains($0.identifier) }
    }

    // MARK: A pasted picture as a file

    /// Where pasted pictures wait for their import, each in a folder of its own: kept a day, so Retry Failed still
    /// finds them, then removed at a later paste; macOS empties the temporary folder too.
    private static let root = FileManager.default.temporaryDirectory.appendingPathComponent("Pasted", isDirectory: true) // Untranslated: a folder in the cache

    static func save(_ data: Data, type: UTType, now: Date = Date()) throws -> URL {
        prune(now: now)
        let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = pictureName(at: now)
        guard type == .tiff else {
            let file = folder.appendingPathComponent(name).appendingPathExtension(type.preferredFilenameExtension ?? "png")
            try data.write(to: file)
            return file
        }
        let file = folder.appendingPathComponent(name).appendingPathExtension("png")
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let destination = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        CGImageDestinationAddImageFromSource(destination, source, 0, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return file
    }

    /// "Pasted Image 2026-12-13 at 15.04.22", as macOS names a screenshot, at the Mac's time.
    static func pictureName(at date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        let day = format.string(from: date)
        format.dateFormat = "HH.mm.ss"
        let time = format.string(from: date)
        return tr("Pasted Image {date} at {time}", ["date": day, "time": time], comment: "The name a picture pasted into Verso (a screenshot, an image copied in a browser) is imported under, as macOS names a screenshot, without its extension. {date} is like 2026-12-13, {time} like 15.04.22. Keep the name free of / and :.")
    }

    private static func prune(now: Date) {
        let fm = FileManager.default
        guard let folders = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.creationDateKey]) else { return }
        for folder in folders {
            guard let created = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate,
                  created < now.addingTimeInterval(-24 * 60 * 60) else { continue }
            try? fm.removeItem(at: folder)
        }
    }
}

extension AssetGridModel {
    /// Paste on this page or on its open photo: into the album whose page it is (refused where the account may only
    /// view it, as its page refuses a drop), else into the library. An album not read yet is left to the server.
    func pasteImport(session: LibrarySession) {
        let albumID = source.albumID
        let album = albumID.flatMap { session.albumActions.details[$0] }
        let viewOnly = album.flatMap { $0.canEdit(session.user?.id) ? nil : $0.albumName }
        PasteImport.paste(into: session.upload, albumID: albumID, viewOnly: viewOnly)
    }
}
