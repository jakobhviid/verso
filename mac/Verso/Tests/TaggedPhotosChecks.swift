// The tag mark's photos (TaggedPhotos): the client's own search for them, as it goes without the core (the filter
// dialect, no EXIF, a thousand to a page, every page), and how the set is gathered, added to, kept and let go.
// The switch is set in the registration domain, which lives in memory only: nothing is written to the Mac's defaults.
import Foundation
import Synchronization

final class TaggedSearchProtocol: URLProtocol, @unchecked Sendable {
    static let requests = Mutex(0)
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var data = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                guard count > 0 else { break }
                data.append(contentsOf: buffer.prefix(count))
            }
        }
        Self.requests.withLock { $0 += 1 }
        precondition(request.httpMethod == "POST" && request.url!.path.hasSuffix("search/metadata"), "\(request)")
        let body = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
        let filter = body["filter"] as! [String: [String: Any]]
        precondition(filter["hasTags"]?["eq"] as? Bool == true, "the photos with tags: \(filter)")
        precondition(filter["trashedAt"]?["eq"] is NSNull, "the trash left out: \(filter)")
        precondition(filter.count == 2, "nothing else narrows the search: \(filter)")
        precondition(body["withExif"] as? Bool == false && body["size"] as? Int == 1000, "\(body)")
        precondition(body["page"] == nil, "the filter dialect pages by its cursor alone: \(body)")
        let cursor = body["cursor"] as? String
        let assets: [String: Any] = cursor == nil
            ? ["items": [["id": "a"], ["id": "b"]], "nextCursor": "c1"]
            : ["items": [["id": "c"]], "nextCursor": NSNull()]
        precondition(cursor == nil || cursor == "c1")
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client!.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client!.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: ["albums": ["items": []], "assets": assets]))
        client!.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

/// What the model's gathering answers, and how often it was asked.
final class Answers: Sendable {
    let asked = Mutex(0)
    let next = Mutex<[String]?>(nil)

    func gather() async throws -> [String] {
        asked.withLock { $0 += 1 }
        guard let ids = next.withLock({ $0 }) else { throw URLError(.notConnectedToInternet) }
        return ids
    }
}

@main struct TaggedPhotosChecks {
    @MainActor static func main() async throws {
        let url = URL(string: "https://immich.example/api")!
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TaggedSearchProtocol.self]
        let client = ImmichClient(serverURL: url, apiURL: url, credential: nil, session: URLSession(configuration: configuration))
        let ids = try await client.taggedAssetIDs()
        precondition(ids == ["a", "b", "c"], "every page's ids: \(ids)")
        precondition(TaggedSearchProtocol.requests.withLock { $0 } == 2)

        func switched(_ on: Bool) { UserDefaults.standard.register(defaults: [TaggedPhotos.shownKey: on]) }
        let answers = Answers()
        let tagged = TaggedPhotos { try await answers.gather() }

        // Off: nothing is asked.
        switched(false)
        await tagged.loadIfNeeded()
        precondition(tagged.snapshot == nil && answers.asked.withLock { $0 } == 0, "off, the server is not asked")

        // On: gathered once for the session, however many grids ask.
        switched(true)
        answers.next.withLock { $0 = ["x"] }
        await tagged.loadIfNeeded()
        await tagged.loadIfNeeded()
        precondition(tagged.snapshot?.ids == ["x"] && answers.asked.withLock { $0 } == 1, "gathered once")
        let first = tagged.snapshot!

        // Photos tagged in Verso are marked at once, a new revision for the grids to draw; ones marked already change nothing.
        tagged.add(["y"])
        precondition(tagged.snapshot!.marks("y") && tagged.snapshot!.marks("x") && tagged.snapshot != first, "tagged, marked at once")
        let added = tagged.snapshot!
        tagged.add(["x", "y"])
        precondition(tagged.snapshot == added, "nothing new, nothing to draw")

        // A gathering that fails keeps what was gathered; a refresh that answers replaces it.
        answers.next.withLock { $0 = nil }
        await tagged.refresh()
        precondition(tagged.snapshot == added && tagged.snapshot!.marks("y"), "a failed gathering keeps the set")
        answers.next.withLock { $0 = ["z"] }
        await tagged.refresh()
        precondition(tagged.snapshot?.ids == ["z"], "a tag taken off: the server's answer counts")

        // Switched off: let go, and nothing asked.
        switched(false)
        await tagged.loadIfNeeded()
        await tagged.refresh()
        precondition(tagged.snapshot == nil && answers.asked.withLock { $0 } == 3, "off, the set goes")
        print("tagged-photos: ok")
    }
}
