// Offline checks of the grid/viewer drag payload (issues #44, #51), through real NSItemProviders.
// Run by scripts/check-integration.py ('original-drag'). URLProtocol fixtures only; no app launch, no network.
// What a receiver negotiates before the drop (advertised type, suggested name: the Finder names its file from it)
// is checked here; the Finder and other apps themselves still need a manual drop.
import AppKit
import Foundation
import ImageIO
import Synchronization
import UniformTypeIdentifiers

/// Fixture server. `assets/{id}` answers the details (name and kind), `assets/{id}/original` the bytes.
final class OriginalFixtureProtocol: URLProtocol, @unchecked Sendable {
    static let held = Mutex<OriginalFixtureProtocol?>(nil)
    static let stalled = Mutex<[OriginalFixtureProtocol]>([])
    static let detailRequests = Mutex<[String]>([])
    /// The bytes of `real`, a HEIC photo made by the check (`heicFixture`), for the drags with Option held.
    static let realHEIC = Mutex(Data())
    static let details: [String: (type: String, name: String)] = [
        "a": ("IMAGE", "IMG_0001.HEIC"), "b": ("IMAGE", "IMG_0001.HEIC"), "held": ("IMAGE", "IMG_0001.HEIC"),
        "v": ("VIDEO", "MOV_0002.MOV"), "raw": ("IMAGE", "DSC_0003.NEF"), "audio": ("AUDIO", "voice.m4a"),
        "path": ("IMAGE", "../../Escape.JPG"),
        "p1": ("IMAGE", "P1.JPG"), "p2": ("IMAGE", "P2.JPG"), "p3": ("IMAGE", "P3.JPG"), "p4": ("IMAGE", "P4.JPG"),
        "jpg": ("IMAGE", "A.jpg"), "JPG": ("IMAGE", "A.JPG"), "jpeg": ("IMAGE", "A.jpeg"), "heic": ("IMAGE", "A.heic"), "heif": ("IMAGE", "A.heif"),
        "png": ("IMAGE", "A.png"), "gif": ("IMAGE", "A.gif"), "webp": ("IMAGE", "A.webp"), "tif": ("IMAGE", "A.tif"), "TIFF": ("IMAGE", "A.TIFF"),
        "mov": ("VIDEO", "A.mov"), "MP4": ("VIDEO", "A.MP4"), "mismatch": ("IMAGE", "Clip.mov"), "other": ("OTHER", "Sidecar.jpg"),
        "real": ("IMAGE", "IMG_0005.HEIC"),
    ]
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        if url.lastPathComponent == "original" {
            let id = url.deletingLastPathComponent().lastPathComponent
            if id == "held" { Self.held.withLock { $0 = self }; return }
            respond(id: id)
        } else {
            let id = url.lastPathComponent
            Self.detailRequests.withLock { $0.append(id) }
            if id == "slow" { Self.stalled.withLock { $0.append(self) }; return }
            let reply = { [self] in
                guard let detail = Self.details[id] else { return send(status: 404, headers: [:], body: Data()) }
                let json: [String: Any] = ["id": id, "type": detail.type, "originalFileName": detail.name, "fileCreatedAt": "2024-01-01T00:00:00.000Z",
                                           "localDateTime": "2024-01-01T00:00:00.000Z", "isFavorite": false, "isTrashed": false]
                send(status: 200, headers: ["Content-Type": "application/json"], body: try! JSONSerialization.data(withJSONObject: json))
            }
            // Multi-item drags: the details of several items take one round trip, not one each.
            if id.hasPrefix("p") { DispatchQueue.global().asyncAfter(deadline: .now() + 0.4, execute: reply) } else { reply() }
        }
    }
    func respond(id: String) {
        let failed = id == "missing"
        let name = Self.details[id]?.name ?? "Unknown.bin"
        let body = id == "real" ? Self.realHEIC.withLock { $0 } : Data("original-\(id)".utf8)
        send(status: failed ? 404 : 200, headers: failed ? [:] : ["Content-Disposition": "attachment; filename=\"\(name)\""], body: body)
    }
    func send(status: Int, headers: [String: String], body: Data) {
        client!.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!,
                            cacheStoragePolicy: .notAllowed)
        client!.urlProtocol(self, didLoad: body)
        client!.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main struct OriginalDragChecks {
    static func provider(_ item: OriginalTransfer) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.register(item)
        return provider
    }

    /// The bytes and name a receiver gets by loading the advertised type. `whileOpen` runs while the receiver
    /// still holds the file, as a receiver reading it later would.
    static func file(_ provider: NSItemProvider, whileOpen: @escaping @Sendable () -> Void = {}) async -> Result<(String, Data), Error> {
        await withCheckedContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: provider.registeredTypeIdentifiers[0]) { url, error in
                whileOpen()
                if let url, let data = try? Data(contentsOf: url) { continuation.resume(returning: .success((url.lastPathComponent, data))) }
                else { continuation.resume(returning: .failure(error ?? CocoaError(.fileReadUnknown))) }
            }
        }
    }

    /// What a receiver in another app is handed: the drag pasteboard carries the advertised type's bytes but not the
    /// suggested name, so its provider is unnamed data of that type (as built by UIKit for Mac Catalyst apps such
    /// as WhatsApp), and the file it asks for is named by the type alone. Returns that file's extension and bytes.
    static func received(_ provider: NSItemProvider) async -> (type: String, fileExtension: String, bytes: Data)? {
        let type = provider.registeredTypeIdentifiers[0]
        let data: Data? = await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: type) { data, _ in continuation.resume(returning: data) }
        }
        guard let data else { return nil }
        let receiver = NSItemProvider()
        receiver.registerDataRepresentation(forTypeIdentifier: type, visibility: .all) { completion in completion(data, nil); return nil }
        return await withCheckedContinuation { continuation in
            _ = receiver.loadInPlaceFileRepresentation(forTypeIdentifier: UTType.data.identifier) { url, _, _ in
                continuation.resume(returning: url.flatMap { url in (try? Data(contentsOf: url)).map { (type, url.pathExtension, $0) } })
            }
        }
    }

    /// A small HEIC as a camera writes one: Display P3, turned by its orientation (6, a quarter to the right), with the
    /// time it was taken in its EXIF.
    static func heicFixture() -> Data {
        let context = CGContext(data: nil, width: 32, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 32, height: 16))
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, UTType.heic.identifier as CFString, 1, nil)!
        let properties: [CFString: Any] = [kCGImagePropertyOrientation: 6,
                                           kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2024:05:06 07:08:09"]]
        CGImageDestinationAddImage(destination, context.makeImage()!, properties as CFDictionary)
        precondition(CGImageDestinationFinalize(destination), "This Mac writes HEIC")
        return data as Data
    }

    /// That a file is the fixture's JPEG: its size, orientation, time taken and colour profile kept.
    static func isFixtureJPEG(_ bytes: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              CGImageSourceGetType(source) as String? == UTType.jpeg.identifier,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return false }
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        return image.width == 32 && image.height == 16 && properties[kCGImagePropertyOrientation] as? Int == 6
            && exif?[kCGImagePropertyExifDateTimeOriginal] as? String == "2024:05:06 07:08:09"
            && properties[kCGImagePropertyProfileName] as? String == "Display P3"
    }

    static func albumIDs(_ provider: NSItemProvider) async -> [String]? {
        await withCheckedContinuation { continuation in
            _ = provider.loadTransferable(type: AlbumAssetTransfer.self) { continuation.resume(returning: try? $0.get().ids) }
        }
    }

    static func main() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("original-drag-test-" + UUID().uuidString, isDirectory: true)
        let lockedRoot = root.appendingPathComponent("Locked", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [OriginalFixtureProtocol.self]
        let session = URLSession(configuration: configuration)
        let server = URL(string: "https://fixture.invalid/api")!
        let client = ImmichClient(serverURL: server, apiURL: server, credential: nil, session: session, transferRoot: root)
        let lockedClient = ImmichClient(serverURL: server, apiURL: server, credential: nil, session: session, transferRoot: lockedRoot)
        let image = UTType.image.identifier, movie = UTType.movie.identifier, data = UTType.data.identifier
        let marker = UTType.immichOriginalDrag.identifier, ids = UTType.albumAssetIDs.identifier
        let fileURL = UTType.fileURL.identifier

        // Cells and the viewer build items all the time; only a drag reads the details.
        _ = (0..<100).map { _ in OriginalTransfer(id: "a", client: client, albumIDs: ["a"]) }
        precondition(OriginalFixtureProtocol.detailRequests.withLock { $0.isEmpty }, "Building drag items must not request details")

        // Grid photo: the original first, advertised in its own format under its real name (receivers such as the
        // Finder name the file from it before the download), then the in-app marker and album IDs. Never JSON alone.
        let heic = UTType.heic.identifier
        let grid = provider(OriginalTransfer(id: "a", client: client, albumIDs: ["a"]))
        precondition(grid.registeredTypeIdentifiers == [heic, fileURL, marker, ids], "\(grid.registeredTypeIdentifiers)")
        precondition(grid.suggestedName == "IMG_0001.HEIC", "\(grid.suggestedName ?? "nil")")
        precondition(grid.hasItemConformingToTypeIdentifier(image) && grid.hasItemConformingToTypeIdentifier(data))
        precondition(!grid.hasItemConformingToTypeIdentifier(movie) && !grid.hasItemConformingToTypeIdentifier(UTType.jpeg.identifier),
                     "A HEIC is not advertised as a movie or a JPEG")
        precondition(UploadDropPolicy.isInternal([grid], pasteboard: .withUniqueName()), "Upload targets reject grid drags")
        // The receiver's file outlives the app's cached original, which expires.
        guard case .success(let (name, bytes)) = await file(grid, whileOpen: { MacTransferCache.prune(root: root, now: .distantFuture) }) else {
            preconditionFailure("Grid drag must export the original")
        }
        precondition(name == "IMG_0001.HEIC" && bytes == Data("original-a".utf8), "Original bytes with the real filename, got \(name)")
        let gridIDs = await albumIDs(grid)
        precondition(gridIDs == ["a"], "Album rows still read the asset IDs")

        // Each kind under its own type and name, bytes unchanged: videos, RAW (no exact type: its kind), and others
        // as plain data.
        for (id, type, expected) in [("v", UTType.quickTimeMovie.identifier, "MOV_0002.MOV"), ("raw", image, "DSC_0003.NEF"), ("audio", data, "voice.m4a"),
                                     ("path", UTType.jpeg.identifier, "Escape.JPG")] {
            let item = provider(OriginalTransfer(id: id, client: client, albumIDs: [id]))
            precondition(item.registeredTypeIdentifiers == [type, fileURL, marker, ids], "\(id): \(item.registeredTypeIdentifiers)")
            precondition(item.suggestedName == expected, "\(id): \(item.suggestedName ?? "nil")")
            guard case .success(let (_, bytes)) = await file(item) else { preconditionFailure("\(id) must export") }
            precondition(bytes == Data("original-\(id)".utf8))
        }

        // Every exact format has its own representation, whatever the case of the extension, and keeps its name
        // (no extension added or replaced). An extension of the other kind, or on another kind of asset, is not used.
        let formats: [(String, UTType)] = [("jpg", .jpeg), ("JPG", .jpeg), ("jpeg", .jpeg), ("heic", .heic), ("heif", .heif), ("png", .png), ("gif", .gif),
                                           ("webp", .webP), ("tif", .tiff), ("TIFF", .tiff), ("mov", .quickTimeMovie), ("MP4", .mpeg4Movie)]
        precondition(Set(formats.map(\.1)) == Set(OriginalFile.formats), "Every advertised format is checked")
        for (id, type) in formats {
            let item = provider(OriginalTransfer(id: id, client: client, albumIDs: [id]))
            precondition(item.registeredTypeIdentifiers == [type.identifier, fileURL, marker, ids], "\(id): \(item.registeredTypeIdentifiers)")
            guard case .success(let (name, bytes)) = await file(item) else { preconditionFailure("\(id) must export") }
            precondition(name == "A.\(id)" && bytes == Data("original-\(id)".utf8), "\(id): \(name)")
            // A receiver in another app (WhatsApp) gets the type's bytes without the name: the original, untouched,
            // in a file whose extension is still that format's. Image receivers take it as an image.
            guard let other = await received(item) else { preconditionFailure("\(id) must reach a data receiver") }
            precondition(other.bytes == bytes && UTType(filenameExtension: other.fileExtension) == type, "\(id): .\(other.fileExtension)")
            precondition(item.canLoadObject(ofClass: NSImage.self) == type.conforms(to: .image), "\(id): image receivers")
        }
        for (id, type) in [("mismatch", image), ("other", data)] {
            let item = provider(OriginalTransfer(id: id, client: client))
            precondition(item.registeredTypeIdentifiers == [type, fileURL, marker], "\(id): \(item.registeredTypeIdentifiers)")
        }
        // Known limit: a kind has no extension, so a data receiver's file has none either (RAW, other video formats).
        let rawReceived = await received(provider(OriginalTransfer(id: "raw", client: client)))
        precondition(rawReceived?.bytes == Data("original-raw".utf8) && UTType(filenameExtension: rawReceived!.fileExtension)?.conforms(to: .image) != true)

        // Details unavailable: generic data named after the asset, never a guessed type; the file still arrives.
        let unknown = provider(OriginalTransfer(id: "nodetails", client: client, albumIDs: ["nodetails"]))
        precondition(unknown.registeredTypeIdentifiers == [data, fileURL, marker, ids] && unknown.suggestedName == "nodetails")
        guard case .success = await file(unknown) else { preconditionFailure("The original must still export") }

        // Details too slow: the drag starts after the timeout, with the fallback.
        let slowStart = Date()
        let slowItem = OriginalTransfer(id: "slow", client: client)
        let slow = provider(slowItem)
        let waited = Date().timeIntervalSince(slowStart)
        precondition(slow.registeredTypeIdentifiers == [data, fileURL, marker] && slow.suggestedName == "slow")
        precondition(waited >= OriginalFile.timeout * 0.9 && waited < OriginalFile.timeout + 0.5, "Waited \(waited)s")

        // A response after the deadline cannot change the type/name between representation conditions.
        let lateJSON: [String: Any] = ["id": "slow", "type": "IMAGE", "originalFileName": "LATE.JPG",
            "fileCreatedAt": "2024-01-01T00:00:00.000Z", "localDateTime": "2024-01-01T00:00:00.000Z",
            "isFavorite": false, "isTrashed": false]
        OriginalFixtureProtocol.stalled.withLock { $0.removeFirst() }.send(status: 200,
            headers: ["Content-Type": "application/json"], body: try JSONSerialization.data(withJSONObject: lateJSON))
        try await Task.sleep(for: .milliseconds(100))
        precondition(slowItem.file.resolved == .init(name: "slow", type: .data))
        let late = provider(slowItem)
        precondition(late.registeredTypeIdentifiers == [data, fileURL, marker] && late.suggestedName == "slow")

        // A multi-item drag reads every item's details at once (one 0.4 s round trip, not four).
        let batchStart = Date()
        let batch = ["p1", "p2", "p3", "p4"].map { OriginalTransfer(id: $0, client: client, albumIDs: [$0]) }
        batch.forEach { $0.file.start() }
        let names = batch.map { provider($0).suggestedName }
        let batchTime = Date().timeIntervalSince(batchStart)
        precondition(names == ["P1.JPG", "P2.JPG", "P3.JPG", "P4.JPG"], "\(names)")
        precondition(batchTime < 1, "Details of a multi-item drag took \(batchTime)s")

        // Duplicate original filenames from a multi-item drag stay separate files.
        guard case .success(let (otherName, otherBytes)) = await file(provider(OriginalTransfer(id: "b", client: client, albumIDs: ["b"]))) else {
            preconditionFailure("Second item must export")
        }
        precondition(otherName == name && otherBytes == Data("original-b".utf8))
        guard case .success = await file(provider(OriginalTransfer(id: "a", client: client))) else { preconditionFailure("Again") }
        let cached = (fm.enumerator(at: root.appendingPathComponent("Drags"), includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
            .filter { $0.lastPathComponent == "IMG_0001.HEIC" }
        let cachedBytes = Set(try cached.map { try Data(contentsOf: $0) })
        precondition(cachedBytes == [Data("original-a".utf8), Data("original-b".utf8)], "Same-named originals must not overwrite each other")

        // One drag's names are decided together, in its order: a name an earlier original has, whatever its case, gets
        // a number before its extension, as the Finder numbers a copy; the type stays.
        let named = OriginalDrag.named([.init(name: "IMG_0001.HEIC", type: .heic), .init(name: "img_0001.heic", type: .heic),
                                        .init(name: "IMG_0001.HEIC", type: .heic), .init(name: "Other.JPG", type: .jpeg),
                                        .init(name: "IMG_0001 2.HEIC", type: .heic), .init(name: "Notes", type: .data),
                                        .init(name: "notes", type: .data)])
        precondition(named.map(\.resolved.name) == ["IMG_0001.HEIC", "img_0001 2.heic", "IMG_0001 3.HEIC", "Other.JPG",
                                                     "IMG_0001 2 2.HEIC", "Notes", "notes 2"], "\(named.map(\.resolved.name))")
        precondition(named.map(\.renamed) == [false, true, true, false, true, false, true])
        precondition(named.map(\.resolved.type) == [.heic, .heic, .heic, .jpeg, .heic, .data, .data])

        // Through the items a receiver gets: the second original of a name is suggested, and saved, numbered; the
        // details are read once for the whole drag; one without details is named after its asset.
        let requestsBefore = OriginalFixtureProtocol.detailRequests.withLock { $0.count }
        let together = OriginalDrag(ids: ["b", "a", "nodetails", "v"], client: client)
        together.start()
        let togetherItems = ["b", "a", "nodetails", "v"].enumerated().map { position, id in
            provider(OriginalTransfer(id: id, client: client, albumIDs: [id], file: together.file(at: position)))
        }
        precondition(togetherItems.map(\.suggestedName) == ["IMG_0001.HEIC", "IMG_0001 2.HEIC", "nodetails", "MOV_0002.MOV"],
                     "\(togetherItems.map(\.suggestedName))")
        precondition(togetherItems.map { $0.registeredTypeIdentifiers[0] } == [heic, heic, data, UTType.quickTimeMovie.identifier])
        let requestsMade = OriginalFixtureProtocol.detailRequests.withLock { $0.count } - requestsBefore
        precondition(requestsMade == 4, "One details request per original in a drag, got \(requestsMade)")
        guard case .success(let (firstName, firstBytes)) = await file(togetherItems[0]),
              case .success(let (secondName, secondBytes)) = await file(togetherItems[1]) else {
            preconditionFailure("Both same-named originals must export")
        }
        precondition(firstName == "IMG_0001.HEIC" && firstBytes == Data("original-b".utf8), firstName)
        precondition(secondName == "IMG_0001 2.HEIC" && secondBytes == Data("original-a".utf8), "The numbered original is saved under its number: \(secondName)")
        precondition(together.file(at: 0).renamed == nil && together.file(at: 1).renamed == "IMG_0001 2.HEIC")

        // A large drag waits no longer than a small one, and stops reading details once its names are decided.
        let large = (0..<100).map { "p-large-\($0)" }
        let largeStart = Date()
        let largeDrag = OriginalDrag(ids: large, client: client)
        largeDrag.start()
        let largeNames = large.indices.map { largeDrag.file(at: $0).resolved.name }
        let largeTime = Date().timeIntervalSince(largeStart)
        precondition(largeNames == large && largeTime < OriginalFile.timeout + 0.5, "A large drag waited \(largeTime)s")
        try await Task.sleep(for: .seconds(1))
        let largeRequests = OriginalFixtureProtocol.detailRequests.withLock { $0.filter { $0.hasPrefix("p-large-") }.count }
        precondition(largeRequests < large.count, "Details are read \(OriginalDrag.concurrentLookups) at a time, and no more once decided: \(largeRequests)")

        // A container drag delivers one item per asset; album drops add each ID once, in order.
        precondition(AlbumAssetTransfer.mergedIDs([.init(ids: ["a", "b"]), .init(ids: ["b", "c"]), .init(ids: ["a"])]) == ["a", "b", "c"])

        // Viewer and Locked Folder items: file and marker only, no album IDs.
        let locked = provider(OriginalTransfer(id: "a", client: lockedClient))
        precondition(locked.registeredTypeIdentifiers == [heic, fileURL, marker], "\(locked.registeredTypeIdentifiers)")
        let lockedIDs = await albumIDs(locked)
        precondition(lockedIDs == nil)
        precondition(UploadDropPolicy.isInternal([locked], pasteboard: .withUniqueName()))

        // A failed download fails the drag rather than handing over anything else.
        guard case .failure = await file(provider(OriginalTransfer(id: "missing", client: client, albumIDs: ["missing"]))) else {
            preconditionFailure("A failed download must not succeed")
        }

        // Locking during a download: the revoked directory is never recreated and the drag fails.
        let heldProvider = provider(OriginalTransfer(id: "held", client: lockedClient))
        let pending = Task { await file(heldProvider) }
        while OriginalFixtureProtocol.held.withLock({ $0 == nil }) { try await Task.sleep(for: .milliseconds(10)) }
        MacTransferCache.discard(root: lockedRoot)
        OriginalFixtureProtocol.held.withLock { $0 }!.respond(id: "held")
        guard case .failure = await pending.value else { preconditionFailure("Locked drag must fail after locking") }
        precondition(!fm.fileExists(atPath: lockedRoot.path), "Locked transfer root must stay deleted")

        // The collection view's grid drags promised files (OriginalFilePromise): the promise first, then the in-app
        // marker and the photo's ID for album drops; the file named as its drag names it, numbered with the drag's
        // others, and written where the receiver asks with the original's bytes. A Locked Folder photo has no ID.
        let promisedDrag = OriginalDrag(ids: ["b", "a"], client: client)
        promisedDrag.start()
        let promises = ["b", "a"].enumerated().map { position, id in
            OriginalFilePromise(id: id, file: promisedDrag.file(at: position), client: client, albumIDs: [id])
        }
        let pasteboard = NSPasteboard.withUniqueName()
        let promiseTypes = promises[1].writableTypes(for: pasteboard).map(\.rawValue)
        precondition(promiseTypes.first.map { $0 != marker && $0 != ids } == true && promiseTypes.contains(marker) && promiseTypes.contains(ids),
                     "The promise first, then the marker and the IDs: \(promiseTypes)")
        precondition(promises.map(\.fileType) == [heic, heic], "\(promises.map(\.fileType))")
        let promisedNames = promises.map { $0.filePromiseProvider($0, fileNameForType: $0.fileType) }
        precondition(promisedNames == ["IMG_0001.HEIC", "IMG_0001 2.HEIC"], "\(promisedNames)")
        let promisedIDs = (promises[1].pasteboardPropertyList(forType: .init(ids)) as? Data)
            .flatMap { try? JSONDecoder().decode(AlbumAssetTransfer.self, from: $0).ids }
        precondition(promisedIDs == ["a"], "Album rows read the photo's ID: \(String(describing: promisedIDs))")
        let dropped = root.appendingPathComponent("Dropped", isDirectory: true)
        try fm.createDirectory(at: dropped, withIntermediateDirectories: true)
        for (promise, name) in zip(promises, promisedNames) {
            let error: Error? = await withCheckedContinuation { continuation in
                promise.filePromiseProvider(promise, writePromiseTo: dropped.appendingPathComponent(name)) { continuation.resume(returning: $0) }
            }
            precondition(error == nil, "\(name): \(String(describing: error))")
        }
        let droppedBytes = try promisedNames.map { try Data(contentsOf: dropped.appendingPathComponent($0)) }
        precondition(droppedBytes == [Data("original-b".utf8), Data("original-a".utf8)], "The numbered original is written under its number")
        let lockedPromise = OriginalFilePromise(id: "a", file: OriginalFile(id: "a", client: client), client: client, albumIDs: nil)
        let lockedTypes = lockedPromise.writableTypes(for: pasteboard).map(\.rawValue)
        precondition(lockedTypes.contains(marker) && !lockedTypes.contains(ids), "\(lockedTypes)")
        let missingPromise = OriginalFilePromise(id: "missing", file: OriginalFile(id: "missing", client: client), client: client,
                                                 albumIDs: ["missing"])
        let missingError: Error? = await withCheckedContinuation { continuation in
            missingPromise.filePromiseProvider(missingPromise, writePromiseTo: dropped.appendingPathComponent("missing")) {
                continuation.resume(returning: $0)
            }
        }
        precondition(missingError != nil, "A failed download fails the promise")

        // An app that takes no promises asks for the files' addresses: all of the drag's, once every one is there, or none.
        func written(_ ids: [String], timeout: TimeInterval = 5) -> (pasteboard: NSPasteboard, items: [OriginalDragItem], files: OriginalDragFiles) {
            let drag = OriginalDrag(ids: ids, client: client)
            let files = OriginalDragFiles(ids: ids, drag: drag, client: client, asJPEG: false, timeout: timeout)
            let items = ids.enumerated().map { position, id in
                OriginalDragItem(promise: OriginalFilePromise(id: id, file: drag.file(at: position), client: client, albumIDs: [id], files: files),
                                 files: files)
            }
            let pasteboard = NSPasteboard.withUniqueName()
            precondition(pasteboard.writeObjects(items))
            return (pasteboard, items, files)
        }
        func addresses(_ pasteboard: NSPasteboard) -> [URL] {
            (pasteboard.pasteboardItems ?? []).compactMap { $0.string(forType: .fileURL).flatMap(URL.init(string:)) }
        }
        let whole = written(["b", "a"])
        precondition(whole.items[0].writableTypes(for: whole.pasteboard).last == .fileURL, "The address comes after the promise")
        precondition(!whole.files.wasAsked && !whole.files.serves(["b", "a"], asJPEG: false), "Nothing is downloaded before an app asks")
        let wholeFiles = addresses(whole.pasteboard)
        precondition(wholeFiles.map(\.lastPathComponent) == ["IMG_0001.HEIC", "IMG_0001 2.HEIC"], "\(wholeFiles)")
        let wholeBytes = try wholeFiles.map { try Data(contentsOf: $0) }
        precondition(wholeBytes == [Data("original-b".utf8), Data("original-a".utf8)], "The files are the originals")
        precondition(whole.files.wasAsked && whole.files.serves(["b", "a"], asJPEG: false), "The same photos dragged again have their files")
        precondition(!whole.files.serves(["a", "b"], asJPEG: false) && !whole.files.serves(["b", "a"], asJPEG: true))
        let shared = dropped.appendingPathComponent("shared")
        let sharedError: Error? = await withCheckedContinuation { continuation in
            whole.items[1].promise.filePromiseProvider(whole.items[1].promise, writePromiseTo: shared) { continuation.resume(returning: $0) }
        }
        precondition(sharedError == nil && (try? Data(contentsOf: shared)) == Data("original-a".utf8), "The promise takes the file already there")
        let partial = written(["a", "missing"])
        precondition(addresses(partial.pasteboard).isEmpty, "One original missing: no address, rather than part of the drag")
        let tooLate = written(["a", "held"], timeout: 0.5)
        let asked = Date()
        precondition(addresses(tooLate.pasteboard).isEmpty && Date().timeIntervalSince(asked) < 2, "The wait has a limit, for the whole drag")
        precondition(tooLate.files.serves(["a", "held"], asJPEG: false), "What came too late still comes, for the next drag")
        tooLate.files.cancel()
        precondition(!tooLate.files.serves(["a", "held"], asJPEG: false), "Nothing comes from a drag that was cancelled")

        // ⌘C: the originals in the selection's order, under their own names, those of one name numbered; all or none.
        let clipboard = root.appendingPathComponent("Clipboard", isDirectory: true)
        let copied = try await OriginalFiles.download(["b", "v", "a", "p1", "p2", "p3"], client: client, to: clipboard)
        precondition(copied.map(\.lastPathComponent) == ["IMG_0001.HEIC", "MOV_0002.MOV", "IMG_0001 2.HEIC", "P1.JPG", "P2.JPG", "P3.JPG"], "\(copied)")
        let copiedBytes = try copied.map { try Data(contentsOf: $0) }
        precondition(copiedBytes == ["b", "v", "a", "p1", "p2", "p3"].map { Data("original-\($0)".utf8) } && copied.allSatisfy { $0.path.hasPrefix(clipboard.path) })
        do {
            _ = try await OriginalFiles.download(["a", "missing"], client: client, to: clipboard.appendingPathComponent("failed"))
            preconditionFailure("A copy with an original missing must fail")
        } catch {}

        // A drag started with Option held (`asJPEG`): a HEIC, HEIF, HIF or AVIF original is named, advertised and
        // written as its JPEG, its metadata and colour profile kept, and the HEIC beside it goes; every other original
        // goes as it is; the names are numbered after the conversion.
        precondition(["a.HEIC", "a.heif", "a.hif", "a.avif"].allSatisfy(JPEGConversion.converts), "HEIC, HEIF, HIF and AVIF convert")
        precondition(!["a.jpg", "a.png", "a.NEF", "a.mov", "a"].contains(where: JPEGConversion.converts), "Nothing else converts")
        OriginalFixtureProtocol.realHEIC.withLock { $0 = heicFixture() }
        let jpegItem = provider(OriginalTransfer(id: "real", client: client, albumIDs: ["real"], asJPEG: true))
        precondition(jpegItem.registeredTypeIdentifiers == [UTType.jpeg.identifier, fileURL, marker, ids], "\(jpegItem.registeredTypeIdentifiers)")
        precondition(jpegItem.suggestedName == "IMG_0005.jpg", "\(jpegItem.suggestedName ?? "nil")")
        guard case .success(let (jpegName, jpegBytes)) = await file(jpegItem) else { preconditionFailure("The JPEG must export") }
        precondition(jpegName == "IMG_0005.jpg" && isFixtureJPEG(jpegBytes), "A JPEG with the HEIC's metadata: \(jpegName)")
        let heicItem = provider(OriginalTransfer(id: "real", client: client))
        guard case .success(let (heicName, heicBytes)) = await file(heicItem) else { preconditionFailure("The HEIC must export") }
        precondition(heicName == "IMG_0005.HEIC" && heicBytes == OriginalFixtureProtocol.realHEIC.withLock { $0 }, "Without Option, the original")
        for (id, expected) in [("raw", "DSC_0003.NEF"), ("png", "A.png"), ("v", "MOV_0002.MOV"), ("jpg", "A.jpg")] {
            let item = provider(OriginalTransfer(id: id, client: client, asJPEG: true))
            precondition(item.suggestedName == expected, "\(id) stays as it is with Option held: \(item.suggestedName ?? "nil")")
            guard case .success(let (_, bytes)) = await file(item) else { preconditionFailure("\(id) must export") }
            precondition(bytes == Data("original-\(id)".utf8))
        }
        let convertedNames = OriginalDrag.named([OriginalFile.asJPEG(.init(name: "A.heic", type: .heic)), .init(name: "A.jpg", type: .jpeg),
                                                 OriginalFile.asJPEG(.init(name: "B.avif", type: .image)),
                                                 OriginalFile.asJPEG(.init(name: "C.NEF", type: .image))])
        precondition(convertedNames.map(\.resolved.name) == ["A.jpg", "A 2.jpg", "B.jpg", "C.NEF"], "\(convertedNames.map(\.resolved.name))")
        precondition(convertedNames.map(\.resolved.converts) == [true, false, true, false])
        let promisedJPEGDrag = OriginalDrag(ids: ["real", "a"], client: client, asJPEG: true)
        promisedJPEGDrag.start()
        let jpegPromises = ["real", "a"].enumerated().map { position, id in
            OriginalFilePromise(id: id, file: promisedJPEGDrag.file(at: position), client: client, albumIDs: [id])
        }
        precondition(jpegPromises.map(\.fileType) == [UTType.jpeg.identifier, UTType.jpeg.identifier], "\(jpegPromises.map(\.fileType))")
        let jpegPromisedNames = jpegPromises.map { $0.filePromiseProvider($0, fileNameForType: $0.fileType) }
        precondition(jpegPromisedNames == ["IMG_0005.jpg", "IMG_0001.jpg"], "\(jpegPromisedNames)")
        let promisedJPEG = dropped.appendingPathComponent(jpegPromisedNames[0])
        let jpegError: Error? = await withCheckedContinuation { continuation in
            jpegPromises[0].filePromiseProvider(jpegPromises[0], writePromiseTo: promisedJPEG) { continuation.resume(returning: $0) }
        }
        let promisedBytes = (try? Data(contentsOf: promisedJPEG)) ?? Data()
        precondition(jpegError == nil && isFixtureJPEG(promisedBytes), "The promised JPEG: \(String(describing: jpegError))")
        // A file that is no picture fails the drag rather than handing over the original under a JPEG's name.
        let brokenError: Error? = await withCheckedContinuation { continuation in
            jpegPromises[1].filePromiseProvider(jpegPromises[1], writePromiseTo: dropped.appendingPathComponent(jpegPromisedNames[1])) {
                continuation.resume(returning: $0)
            }
        }
        precondition(brokenError != nil && !fm.fileExists(atPath: dropped.appendingPathComponent(jpegPromisedNames[1]).path),
                     "A HEIC that cannot be read fails the promise")

        print("Original drag checks passed: exact format or kind and real name before the download, a data receiver's file, original bytes, receiver copy outlives the cache, fallbacks, multi-item details, one drag's names numbered together and its large drags bounded, in-app IDs/marker, duplicates, failure, Locked Folder revocation, the grid's promised files, and JPEGs with Option held")
    }
}
