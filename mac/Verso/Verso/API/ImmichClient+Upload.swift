import Foundation
import Darwin
import CryptoKit
import UniformTypeIdentifiers

extension ImmichClient {
    func uploadMediaTypes() async throws -> UploadMediaTypes {
        if let typed = try await Self.core?(apiURL, credential)?.uploadMediaTypes() { return typed }
        return try await get("server/media-types")
    }

    func checkUpload(checksum: String, name: String) async throws -> UploadCheckResponse {
        struct Item: Encodable { let id: String; let checksum: String }
        struct Body: Encodable { let assets: [Item] }
        return try await send("POST", "assets/bulk-upload-check", body: Body(assets: [Item(id: name, checksum: checksum)]))
    }

    func addUploadToAlbum(_ assetID: String, albumID: String) async throws {
        struct Body: Encodable { let ids: [String] }
        let results: [UploadAlbumResult]
        if let typed = try await Self.core?(apiURL, credential)?.changeAlbumAssets(albumID, ids: [assetID], removing: false) {
            results = typed.map { UploadAlbumResult(id: $0.id, success: $0.success, error: $0.error, errorMessage: nil) }
        } else {
            results = try await send("PUT", "albums/\(albumID)/assets", body: Body(ids: [assetID]))
        }
        guard let result = results.first, result.success || result.error == "duplicate" else {
            throw ImmichError.http(400, results.first?.errorMessage ?? tr("Could not add the imported item to the album.", comment: "An error when an uploaded file could not be added to the album it was dropped on."))
        }
    }

