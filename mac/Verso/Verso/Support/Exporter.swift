import AppKit

/// "Export Unmodified Original" and "Export as JPEG": downloads originals into a folder the user picks, the second
/// with HEIC, HEIF and AVIF photos saved as JPEG (`JPEGConversion`) and every other original as it is.
@MainActor
enum Exporter {
    static func exportOriginals(_ ids: [String], session: LibrarySession?) {
        export(ids, session: session, asJPEG: false)
    }

    static func exportAsJPEG(_ ids: [String], session: LibrarySession?) {
        export(ids, session: session, asJPEG: true)
    }

    private static func export(_ ids: [String], session: LibrarySession?, asJPEG: Bool) {
        guard let session, !ids.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        if asJPEG {
            panel.prompt = tr("Export", comment: "The button of the folder chooser of Export as JPEG…, which saves the chosen photos in the folder chosen.")
            panel.message = tr(one: "Choose a folder for {count} photo. HEIC and AVIF photos are saved as JPEG, others as their originals.", other: "Choose a folder for {count} photos. HEIC and AVIF photos are saved as JPEG, others as their originals.", count: ids.count, comment: "The line at the top of the folder chooser of Export as JPEG…. {count} is how many photos. HEIC and AVIF are photo formats, JPEG the format they are saved in.")
        } else {
            panel.prompt = tr("Export Originals", comment: "The button of the folder chooser that exports the chosen photos' original files to the folder chosen.")
            panel.message = tr(one: "Choose a folder for {count} original file.", other: "Choose a folder for {count} original files.", count: ids.count, comment: "The line at the top of the folder chooser when exporting originals. {count} is how many files.")
        }
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let folder = panel.url else { return }

        Task {
            var saved: [URL] = []
            var failures = 0
            for id in ids {
                do {
                    let asset = try await session.client.asset(id)
                    let (temp, response) = try await session.client.session.download(for: session.client.originalRequest(id))
                    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                        try? FileManager.default.removeItem(at: temp)
                        failures += 1
                        continue
                    }
                    let name = (asset.originalFileName as NSString).lastPathComponent
                    if asJPEG && JPEGConversion.converts(name) {
                        defer { try? FileManager.default.removeItem(at: temp) }
                        let destination = uniqueURL(in: folder, name: JPEGConversion.jpegName(name))
                        try await Task.detached { try JPEGConversion.convert(temp, to: destination) }.value
                        saved.append(destination)
                    } else {
                        let destination = uniqueURL(in: folder, name: name)
                        try FileManager.default.moveItem(at: temp, to: destination)
                        saved.append(destination)
                    }
                } catch {
                    session.handle(error)
                    failures += 1
                }
            }
            await SystemNotifier.completed(title: tr("Export Finished", comment: "The title of the system notification once exporting originals to a folder is done."), body: tr(one: "{count} file exported; {failed} failed.", other: "{count} files exported; {failed} failed.", count: saved.count, ["failed": failures.formatted()], comment: "The text of the system notification once exporting originals is done. {count} is how many files were saved, {failed} how many could not be."))
            if !saved.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(saved) }
            if failures > 0 {
                let alert = NSAlert()
                alert.messageText = tr(one: "{count} item couldn't be exported.", other: "{count} items couldn't be exported.", count: failures, comment: "The message shown after exporting originals when some could not be saved. {count} is how many.")
                alert.runModal()
            }
        }
    }

    private static func uniqueURL(in folder: URL, name: String) -> URL {
        var url = folder.appendingPathComponent(name)
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var n = 1
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) (\(n))").appendingPathExtension(ext)
            n += 1
        }
        return url
    }
}
