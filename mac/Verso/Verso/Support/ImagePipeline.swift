import CoreGraphics
import Foundation
import ImageIO
#if os(macOS)
import AppKit
#endif

/// Loads and decodes Immich media off the main thread with a memory cache in front of the
/// cached URLSession. Cancelling the calling task cancels the network request, which keeps
/// fast scrolling responsive.
final class ImagePipeline: Sendable {
    let client: ImmichClient
    private let thumbnailSlots: ThumbnailLoadSlots
    // NSCache is thread-safe.
    nonisolated(unsafe) private let cache: NSCache<NSString, CGImage>

    private let evictionLock = NSLock()
    nonisolated(unsafe) private var revisions: [String: Int] = [:]
    nonisolated(unsafe) private var revision = 0
    /// Originals already found to be SDR, so the viewer doesn't download them again.
    nonisolated(unsafe) private var sdrOriginals: Set<String> = []
    /// Previews already found to be SDR, so the iPhone's viewer doesn't decode them again (`hdrPreview`).
    nonisolated(unsafe) private var sdrPreviews: Set<String> = []
    /// Screen-sized pictures already found to be SDR, so the Apple TV doesn't decode them again (`hdrScreenPhoto`).
    nonisolated(unsafe) private var sdrScreenPhotos: Set<String> = []
    /// Photos Immich answers full-size with their preview, having nothing larger (`screenPhoto`).
    nonisolated(unsafe) private var previewOnly: Set<String> = []
    /// The last few HDR photos decoded at screen size, the most recently used last: the open photo and its neighbours,
    /// so they slide as bright as they show and show at once when stepped to.
    nonisolated(unsafe) private var hdrPhotos: [(id: String, image: CGImage)] = []
    private static let hdrPhotoLimit = (count: 4, bytes: 640 << 20)
    /// Lets the kept HDR photos go when macOS runs short of memory.
    private let memoryPressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical])

    /// `cacheLimit` is how much of the decoded pictures are kept, and `loadsAtOnce` how many a grid loads together: less
    /// for an older Apple TV (TVDevice).
    init(client: ImmichClient, cacheLimit: Int = 512 << 20, loadsAtOnce: Int = 6) {
        self.client = client
        thumbnailSlots = ThumbnailLoadSlots(limit: loadsAtOnce)
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = cacheLimit
        self.cache = cache
        memoryPressure.setEventHandler { [weak self] in self?.releaseHDR() }
        memoryPressure.resume()
    }

    deinit { memoryPressure.cancel() }

    /// Lets the kept HDR photos go: when the photo closes, HDR is turned off, or memory runs short.
    func releaseHDR() {
        evictionLock.withLock { hdrPhotos.removeAll() }
    }

    func cachedHDR(_ id: String) -> CGImage? {
        evictionLock.withLock {
            guard let index = hdrPhotos.firstIndex(where: { $0.id == id }) else { return nil }
            let photo = hdrPhotos.remove(at: index)
            hdrPhotos.append(photo)
            return photo.image
        }
    }

    /// Under `evictionLock`.
    private func keepHDR(_ image: CGImage, for id: String) {
        hdrPhotos.removeAll { $0.id == id }
        hdrPhotos.append((id, image))
        var bytes = hdrPhotos.reduce(0) { $0 + $1.image.bytesPerRow * $1.image.height }
        while hdrPhotos.count > 1, hdrPhotos.count > Self.hdrPhotoLimit.count || bytes > Self.hdrPhotoLimit.bytes {
            let oldest = hdrPhotos.removeFirst().image
            bytes -= oldest.bytesPerRow * oldest.height
        }
    }

    func cachedThumbnail(_ id: String, size: ImmichClient.ThumbnailSize, edited: Bool = true) -> CGImage? {
        cache.object(forKey: "\(id)-\(size.rawValue)-\(edited)" as NSString)
    }

    func thumbnail(_ id: String, size: ImmichClient.ThumbnailSize, edited: Bool = true) async -> CGImage? {
        let image = await load(keptRequest(id, size: size, edited: edited), key: "\(id)-\(size.rawValue)-\(edited)", maxPixelSize: nil,
                               forScreen: true)
        #if os(macOS)
        // After it came, so one not on disk yet is not downloaded twice.
        if image != nil, edited, size == .thumbnail { checkThumbnails([id]) }
        #endif
        return image
    }

    /// Grid work must not queue viewer or editor requests behind hundreds of cells.
    func gridThumbnail(_ id: String, size: ImmichClient.ThumbnailSize) async -> CGImage? {
        guard !Task.isCancelled else { return nil }
        if let cached = cachedThumbnail(id, size: size) { return cached }
        guard await thumbnailSlots.acquire() else { return nil }
        let image = await thumbnail(id, size: size)
        await thumbnailSlots.release()
        return image
    }

    /// A grid tile's picture decoded at the tile's size (`pixels` on its longer side), not the size it was sent at: a
    /// sixth of the decoding and the memory of the TV's previews, which come at 1440. Kept apart from the full picture.
    func tileThumbnail(_ id: String, size: ImmichClient.ThumbnailSize, pixels: Int) async -> CGImage? {
        guard !Task.isCancelled else { return nil }
        if let cached = cachedTile(id, size: size, pixels: pixels) { return cached }
        guard await thumbnailSlots.acquire() else { return nil }
        let image = await load(keptRequest(id, size: size), key: Self.tileKey(id, size, pixels), maxPixelSize: pixels,
                               forScreen: true)
        await thumbnailSlots.release()
        #if os(macOS)
        if image != nil, size == .thumbnail { checkThumbnails([id]) }
        #endif
        return image
    }

    func cachedTile(_ id: String, size: ImmichClient.ThumbnailSize, pixels: Int) -> CGImage? {
        cache.object(forKey: Self.tileKey(id, size, pixels) as NSString)
    }

    private static func tileKey(_ id: String, _ size: ImmichClient.ThumbnailSize, _ pixels: Int) -> String {
        "\(id)-\(size.rawValue)-tile\(pixels)"
    }

    func personThumbnail(_ id: String) async -> CGImage? {
        await load(client.personThumbnailRequest(id), key: "person-\(id)", maxPixelSize: nil)
    }

    func invalidatePerson(_ id: String) {
        evictionLock.withLock {
            evict(key: "person-\(id)", request: client.personThumbnailRequest(id))
        }
    }

    /// Featured thumbnails are generated asynchronously by the server.
    func refreshPersonThumbnail(_ id: String, replacing previous: Data?) async {
        invalidatePerson(id)
        for delay in [1, 3, 6] {
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            invalidatePerson(id)
            var request = client.personThumbnailRequest(id)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            guard let data = try? await client.data(for: request), !Task.isCancelled else { continue }
            guard data != previous, let image = Self.decode(data, maxPixelSize: nil) else { continue }
            cache.setObject(image, forKey: "person-\(id)" as NSString, cost: image.bytesPerRow * image.height)
            return
        }
        // Don't leave an old cached response behind after retries expire.
        invalidatePerson(id)
    }

    /// A photo as large as a screen of `pixels` shows it: Immich's full-size image decoded to fit, where Immich has one
    /// larger than the preview (a JPEG's, PNG's or WebP's original, or the full-size image of a server set to make
    /// them); else the preview, which Immich sends for full-size where it has nothing larger (HEIC and RAW originals, by
    /// default), and which is then never asked for again. Never decoded larger than the screen, so a 48 MP original
    /// takes the memory of a screenful.
    @concurrent func screenPhoto(_ id: String, fitting pixels: CGSize) async -> CGImage? {
        if let cached = cachedScreenPhoto(id) { return cached }
        guard !Task.isCancelled else { return nil }
        let key = "\(id)-screen"
        let started = evictionLock.withLock { previewOnly.contains(id) ? nil : (revision, revisions[key, default: 0]) }
        guard let started else { return await thumbnail(id, size: .preview) }
        let request = client.thumbnailRequest(id, size: .fullsize)
        guard let answer = try? await client.dataAndURL(for: request), !Task.isCancelled else { return nil }
        let (data, url) = answer
        if url.map(Self.isPreview) == true {
            evictionLock.withLock { if started == (revision, revisions[key, default: 0]) { _ = previewOnly.insert(id) } }
            // The preview's own request, with the edits, from the URL cache where the preview was read.
            return await thumbnail(id, size: .preview)
        }
        let image = Self.decode(data, fitting: pixels)
        return evictionLock.withLock {
            // As in `load`: a download that outlived an eviction mustn't leave the old picture cached.
            guard started == (revision, revisions[key, default: 0]) else {
                client.session.configuration.urlCache?.removeCachedResponse(for: request)
                return nil
            }
            guard !Task.isCancelled, let image else { return nil }
            cache.setObject(image, forKey: key as NSString, cost: image.bytesPerRow * image.height)
            return image
        }
    }

    /// `screenPhoto`'s picture, where it is in memory.
    func cachedScreenPhoto(_ id: String) -> CGImage? {
        if evictionLock.withLock({ previewOnly.contains(id) }) { return cachedThumbnail(id, size: .preview) }
        return cache.object(forKey: "\(id)-screen" as NSString)
    }

    /// `screenPhoto`'s picture decoded to HDR, where it is so (Immich 4's full-size image or preview of an HDR original,
    /// or a JPEG original with a gain map, which the full-size image is), or nil for an SDR one, which is remembered. Its
    /// data is the one `screenPhoto` read, from the URL cache, so the Apple TV shows HDR without downloading anything
    /// more; kept with the HDR photos (`cachedHDRScreenPhoto`).
    func hdrScreenPhoto(_ id: String, fitting pixels: CGSize) async -> CGImage? {
        let key = "\(id)-hdr-screen"
        if let cached = cachedHDR(key) { return cached }
        let state = evictionLock.withLock {
            sdrScreenPhotos.contains(id) ? nil : (started: (revision, revisions[key, default: 0]), preview: previewOnly.contains(id))
        }
        guard let state else { return nil }
        let request = client.thumbnailRequest(id, size: state.preview ? .preview : .fullsize)
        guard let data = try? await client.data(for: request), !Task.isCancelled else { return nil }
        let image = Self.decode(data, fitting: pixels, hdr: true)
        return evictionLock.withLock {
            guard state.started == (revision, revisions[key, default: 0]), !Task.isCancelled else { return nil }
            guard let image, image.contentHeadroom > 1 else { sdrScreenPhotos.insert(id); return nil }
            keepHDR(image, for: key)
            return image
        }
    }

    /// `hdrScreenPhoto`'s picture, where it is in memory.
    func cachedHDRScreenPhoto(_ id: String) -> CGImage? { cachedHDR("\(id)-hdr-screen") }

    /// Immich's address for a preview, where it redirects a request for the full-size image.
    private static func isPreview(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        return components.path.hasSuffix("/thumbnail")
            && components.queryItems?.contains { $0.name == "size" && $0.value == ImmichClient.ThumbnailSize.preview.rawValue } == true
    }

    /// The preview decoded to HDR, where Immich made it so (v4, from an HDR original, as a JPEG with a gain map or a JPEG
    /// XL), or nil for an SDR one, which is remembered. Its data is the one `thumbnail` read, from the URL cache, so the
    /// iPhone shows HDR without downloading anything more; kept with the HDR photos (`cachedHDRPreview`).
    func hdrPreview(_ id: String) async -> CGImage? {
        let key = "\(id)-hdr-preview"
        if let cached = cachedHDR(key) { return cached }
        let started = evictionLock.withLock { sdrPreviews.contains(id) ? nil : (revision, revisions[key, default: 0]) }
        let request = client.thumbnailRequest(id, size: .preview)
        guard let started, let data = try? await client.data(for: request), !Task.isCancelled else { return nil }
        let image = Self.decode(data, maxPixelSize: nil, hdr: true)
        return evictionLock.withLock {
            guard started == (revision, revisions[key, default: 0]), !Task.isCancelled else { return nil }
            guard let image, image.contentHeadroom > 1 else { sdrPreviews.insert(id); return nil }
            keepHDR(image, for: key)
            return image
        }
    }

    /// `hdrPreview`'s picture, where it is in memory.
    func cachedHDRPreview(_ id: String) -> CGImage? { cachedHDR("\(id)-hdr-preview") }

    /// Full-resolution original (HEIC, RAW, JPEG…), downsampled to `maxPixelSize`.
    func original(_ id: String, maxPixelSize: Int = 8192, edited: Bool = false) async -> CGImage? {
        await load(client.originalRequest(id, edited: edited), key: "\(id)-original-\(edited)", maxPixelSize: maxPixelSize)
    }

    /// The original decoded to HDR, or nil when it has no gain map or HDR transfer function; from `.server`, the
    /// server's full-size image instead (its preview where it makes no larger one, as `screenPhoto` finds), which
    /// Immich 4 makes HDR (`HDRSource`). An HDR bitmap uses 8 bytes per pixel, so only the last few at screen
    /// size (`keeps`) stay in memory (`cachedHDR`). The compressed image stays in the URL cache, so returning to the
    /// photo later only decodes it.
    func hdrOriginal(_ id: String, maxPixelSize: Int, keeps: Bool = false, from source: HDRSource = .original) async -> CGImage? {
        let key = "\(id)-hdr"
        let started = evictionLock.withLock { sdrOriginals.contains(id) ? nil : (revision, revisions[key, default: 0]) }
        let request = source == .server ? client.thumbnailRequest(id, size: .fullsize) : client.originalRequest(id, edited: true)
        guard let started, let data = try? await client.data(for: request) else { return nil }
        let image = Task.isCancelled ? nil : Self.decode(data, maxPixelSize: maxPixelSize, hdr: true)
        return evictionLock.withLock {
            // As in `load`: a download that outlived an eviction mustn't leave the old original cached.
            guard started == (revision, revisions[key, default: 0]) else {
                client.session.configuration.urlCache?.removeCachedResponse(for: request)
                return nil
            }
            guard !Task.isCancelled else { return nil }
            guard let image, image.contentHeadroom > 1 else { sdrOriginals.insert(id); return nil }
            if keeps { keepHDR(image, for: id) }
            return image
        }
    }

    /// A thumbnail's request. On the Mac one on disk shows at once, however old: Immich lets it be used unasked for a
    /// day, and stale for thirty while it is checked (`stale-while-revalidate`), which URLSession does not do itself, so a
    /// library not seen for a day would wait on the server for every tile. It is checked behind (`checkThumbnails`).
    private func keptRequest(_ id: String, size: ImmichClient.ThumbnailSize, edited: Bool = true) -> URLRequest {
        var request = client.thumbnailRequest(id, size: size, edited: edited)
        #if os(macOS)
        if size == .thumbnail {
            request.cachePolicy = .returnCacheDataElseLoad
        }
        #endif
        return request
    }

    #if os(macOS)
    /// Thumbnails waiting to be brought or checked in the background, when each was last, and how many loads run.
    nonisolated(unsafe) private var checksWaiting: [String] = []
    nonisolated(unsafe) private var checked: [String: Date] = [:]
    nonisolated(unsafe) private var checking = 0
    nonisolated(unsafe) private var libraryChecked: Date?
    private static let checkAge: TimeInterval = 86_400

    /// Whether the library's thumbnails are due to be brought to the disk: once as Verso runs, and daily after.
    func startsLibraryCheck() -> Bool {
        evictionLock.withLock {
            if let libraryChecked, Date().timeIntervalSince(libraryChecked) < Self.checkAge { return false }
            libraryChecked = Date()
            return true
        }
    }

    /// Lets the library's check start again, after one that could not read every month.
    func libraryCheckFailed() { evictionLock.withLock { libraryChecked = nil } }

    /// Brings thumbnails to the disk, or asks the server whether those there are still right, two at a time and behind
    /// everything shown; each at most once a day.
    func checkThumbnails(_ ids: [String]) {
        let started = evictionLock.withLock { () -> Int in
            let now = Date()
            for id in ids where checked[id].map({ now.timeIntervalSince($0) >= Self.checkAge }) ?? true {
                checked[id] = now
                checksWaiting.append(id)
            }
            let more = max(0, min(2, checksWaiting.count) - checking)
            checking += more
            return more
        }
        for _ in 0..<started { Task.detached(priority: .utility) { [weak self] in await self?.runChecks() } }
    }

    private func runChecks() async {
        var failures = 0
        while let (id, started) = evictionLock.withLock({ () -> (String, (Int, Int))? in
            guard let id = checksWaiting.popLast() else { checking -= 1; return nil }
            return (id, (revision, revisions["\(id)-thumbnail-true", default: 0]))
        }) {
            var request = client.thumbnailRequest(id, size: .thumbnail)
            // Not over a phone's hotspot or in Low Data Mode, where only what is shown is loaded.
            request.allowsExpensiveNetworkAccess = false
            request.allowsConstrainedNetworkAccess = false
            do {
                let data = try await client.data(for: request)
                failures = 0
                let small = Self.decode(data, maxPixelSize: 128).map(Self.drawnForScreen)
                evictionLock.withLock {
                    // As in `load`: a download that outlived an eviction mustn't leave the old thumbnail cached.
                    if started != (revision, revisions["\(id)-thumbnail-true", default: 0]) {
                        client.session.configuration.urlCache?.removeCachedResponse(for: request)
                    } else if let small {
                        standIns.setObject(small, forKey: id as NSString, cost: small.bytesPerRow * small.height)
                    }
                }
            } catch {
                failures += 1
                evictionLock.withLock {
                    checked[id] = nil
                    // The server is away, or the account signed out: the rest waits for the next time it is shown.
                    if failures >= 5 || error is CancellationError {
                        for waiting in checksWaiting { checked[waiting] = nil }
                        checksWaiting.removeAll()
                        libraryChecked = nil
                    }
                }
            }
        }
    }

    /// Small copies (128 pixels) of the library's thumbnails, made as they are checked: a tile with nothing better at
    /// hand shows one rather than its ThumbHash, as after a jump along the date scroller. Some 50 KB each; at most a
    /// sixty-fourth of the Mac's memory.
    nonisolated(unsafe) private let standIns: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = Int(ProcessInfo.processInfo.physicalMemory / 64)
        return cache
    }()

    func standIn(_ id: String) -> CGImage? { standIns.object(forKey: id as NSString) }

    private let aheadSlots = ThumbnailLoadSlots(limit: 4)

    /// A thumbnail decoded before its tile comes into view, apart from the slots of the tiles in view.
    func readAhead(_ id: String) async {
        guard cachedThumbnail(id, size: .thumbnail) == nil, await aheadSlots.acquire() else { return }
        _ = await thumbnail(id, size: .thumbnail)
        await aheadSlots.release()
    }
    #endif

    func removeAll() {
        evictionLock.withLock {
            #if os(macOS)
            checksWaiting.removeAll()
            checked.removeAll()
            libraryChecked = nil
            standIns.removeAllObjects()
            #endif
            revision += 1
            sdrOriginals.removeAll()
            sdrPreviews.removeAll()
            sdrScreenPhotos.removeAll()
            previewOnly.removeAll()
            hdrPhotos.removeAll()
            cache.removeAllObjects()
            client.session.configuration.urlCache?.removeAllCachedResponses()
        }
    }

    func evict(ids: [String]) {
        evictionLock.withLock {
            // Metadata adds edited/unedited variants, so evict both.
            for id in ids {
                #if os(macOS)
                standIns.removeObject(forKey: id as NSString)
                checked[id] = nil
                #endif
                sdrOriginals.remove(id)
                sdrPreviews.remove(id)
                sdrScreenPhotos.remove(id)
                revisions["\(id)-hdr", default: 0] += 1
                revisions["\(id)-hdr-preview", default: 0] += 1
                revisions["\(id)-hdr-screen", default: 0] += 1
                hdrPhotos.removeAll { $0.id == id || $0.id == "\(id)-hdr-preview" || $0.id == "\(id)-hdr-screen" }
                previewOnly.remove(id)
                evict(key: "\(id)-screen", request: client.thumbnailRequest(id, size: .fullsize))
                for edited in [true, false] {
                    for size in [ImmichClient.ThumbnailSize.thumbnail, .preview, .fullsize] {
                        evict(key: "\(id)-\(size.rawValue)-\(edited)", request: client.thumbnailRequest(id, size: size, edited: edited))
                    }
                    evict(key: "\(id)-original-\(edited)", request: client.originalRequest(id, edited: edited))
                }
            }
        }
    }

    private func evict(key: String, request: URLRequest) {
        revisions[key, default: 0] += 1
        cache.removeObject(forKey: key as NSString)
        client.session.configuration.urlCache?.removeCachedResponse(for: request)
    }

    /// `forScreen` draws the picture as the Mac's screen takes it (`drawnForScreen`), for the grids' thumbnails.
    @concurrent private func load(_ request: URLRequest, key: String, maxPixelSize: Int?, forScreen: Bool = false) async -> CGImage? {
        guard !Task.isCancelled else { return nil }
        let started = evictionLock.withLock { (revision, revisions[key, default: 0]) }
        if let cached = cache.object(forKey: key as NSString) { return cached }
        let data = try? await client.data(for: request)
        guard !Task.isCancelled else { return nil }
        let decoded = data.flatMap { Self.decode($0, maxPixelSize: maxPixelSize) }
        let image = forScreen ? decoded.map(Self.drawnForScreen) : decoded
        return evictionLock.withLock {
            // A request started before eviction may finish after the delayed purge.
            guard started == (revision, revisions[key, default: 0]) else {
                client.session.configuration.urlCache?.removeCachedResponse(for: request)
                return nil
            }
            guard !Task.isCancelled, let image else { return nil }
            cache.setObject(image, forKey: key as NSString, cost: image.bytesPerRow * image.height)
            return image
        }
    }

    /// On the Mac, the picture drawn in the main screen's colour space and Core Animation's own pixel format, here off
    /// the main thread: one in another is converted by Core Animation on the main thread as its tile first shows. On
    /// a second screen with other colours it still shows right, and is converted there. Elsewhere, the picture as it is.
    static func drawnForScreen(_ image: CGImage) -> CGImage {
        #if os(macOS)
        let space = CGDisplayCopyColorSpace(CGMainDisplayID())
        let opaque = [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        let format = (opaque ? CGImageAlphaInfo.noneSkipFirst : .premultipliedFirst).rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard space.model == .rgb,
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space, bitmapInfo: format) else { return image }
        context.setBlendMode(.copy)
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage() ?? image
        #else
        return image
        #endif
    }

    /// `hdr` applies gain maps and keeps HLG/PQ highlights (extended range, 16 bits per channel).
    static func decode(_ data: Data, maxPixelSize: Int?, hdr: Bool = false) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        var options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        if hdr { options[kCGImageSourceDecodeRequest] = kCGImageSourceDecodeToHDR }
        if let maxPixelSize { options[kCGImageSourceThumbnailMaxPixelSize] = maxPixelSize }
        else if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int {
            options[kCGImageSourceThumbnailMaxPixelSize] = max(w, h)
        }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Decoded to fit a screen of `pixels`, never enlarged; `hdr` as in `decode(_:maxPixelSize:hdr:)`.
    static func decode(_ data: Data, fitting pixels: CGSize, hdr: Bool = false) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              var width = properties[kCGImagePropertyPixelWidth] as? Int,
              var height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
        else { return decode(data, maxPixelSize: nil, hdr: hdr) }
        // Turned a quarter (orientations 5 to 8), its sides swap on screen.
        if let orientation = properties[kCGImagePropertyOrientation] as? Int, orientation >= 5 { swap(&width, &height) }
        let scale = min(1, pixels.width / CGFloat(width), pixels.height / CGFloat(height))
        return decode(data, maxPixelSize: Int((CGFloat(max(width, height)) * scale).rounded(.up)), hdr: hdr)
    }
}