    /// `name` and the dates override the file's own (the File Provider uploads a system copy of the dropped file).
    /// A file larger than `partSize` goes to Immich 4.0's resumable uploads, in parts, where the server takes them
    /// (`UploadParts`); any other in one multipart request.
    func uploadFile(_ file: URL, checksum: String, name: String? = nil, created: Date? = nil, modified: Date? = nil,
                    partSize: Int64 = UploadParts.size,
                    progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> UploadResponse {
        let length = Int64(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        if length > partSize {
            let details = try UploadMultipart.details(file, name: name, created: created, modified: modified)
            if let answer = try await uploadInParts(file, length: length, checksum: checksum, details: details,
                                                    partSize: partSize, progress: progress) {
                return answer
            }
        }
        let preparation = Task.detached { try UploadMultipart.make(file, name: name, created: created, modified: modified) }
        let multipart = try await withTaskCancellationHandler {
            try await preparation.value
        } onCancel: { preparation.cancel() }
        defer { try? FileManager.default.removeItem(at: multipart.file) }
        try Task.checkCancellation()
        var request = try request("assets", method: "POST")
        request.timeoutInterval = 3600
        request.setValue("multipart/form-data; boundary=\(multipart.boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue(checksum, forHTTPHeaderField: "x-immich-checksum")
        let uploadSession = makeUploadSession()
        defer { uploadSession.finishTasksAndInvalidate() }
        let size = try multipart.file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        progress(0, Int64(size))
        let (data, response) = try await uploadSession.upload(for: request, fromFile: multipart.file, delegate: UploadProgress(progress))
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(http.statusCode) else { throw Self.uploadFailure(http, data) }
        return try JSONDecoder().decode(UploadResponse.self, from: data)
    }

    /// A session of the upload's own: a dedicated configuration also covers URLSession's request-level idle timeout.
    private func makeUploadSession() -> URLSession {
        let configuration = session.configuration
        configuration.timeoutIntervalForRequest = 3600
        configuration.timeoutIntervalForResource = 7 * 24 * 3600
        return ServerTrust.session(configuration)
    }

    private static func uploadFailure(_ http: HTTPURLResponse, _ data: Data) -> Error {
        if http.statusCode == 401 { return ImmichError.unauthorized(nil) }
        struct Failure: Decodable { let message: String? }
        return ImmichError.http(http.statusCode, (try? JSONDecoder().decode(Failure.self, from: data))?.message)
    }

    /// Sends a file to a resumable upload part by part, as Verso Drive does (ARCHITECTURE.md, "Uploads"); its answer,
    /// or nil when the server has none (before v4), so the file goes in one request. A part that fails for the
    /// network or a busy server is tried again from where the server's copy ends; an upload that fails for good is
    /// cancelled.
    private func uploadInParts(_ file: URL, length: Int64, checksum: String, details: UploadMultipart.Details,
                               partSize: Int64, progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> UploadResponse? {
        var start = try request("uploads", method: "POST")
        start.setValue("sha=:\(checksum):", forHTTPHeaderField: "Repr-Digest")
        start.setValue(UploadParts.assetData(details), forHTTPHeaderField: "X-Immich-Asset-Data")
        start.setValue("?0", forHTTPHeaderField: "Upload-Complete")
        start.setValue(String(length), forHTTPHeaderField: "Upload-Length")
        start.httpBody = Data()
        let (startData, startResponse) = try await session.data(for: start)
        guard let started = startResponse as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        switch started.statusCode {
        case 404: return nil
        // The library has these bytes already: the answer is the duplicate's.
        case 200: return try JSONDecoder().decode(UploadResponse.self, from: startData)
        case 201: break
        default: throw Self.uploadFailure(started, startData)
        }
        guard let id = started.value(forHTTPHeaderField: "Location")?.split(separator: "/").last.map(String.init), !id.isEmpty else {
            throw URLError(.badServerResponse)
        }
        let part = UploadParts.partSize(partSize, limits: started.value(forHTTPHeaderField: "Upload-Limit"))
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        let uploadSession = makeUploadSession()
        defer { uploadSession.finishTasksAndInvalidate() }
        var offset: Int64 = 0
        var failures = 0
        progress(0, length)
        while true {
            let size = min(part, length - offset)
            let complete = offset + size == length
            let failure: Error
            do {
                try input.seek(toOffset: UInt64(offset))
                let body = try input.read(upToCount: Int(size)) ?? Data()
                guard body.count == Int(size) else { throw CocoaError(.fileReadUnknown) }
                var patch = try request("uploads/\(id)", method: "PATCH")
                patch.timeoutInterval = 3600
                patch.setValue(String(offset), forHTTPHeaderField: "Upload-Offset")
                patch.setValue(complete ? "?1" : "?0", forHTTPHeaderField: "Upload-Complete")
                patch.setValue("application/partial-upload", forHTTPHeaderField: "Content-Type")
                patch.httpBody = body
                let base = offset
                let (data, response) = try await uploadSession.data(for: patch, delegate: UploadProgress { sent, _ in
                    progress(base + sent, length)
                })
                guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
                let serverOffset = http.value(forHTTPHeaderField: "Upload-Offset").flatMap { Int64($0) }
                switch http.statusCode {
                case 200: return try JSONDecoder().decode(UploadResponse.self, from: data)
                case 204 where !complete:
                    offset = serverOffset ?? offset + size
                    failures = 0
                    progress(offset, length)
                    guard offset < length else { throw URLError(.badServerResponse) }
                    continue
                // Part of an earlier try arrived: the server says where its copy ends.
                case 409 where serverOffset.map({ $0 <= length }) == true:
                    offset = serverOffset ?? offset
                    failures += 1
                    if failures < UploadParts.attempts { continue }
                    throw URLError(.badServerResponse)
                default: throw Self.uploadFailure(http, data)
                }
            } catch { failure = error }
            failures += 1
            guard UploadParts.isWorthAgain(failure), failures < UploadParts.attempts, !Task.isCancelled else {
                if !UploadParts.isGone(failure) {
                    let cancel = try? request("uploads/\(id)", method: "DELETE")
                    let quiet = session
                    if let cancel { Task.detached { _ = try? await quiet.data(for: cancel) } }
                }
                throw failure
            }
            try await Task.sleep(for: .seconds(1 << min(failures, 4)))
            var status = try request("uploads/\(id)")
            status.timeoutInterval = 60
            if let answer = try? await session.data(for: status), let http = answer.1 as? HTTPURLResponse,
               (200..<300).contains(http.statusCode),
               let server = http.value(forHTTPHeaderField: "Upload-Offset").flatMap({ Int64($0) }), server <= length {
                offset = server
            }
        }
    }
}

/// Immich 4.0's resumable uploads (`/uploads`, the IETF's resumable uploads for HTTP; Alpha in v4): a file larger
/// than a part goes in parts of at most 50 MiB, under a proxy's limit on one request (Cloudflare's is 100 MB) and
/// resumed from the server's copy after a dropped connection. The same as Verso Drive's (immich-api's `upload.rs`).
enum UploadParts {
    static let size: Int64 = 50 << 20
    /// How many times in a row a part may fail before the upload does.
    static let attempts = 5

    /// `X-Immich-Asset-Data`, an RFC 9651 dictionary of the file's name and dates.
    static func assetData(_ details: UploadMultipart.Details) -> String {
        "original-file-name=\(structured(details.name)), file-created-at=\(structured(details.created)), "
            + "file-modified-at=\(structured(details.modified))"
    }

    /// Text as an RFC 9651 string, or as a display string (`%"..."`, UTF-8 percent-encoded) when it is not printable
    /// ASCII, as Immich asks for a name in any other script.
    static func structured(_ text: String) -> String {
        let bytes = Array(text.utf8)
        let printable: (UInt8) -> Bool = { (0x20...0x7e).contains($0) }
        if bytes.allSatisfy(printable) {
            return "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        var encoded = "%\""
        for byte in bytes {
            if byte == 0x25 || byte == 0x22 || !printable(byte) { encoded += String(format: "%%%02x", byte) }
            else { encoded.append(Character(UnicodeScalar(byte))) }
        }
        return encoded + "\""
    }

    /// Ours, within the server's `Upload-Limit` on one request.
    static func partSize(_ ours: Int64, limits: String?) -> Int64 {
        var size = ours
        if let smallest = limit("min-append-size", in: limits) { size = max(size, smallest) }
        if let largest = limit("max-append-size", in: limits) { size = min(size, largest) }
        return max(size, 1)
    }

    static func limit(_ key: String, in limits: String?) -> Int64? {
        for member in (limits ?? "").split(separator: ",") {
            let pair = member.split(separator: "=", maxSplits: 1)
            guard pair.count == 2, pair[0].trimmingCharacters(in: .whitespaces) == key else { continue }
            return Int64(pair[1].split(separator: ";").first?.trimmingCharacters(in: .whitespaces) ?? "")
        }
        return nil
    }

    /// The network, or a busy server: worth another try from the server's offset.
    static func isWorthAgain(_ error: Error) -> Bool {
        if let error = error as? URLError { return error.code != .cancelled }
        if case ImmichError.http(let status, _) = error { return status == 408 || status == 429 || status >= 500 }
        return false
    }

    /// The upload is gone from the server (expired, or cancelled there): nothing to cancel.
    static func isGone(_ error: Error) -> Bool {
        if case ImmichError.http(404, _) = error { return true }
        return false
    }
}

private final class UploadProgress: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var lastUpdate = ProcessInfo.processInfo.systemUptime
    let update: @Sendable (Int64, Int64) -> Void
    init(_ update: @escaping @Sendable (Int64, Int64) -> Void) { self.update = update }
    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        let emit = now - lastUpdate >= 0.1
        if emit { lastUpdate = now }
        lock.unlock()
        if emit { update(totalBytesSent, totalBytesExpectedToSend) }
    }
}

/// A disk-backed multipart body keeps memory bounded even for large videos.
struct UploadMultipart: Sendable {
    let file: URL
    let boundary: String

    /// Only remove our own bodies whose owner process has exited, including crashed copies.
    static func sweepStale(in directory: URL = FileManager.default.temporaryDirectory) {
        let prefix = "Verso-upload-"
        for file in (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] {
            let name = file.lastPathComponent
            guard name.hasPrefix(prefix),
                  let pid = Int32(name.dropFirst(prefix.count).split(separator: "-").first ?? ""), pid > 0,
                  kill(pid, 0) == -1, errno == ESRCH else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    static func checksum(_ file: URL) throws -> String {
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        var hash = Insecure.SHA1()
        while try autoreleasepool(invoking: { () throws -> Bool in
            try Task.checkCancellation()
            guard let chunk = try input.read(upToCount: 1 << 20), !chunk.isEmpty else { return false }
            hash.update(data: chunk)
            return true
        }) {}
        return Data(hash.finalize()).base64EncodedString()
    }

    /// The name and dates an upload sends: those given, else the file's own.
    struct Details: Sendable {
        let name: String
        let created: String
        let modified: String
    }

    static func details(_ source: URL, name: String? = nil, created: Date? = nil, modified: Date? = nil) throws -> Details {
        let dates = try source.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        let modified = modified ?? dates.contentModificationDate ?? created ?? dates.creationDate ?? Date()
        let formatter = ISO8601DateFormatter()
        return Details(name: name ?? source.lastPathComponent,
                       created: formatter.string(from: created ?? dates.creationDate ?? modified),
                       modified: formatter.string(from: modified))
    }

    static func make(_ source: URL, name: String? = nil, created: Date? = nil, modified: Date? = nil) throws -> UploadMultipart {
        let boundary = "Verso-\(UUID().uuidString)"
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Verso-upload-\(getpid())-\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        do {
            let output = try FileHandle(forWritingTo: file)
            defer { try? output.close() }
            func write(_ text: String) throws { try output.write(contentsOf: Data(text.utf8)) }
            let details = try details(source, name: name, created: created, modified: modified)
            let fileName = details.name
            let fields = ["fileCreatedAt": details.created, "fileModifiedAt": details.modified, "isFavorite": "false"]
            for (key, value) in fields.sorted(by: { $0.key < $1.key }) {
                try write("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(key)\"\r\n\r\n\(value)\r\n")
            }
            let name = fileName.replacingOccurrences(of: "\r", with: "_")
                .replacingOccurrences(of: "\n", with: "_").replacingOccurrences(of: "\"", with: "_")
                .replacingOccurrences(of: "\\", with: "_")
            let mime = UTType(filenameExtension: (fileName as NSString).pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            try write("--\(boundary)\r\nContent-Disposition: form-data; name=\"assetData\"; filename=\"\(name)\"\r\nContent-Type: \(mime)\r\n\r\n")
            let input = try FileHandle(forReadingFrom: source)
            defer { try? input.close() }
            while try autoreleasepool(invoking: { () throws -> Bool in
                try Task.checkCancellation()
                guard let chunk = try input.read(upToCount: 1 << 20), !chunk.isEmpty else { return false }
                try output.write(contentsOf: chunk)
                return true
            }) {}
            try write("\r\n--\(boundary)--\r\n")
            return UploadMultipart(file: file, boundary: boundary)
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }
}
