import AppKit
import Synchronization
import UniformTypeIdentifiers

/// One photo of a drag out of the Mac's photo grid (`PhotoGridCollectionView`), as AppKit drags files: a promise of its
/// original, which the receiver (Finder, the desktop, Mail, another app) names as the drag starts and asks for as it
/// takes the drop, and nothing is downloaded before then. It carries what `OriginalTransfer` carries for SwiftUI's
/// drags: the original in its own format under Immich's name, numbered with the others of its drag (`OriginalDrag`),
/// then the in-app marker, which keeps the sidebar from uploading it, and its ID for album drops, which a Locked Folder
/// photo has none of. ARCHITECTURE.md, "Verso on the Mac", "Dragging originals out".
final class OriginalFilePromise: NSFilePromiseProvider, NSFilePromiseProviderDelegate, @unchecked Sendable {
    let assetID: String
    let file: OriginalFile
    private let client: ImmichClient
    /// The drag's originals as files, which a file already coming for another app is taken from.
    private let files: OriginalDragFiles?
    /// What it carries besides the promise, by type.
    private let extras: [NSPasteboard.PasteboardType: Data]
    private let writing = OperationQueue()

    /// The original of `id`, at its place in a drag (`file`); `albumIDs` nil for a Locked Folder photo. Reads the
    /// drag's details, waiting for them at most `OriginalFile.timeout` the first time one of its photos asks.
    init(id: String, file: OriginalFile, client: ImmichClient, albumIDs: [String]?, files: OriginalDragFiles? = nil) {
        assetID = id
        self.files = files
        self.file = file
        self.client = client
        var extras: [NSPasteboard.PasteboardType: Data] = [:]
        if let marker = try? JSONEncoder().encode(OriginalDragMarker()) {
            extras[NSPasteboard.PasteboardType(UTType.immichOriginalDrag.identifier)] = marker
        }
        if let albumIDs, let ids = try? JSONEncoder().encode(AlbumAssetTransfer(ids: albumIDs)) {
            extras[NSPasteboard.PasteboardType(UTType.albumAssetIDs.identifier)] = ids
        }
        self.extras = extras
        super.init()
        fileType = file.resolved.type.identifier
        delegate = self
        writing.name = "Verso original drag"
    }

    // MARK: What it carries

    override func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
        // The promise first: the Finder takes the first type it can.
        super.writableTypes(for: pasteboard) + extras.keys.sorted { $0.rawValue < $1.rawValue }
    }

    override func writingOptions(forType type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard) -> NSPasteboard.WritingOptions {
        extras[type] != nil ? [] : super.writingOptions(forType: type, pasteboard: pasteboard)
    }

    override func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        extras[type] ?? super.pasteboardPropertyList(forType: type)
    }

    // MARK: The promise

    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        file.resolved.name
    }

    func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue { writing }

    /// Downloads the original and puts a copy where the receiver asks: the cached original expires after ten minutes.
    /// One numbered in its drag is saved under that name, so the file and its name agree; one dragged with Option
    /// held as JPEG (`OriginalFile.download`) is its JPEG.
    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo url: URL,
                             completionHandler: @escaping (Error?) -> Void) {
        let done = PromiseCompletion(call: completionHandler)
        let (client, id, file, files) = (client, assetID, file, files)
        Task.detached {
            do {
                let original = if let coming = try await files?.file(id) { coming } else {
                    try await file.download(id, client: client)
                }
                try FileManager.default.copyItem(at: original, to: url)
                done.call(nil)
            } catch {
                done.call(error)
            }
        }
    }
}

/// The receiver's completion, called once the original is written, from the task that writes it.
private struct PromiseCompletion: @unchecked Sendable {
    let call: (Error?) -> Void
}

/// One photo of the grid's drag on the pasteboard: its promise (`OriginalFilePromise`), then the address of its file,
/// for an app that takes files but no promises (Telegram). The address is given only when an app asks for it, as it needs
/// the file. Beside the promise rather than in it: AppKit never asks an `NSFilePromiseProvider` for a type of its own
/// that is promised.
final class OriginalDragItem: NSObject, NSPasteboardWriting {
    let promise: OriginalFilePromise
    /// nil for a drag too large to give as files (`OriginalDragFiles.limit`).
    private let files: OriginalDragFiles?

    init(promise: OriginalFilePromise, files: OriginalDragFiles?) {
        self.promise = promise
        self.files = files
    }

    func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
        // The promise first: an app that takes both waits for nothing.
        promise.writableTypes(for: pasteboard) + (files == nil ? [] : [.fileURL])
    }

    func writingOptions(forType type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard) -> NSPasteboard.WritingOptions {
        type == .fileURL ? .promised : promise.writingOptions(forType: type, pasteboard: pasteboard)
    }

    func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        guard type == .fileURL else { return promise.pasteboardPropertyList(forType: type) }
        return (files?.wait()?[promise.assetID] as NSURL?)?.pasteboardPropertyList(forType: .fileURL)
    }
}

/// The originals of one drag as files on disk, for apps that take no promises. They start to come as the drag leaves
/// Verso's window, a few at a time. The app under the pointer is then given all of them or none, so it never takes some
/// of the photos for the whole drag; and since it and Verso stand still while it waits, the wait has a limit. Files that
/// come too late are there for the same photos dragged again.
final class OriginalDragFiles: Sendable {
    /// Photos in a drag given as files: more go as promises only.
    static let limit = 200
    /// How long apps wait for the files, in one drag together.
    static let timeout: TimeInterval = 5
    private static let atOnce = 4