/// Bound downloads and decoding even over HTTP/2, where the connection limit isn't a request limit.
actor ThumbnailLoadSlots {
    private var available: Int
    private var waiters: [(UUID, CheckedContinuation<Bool, Never>)] = []

    init(limit: Int) { precondition(limit > 0); available = limit }

    func acquire() async -> Bool {
        guard !Task.isCancelled else { return false }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if available > 0 {
                    available -= 1
                    continuation.resume(returning: true)
                } else {
                    waiters.append((id, continuation))
                }
            }
        } onCancel: {
            Task { await self.cancel(id) }
        }
    }

    func release() {
        if waiters.isEmpty { available += 1 }
        else { waiters.removeFirst().1.resume(returning: true) }
    }

    private func cancel(_ id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.0 == id }) else { return }
        waiters.remove(at: index).1.resume(returning: false)
    }
}

/// Where a photo's HDR picture may come from (`ImagePipeline.hdrOriginal`).
enum HDRSource: Equatable {
    /// The original, in a format ImageIO decodes to HDR (a gain map, or an HDR transfer function).
    case original
    /// The server's own full-size image or preview: Immich 4 makes it HDR, with a gain map, from an HDR original ImageIO
    /// cannot read so (a RAW one) where the image's format is JPEG or JPEG XL. On an earlier server, or set to WebP, it
    /// is SDR, and the photo shows as it is.
    case server
}
