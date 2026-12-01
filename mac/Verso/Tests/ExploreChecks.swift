import Foundation
import CoreGraphics
import ImageIO
import MapKit

@main struct ExploreChecks {
    static func main() async throws {
        let decoder = JSONDecoder()
        let prefs = try decoder.decode(ExplorePreferences.self, from: Data(#"{"memories":{"enabled":false},"tags":{"enabled":true}}"#.utf8))
        precondition(prefs.memories?.enabled == false && prefs.tags?.enabled == true && prefs.folders == nil)
        let status = try decoder.decode(ExploreAuthStatus.self, from: Data(#"{"pinCode":true,"password":true,"isElevated":false}"#.utf8))
        precondition(!status.isElevated && status.pinExpiresAt == nil)
        let elevated = try decoder.decode(ExploreAuthStatus.self, from: Data(#"{"pinCode":true,"password":true,"isElevated":true,"pinExpiresAt":"2026-11-04T14:00:00Z"}"#.utf8))
        precondition(elevated.pinExpiresAt == "2026-11-04T14:00:00Z")
        for removing in [true, false] {
            precondition(ExploreBulkResult(id: "a", success: false, error: removing ? "not_found" : "duplicate").isAccepted(removing: removing))
            precondition(!ExploreBulkResult(id: "a", success: false, error: "no_permission").isAccepted(removing: removing))
            precondition(!ExploreBulkResult(id: "a", success: false, error: "unknown").isAccepted(removing: removing))
        }
        let tags = [ExploreTag(id: "parent", name: "parent", value: "parent"), ExploreTag(id: "child", name: "child", value: "parent/child", parentId: "parent")]
        precondition(ExploreTagNode.tree(tags).first?.children?.first?.id == "child")
        let mapQuery = ExploreMapQuery(bbox: "1,2,3,4", favorites: true, archived: true, partners: true, after: Date(timeIntervalSince1970: 10), before: Date(timeIntervalSince1970: 20))
        precondition(mapQuery.timeline.parameters["bbox"]! == "1,2,3,4")
        precondition(mapQuery.timeline.visibility == nil && mapQuery.timeline.isFavorite == true)
        precondition(mapQuery.includes(Date(timeIntervalSince1970: 10)))
        precondition(!mapQuery.includes(Date(timeIntervalSince1970: 20)))
        precondition(!mapQuery.includes(nil))
        precondition(mapQuery.includesMonth(start: Date(timeIntervalSince1970: 0)))
        precondition(!mapQuery.includesMonth(start: Date(timeIntervalSince1970: 31 * 86400)))
        try await checkRequestsAndCache()
        // The folders come from the shared core (verso-core's `folders`, tested there): the page opens in `/data`, past
        // the top's one folder, on the two folders in it.
        let tree = ExploreFolderNode.tree(["/data/photos/2024", "/data/photos/2025", "/data/photos/2024", "/data/videos"])
        precondition(tree.start == "/data" && tree.roots.map(\.id) == ["/data/photos", "/data/videos"])
        precondition(ExploreFolderNode.tree(["/mnt/library/Rome", "/mnt/library/Oslo"]).start == "/mnt/library")
        // Folder navigation carries the subtree even when a parent contains no photos of its own.
        let photos = tree.roots[0]
        precondition(Set([photos, ExploreFolderNode(id: photos.id, children: nil)]).count == 1)
        precondition(photos != ExploreFolderNode(id: "/other", children: photos.children))
        precondition(!photos.hasPhotos && photos.children!.map(\.id) == ["/data/photos/2024", "/data/photos/2025"])
        precondition(photos.children!.allSatisfy { $0.children == nil && $0.hasPhotos })
        precondition(photos.children!.map(\.name) == ["2024", "2025"])
        // Its card shows its subfolders' covers, in Finder's order of their names.
        precondition(photos.coverFrom == ["/data/photos/2024", "/data/photos/2025"])
        precondition(ExploreFolderNode.tree(["/p/Folder 10", "/p/Folder 9", "/p/a"]).roots.map(\.name) == ["a", "Folder 9", "Folder 10"])
        precondition(ExploreFolderNode.facts(subfolders: 3, items: 120) == "3 folders · 120 items")
        precondition(ExploreFolderNode.facts(subfolders: 1, items: nil) == "1 folder")
        precondition(ExploreFolderNode.facts(subfolders: 0, items: 1) == "1 item")
        precondition(ExploreFolderNode.facts(subfolders: 0, items: 0).isEmpty)
        // View Options' order, at every level: Z to A makes the tree with the names the other way round, so the top's
        // folders and each folder's subfolders are turned round, and a parent's card leads with the cover of the
        // subfolder its page shows first, the last by name: a card shows what opening it shows.
        let reversed = ExploreFolderNode.tree(["/data/photos/2024", "/data/photos/2025", "/data/photos/2024", "/data/videos"],
                                              order: .nameReversed)
        precondition(reversed.start == "/data" && reversed.order == .nameReversed)
        precondition(reversed.roots.map(\.id) == ["/data/videos", "/data/photos"], "\(reversed.roots.map(\.id))")
        let photosReversed = reversed.roots[1]
        precondition(photosReversed.children!.map(\.name) == ["2025", "2024"])
        precondition(photosReversed.coverFrom == ["/data/photos/2025", "/data/photos/2024"], "\(photosReversed.coverFrom)")
        precondition(photos.coverFrom.first == "/data/photos/2024", "A to Z leads with the first by name")
        let deep = ExploreFolderNode.tree(["/p/a/x", "/p/a/y", "/p/b/z"], order: .nameReversed)
        precondition(deep.roots.map(\.name) == ["b", "a"] && deep.nodes["/p/a"]?.coverFrom.first == "/p/a/y")
        precondition(FolderOrder(rawValue: "name-reversed") == .nameReversed && FolderOrder.key == "folders.order")
        // Search lists what it finds by name from A to Z, whichever order the cards are in.
        let foundReversed = await reversed.matching("20", limit: 5).map(\.id)
        precondition(foundReversed == ["/data/photos/2024", "/data/photos/2025"], "\(foundReversed)")
        // Search finds folders by every word typed, any case, from the whole tree, those above the page's start too.
        let named = ExploreFolderNode.tree(["/data/Trips/Rome 2024", "/data/Trips/Oslo 2025", "/data/Family/Rome visit"])
        let rome = await named.matching("rome", limit: 5).map(\.id)
        precondition(rome == ["/data/Family/Rome visit", "/data/Trips/Rome 2024"], "\(rome)")
        let rome2024 = await named.matching("ROME 2024", limit: 5).map(\.id)
        precondition(rome2024 == ["/data/Trips/Rome 2024"], "\(rome2024)")
        let top = await named.matching("data", limit: 1).map(\.id)
        precondition(top == ["/data"], "\(top)")
        let nothing = await named.matching("  ", limit: 5)
        precondition(nothing.isEmpty)
        precondition(named.nodes["/data/Trips"]?.children?.count == 2)
        // The clusters are the shared core's (verso-core's `map`, tested there); the map is fitted to the photos with
        // MapKit here.
        let invalidMarkers = [ExploreMarker(id: "nan", lat: .nan, lon: 0), ExploreMarker(id: "infinity", lat: 0, lon: .infinity), ExploreMarker(id: "invalid", lat: 91, lon: 181)]
        let closeMarkers = [ExploreMarker(id: "b", lat: 45.01, lon: 9.01), ExploreMarker(id: "a", lat: 45.02, lon: 9.02),
                            ExploreMarker(id: "c", lat: 46, lon: 10)]
        let dateline = [ExploreMarker(id: "east", lat: 0, lon: 179.9), ExploreMarker(id: "west", lat: 0, lon: -179.9)]
        precondition(ExploreMapFit.initialBounds([]) == nil)
        precondition(ExploreMapFit.initialBounds(invalidMarkers) == nil)
        for input in [closeMarkers, [closeMarkers[0]], dateline] {
            let bounds = ExploreMapFit.initialBounds(input)!
            precondition(!bounds.isNull && !bounds.isEmpty && bounds.width.isFinite && bounds.height.isFinite)
            for marker in input {
                let point = MKMapPoint(CLLocationCoordinate2D(latitude: marker.lat, longitude: marker.lon))
                precondition(bounds.contains(point), "Initial fit must include source markers, not viewport clusters")
            }
        }
        for latitude in [-90.0, -89, 89, 90] {
            let bounds = ExploreMapFit.initialBounds([ExploreMarker(id: "pole", lat: latitude, lon: 180)])!
            precondition(!bounds.isNull && !bounds.isEmpty && bounds.origin.x.isFinite && bounds.origin.y.isFinite
                         && bounds.width.isFinite && bounds.height.isFinite)
        }
        print("Explore checks passed: preferences, auth, folder deduplication, the map's initial bounds, poles and dateline")
    }
}

private final class ExploreMockProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (URLRequest) -> Data = { _ in Data() }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let data = Self.handler(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private func checkRequestsAndCache() async throws {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [ExploreMockProtocol.self]
    config.urlCache = URLCache(memoryCapacity: 1 << 20, diskCapacity: 0)
    let session = URLSession(configuration: config)
    defer { session.invalidateAndCancel() }
    let url = URL(string: "https://example.invalid/api")!
    let client = ImmichClient(serverURL: url, apiURL: url, credential: .accessToken("test"), session: session)
    ExploreMockProtocol.handler = { request in
        let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems ?? []
        if request.url!.path.hasSuffix("memories") {
            let date = query.first { $0.name == "for" }?.value
            precondition(date?.count == 10)
        } else {
            precondition(query.first { $0.name == "isArchived" }?.value == "true")
        }
        return Data("[]".utf8)
    }
    _ = try await client.exploreMemories(page: 1)
    _ = try await client.exploreMarkers(favorites: false, archived: true, partners: true, after: nil, before: nil)
    let privateClient = client.explorePrivateClient()
    precondition(privateClient.session.configuration.urlCache == nil)
    precondition(privateClient.session.configuration.httpMaximumConnectionsPerHost == 8)
    precondition(privateClient.session.configuration.timeoutIntervalForRequest == 30)
    precondition(privateClient.session.configuration.httpAdditionalHeaders?["User-Agent"] as? String == ImmichClient.userAgent)
    privateClient.session.invalidateAndCancel()
    let apiKeyClient = ImmichClient(serverURL: url, apiURL: url, credential: .apiKey("test"), session: session)
    precondition(!apiKeyClient.exploreSupportsLockedFolder)
    do { try await apiKeyClient.exploreUnlock("123456", setup: true); preconditionFailure("API key must not set a PIN") }
    catch ImmichError.http(400, _) {} // No request must be sent.
    let requests = [client.thumbnailRequest("a", size: .thumbnail), client.thumbnailRequest("a", size: .preview), client.thumbnailRequest("a", size: .fullsize), client.originalRequest("a"), client.thumbnailRequest("b", size: .thumbnail)]
    for request in requests {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        config.urlCache!.storeCachedResponse(CachedURLResponse(response: response, data: Data("cached".utf8)), for: request)
    }
    let pipeline = ImagePipeline(client: client)
    precondition(pipeline.client === client)
    precondition(config.urlCache!.cachedResponse(for: requests[0]) != nil)
    pipeline.evict(ids: ["a"])
    precondition(requests.prefix(4).allSatisfy { config.urlCache!.cachedResponse(for: $0) == nil })
    precondition(config.urlCache!.cachedResponse(for: requests[4]) != nil)
    let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let png = NSMutableData()
    let destination = CGImageDestinationCreateWithData(png, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(destination))
    ExploreMockProtocol.handler = { _ in png as Data }
    let ordinary = await pipeline.thumbnail("b", size: .thumbnail)
    precondition(ordinary != nil)
    ExploreMockProtocol.handler = { _ in
        pipeline.evict(ids: ["a"])
        return png as Data
    }
    let stale = await pipeline.thumbnail("a", size: .thumbnail)
    precondition(stale == nil && pipeline.cachedThumbnail("a", size: .thumbnail) == nil)
    precondition(pipeline.cachedThumbnail("b", size: .thumbnail) != nil)
    print("Review checks passed: date query, archive query, tag idempotence/tree, bounds/date filters, private session, API-key PIN guard, selective cache eviction and stale-response rejection")
}
