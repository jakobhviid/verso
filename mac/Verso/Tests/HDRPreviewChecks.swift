// Offline checks of HDR pictures from the server (Immich 4's HDR previews). No requests leave this process.
// Tests/Fixtures/hdr-preview.jpg is the preview Immich v4.0.0 made of a 480 by 320 test pattern (ffmpeg's testsrc2)
// encoded as BT.2020 PQ: a JPEG with an ISO 21496-1 gain map.
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

private final class Served: @unchecked Sendable {
    let lock = NSLock()
    var requests: [String: Int] = [:]
    let hdr = try! Data(contentsOf: URL(fileURLWithPath: "Tests/Fixtures/hdr-preview.jpg"))
    let sdr: Data = {
        let context = CGContext(data: nil, width: 48, height: 32, bitsPerComponent: 8, bytesPerRow: 48 * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 48, height: 32))
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(destination))
        return data as Data
    }()
}

private final class PreviewProtocol: URLProtocol, @unchecked Sendable {
    static let served = Served()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let path = request.url!.path
        let data: Data = Self.served.lock.withLock {
            Self.served.requests[path, default: 0] += 1
            return path.contains("/hdr-") ? Self.served.hdr : Self.served.sdr
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "image/jpeg"])!
        client!.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client!.urlProtocol(self, didLoad: data)
        client!.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main struct HDRPreviewChecks {
    static func main() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [PreviewProtocol.self]
        let url = URL(string: "https://photos.example.com")!
        let client = ImmichClient(serverURL: url, apiURL: url.appendingPathComponent("api"), credential: nil,
                                  session: URLSession(configuration: config))
        let pipeline = ImagePipeline(client: client)
        func requests(_ id: String) -> Int { PreviewProtocol.served.lock.withLock { PreviewProtocol.served.requests["/api/assets/\(id)/thumbnail", default: 0] } }

        // Immich 4's HDR preview decodes to HDR, and is kept.
        let hdr = await pipeline.hdrPreview("hdr-photo")
        precondition(hdr != nil && hdr!.contentHeadroom > 1, "the gain map makes the preview HDR")
        precondition(pipeline.cachedHDRPreview("hdr-photo") != nil)
        precondition(pipeline.cachedHDR("hdr-photo") == nil, "the Mac's HDR originals are kept apart from the previews")
        // An SDR preview is no HDR picture, and is not decoded again.
        let sdr = await pipeline.hdrPreview("sdr-photo")
        precondition(sdr == nil)
        let asked = requests("sdr-photo")
        let again = await pipeline.hdrPreview("sdr-photo")
        precondition(again == nil)
        precondition(requests("sdr-photo") == asked, "an SDR preview is remembered")
        // An edit evicts the photo: its preview may have changed, so it is looked at again.
        pipeline.evict(ids: ["sdr-photo", "hdr-photo"])
        precondition(pipeline.cachedHDRPreview("hdr-photo") == nil)
        _ = await pipeline.hdrPreview("sdr-photo")
        precondition(requests("sdr-photo") > asked)
        // The server's full-size image, which Immich 4 makes HDR from a RAW original, through the Mac's HDR path.
        let server = await pipeline.hdrOriginal("hdr-raw", maxPixelSize: 1024, from: .server)
        precondition(server != nil && server!.contentHeadroom > 1)
        precondition(PreviewProtocol.served.lock.withLock { PreviewProtocol.served.requests["/api/assets/hdr-raw/original"] } == nil,
                     "a RAW original is never downloaded for HDR")

        // The Apple TV's: the full-size image fitted to the screen, decoded to HDR from the bytes already read, and kept.
        let screen = CGSize(width: 240, height: 135)
        _ = await pipeline.screenPhoto("hdr-tv", fitting: screen)
        let tv = await pipeline.hdrScreenPhoto("hdr-tv", fitting: screen)
        precondition(tv != nil && tv!.contentHeadroom > 1, "the full-size image decodes to HDR")
        precondition(tv!.width <= 240 && tv!.height <= 135, "fitted to the screen, as the SDR picture is")
        precondition(pipeline.cachedHDRScreenPhoto("hdr-tv") != nil)
        precondition(pipeline.cachedHDRPreview("hdr-tv") == nil, "kept apart from the iPhone's HDR previews")
        _ = await pipeline.screenPhoto("sdr-tv", fitting: screen)
        let sdrTV = await pipeline.hdrScreenPhoto("sdr-tv", fitting: screen)
        precondition(sdrTV == nil)
        let sdrRead = requests("sdr-tv")
        let sdrAgain = await pipeline.hdrScreenPhoto("sdr-tv", fitting: screen)
        precondition(sdrAgain == nil)
        precondition(requests("sdr-tv") == sdrRead, "an SDR full-size image is remembered")
        pipeline.evict(ids: ["hdr-tv"])
        precondition(pipeline.cachedHDRScreenPhoto("hdr-tv") == nil, "an edit forgets the HDR picture")

        // Which originals are looked at for HDR, which take the server's picture, and which have none.
        precondition(HDRPhotos.source(mimeType: "image/heic") == .original)
        precondition(HDRPhotos.source(mimeType: "image/JPEG") == .original)
        precondition(HDRPhotos.source(mimeType: "image/x-sony-arw") == .server)
        precondition(HDRPhotos.source(mimeType: "image/dng") == .server)
        precondition(HDRPhotos.source(mimeType: "image/gif") == nil)
        precondition(HDRPhotos.source(mimeType: "video/mp4") == nil)
        precondition(HDRPhotos.source(mimeType: nil) == nil)
        print("HDR preview checks passed: Immich 4's gain map previews and full-size images decode to HDR, SDR ones are remembered, RAW originals stay on the server.")
    }
}