    let ids: [String]
    let asJPEG: Bool
    private let timeout: TimeInterval
    private let client: ImmichClient
    private let drag: OriginalDrag
    private let arrivals = DispatchGroup()
    private struct State {
        var task: Task<Void, Never>?
        var files: [String: URL] = [:]
        var waiting: [String: [CheckedContinuation<URL?, Never>]] = [:]
        var finished = false
        var cancelled = false
        var deadline: Date?
    }
    private let state = Mutex(State())

    init(ids: [String], drag: OriginalDrag, client: ImmichClient, asJPEG: Bool, timeout: TimeInterval = OriginalDragFiles.timeout) {
        self.timeout = timeout
        self.ids = ids
        self.drag = drag
        self.client = client
        self.asJPEG = asJPEG
    }

    /// Whether an app has asked for the files.
    var wasAsked: Bool { state.withLock { $0.deadline != nil } }

    /// Whether these are the files of a drag of `ids`, all still on disk or still coming.
    func serves(_ ids: [String], asJPEG: Bool) -> Bool {
        guard ids == self.ids, asJPEG == self.asJPEG else { return false }
        return state.withLock { state in
            guard state.task != nil, !state.cancelled else { return false }
            return state.finished ? hasAll(state) : true
        }
    }

    private func hasAll(_ state: State) -> Bool {
        ids.allSatisfy { id in state.files[id].map { FileManager.default.fileExists(atPath: $0.path) } ?? false }
    }

    /// Another drag of the same photos: its wait is its own.
    func dragAgain() { state.withLock { $0.deadline = nil } }

    /// Starts the downloads, once.
    func start() {
        state.withLock { state in
            guard state.task == nil else { return }
            arrivals.enter()
            state.task = Task.detached { [self] in
                await withTaskGroup(of: Bool.self) { group in
                    for (position, id) in ids.enumerated() {
                        // One that failed leaves the drag without its files: the rest are not fetched.
                        if position >= Self.atOnce, await group.next() == false { group.cancelAll(); break }
                        group.addTask { await self.fetch(id, position) }
                    }
                }
                let left = self.state.withLock { state in
                    state.finished = true
                    defer { state.waiting = [:] }
                    return state.waiting.values.flatMap { $0 }
                }
                for continuation in left { continuation.resume(returning: nil) }
                arrivals.leave()
            }
        }
    }

    private func fetch(_ id: String, _ position: Int) async -> Bool {
        guard !Task.isCancelled, let file = try? await drag.file(at: position).download(id, client: client) else { return false }
        let waiting = state.withLock { state in
            state.files[id] = file
            return state.waiting.removeValue(forKey: id) ?? []
        }
        for continuation in waiting { continuation.resume(returning: file) }
        return true
    }

    /// The drag ended where nothing took it: what is still coming stops.
    func cancel() {
        state.withLock { state in
            state.cancelled = true
            return state.task
        }?.cancel()
    }

    /// The file of `id` where the downloads were started; nil where they were not, or did not bring it.
    func file(_ id: String) async throws -> URL? {
        let file: URL? = await withCheckedContinuation { continuation in
            let answer: URL?? = state.withLock { state in
                if state.task == nil || state.finished || state.files[id] != nil { return .some(state.files[id]) }
                state.waiting[id, default: []].append(continuation)
                return nil
            }
            if let answer { continuation.resume(returning: answer) }
        }
        try Task.checkCancellation()
        return file.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
    }

    /// Every file by its photo, waited for at most `timeout` in the whole drag; nil when they are not all there by then.
    func wait() -> [String: URL]? {
        start()
        let deadline = state.withLock { state in
            let deadline = state.deadline ?? Date().addingTimeInterval(timeout)
            state.deadline = deadline
            return deadline
        }
        guard arrivals.wait(timeout: .now() + max(0, deadline.timeIntervalSinceNow)) == .success else { return nil }
        return state.withLock { state in hasAll(state) ? state.files : nil }
    }
}

/// Originals downloaded into a folder to stay there (`OriginalClipboard`).
enum OriginalFiles {
    private static let atOnce = 4

    /// The originals in the order of `ids`, a few at a time, each in a folder of its own; one with the name of an earlier
    /// one numbered, as in a drag (`OriginalDrag.named`).
    static func download(_ ids: [String], client: ImmichClient, to folder: URL) async throws -> [URL] {
        var originals: [URL] = try await withThrowingTaskGroup(of: (Int, URL).self) { group in
            var found: [Int: URL] = [:]
            for (position, id) in ids.enumerated() {
                if position >= atOnce, let (done, file) = try await group.next() { found[done] = file }
                group.addTask {
                    let original = try await client.macIntegrationOriginal(id)
                    defer { try? FileManager.default.removeItem(at: original.deletingLastPathComponent()) }
                    // Out of the folder of drags, whose files go after ten minutes.
                    let own = folder.appendingPathComponent(String(position), isDirectory: true)
                    try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
                    let file = own.appendingPathComponent(original.lastPathComponent)
                    try FileManager.default.moveItem(at: original, to: file)
                    return (position, file)
                }
            }
            for try await (done, file) in group { found[done] = file }
            return ids.indices.compactMap { found[$0] }
        }
        let names = OriginalDrag.named(originals.map { .init(name: $0.lastPathComponent, type: .data) })
        for (position, name) in names.enumerated() where name.renamed {
            let numbered = originals[position].deletingLastPathComponent().appendingPathComponent(name.resolved.name)
            try FileManager.default.moveItem(at: originals[position], to: numbered)
            originals[position] = numbered
        }
        return originals
    }
}
