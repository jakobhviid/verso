import Foundation
import ImageIO
import UniformTypeIdentifiers

/// HEIC, HEIF and AVIF originals as JPEG, for Export as JPEG… and a drag out with Option held (ARCHITECTURE.md,
/// "Verso on the Mac", "Dragging originals out"): the picture at quality 0.9, with the original's metadata (its EXIF,
/// GPS and orientation) and colour profile, through ImageIO. Every other original stays as it is, videos and RAW
/// included: the same rule as Linux's Shift-drag and Download as JPEG…. The iPhone's and the iPad's drags compile it
/// too (`OriginalTransfer`), and never ask for it.
enum JPEGConversion {
    /// The originals' extensions that become JPEG, lower case.
    static let extensions: Set<String> = ["heic", "heif", "hif", "avif"]

    /// Whether an original of this name becomes JPEG.
    static func converts(_ name: String) -> Bool {
        extensions.contains((name as NSString).pathExtension.lowercased())
    }

    /// The JPEG's name for an original: the same name with .jpg.
    static func jpegName(_ name: String) -> String {
        (name as NSString).deletingPathExtension + ".jpg"
    }

    /// Writes the picture of `source` as a JPEG at `destination`, its metadata and colour profile with it.
    static func convert(_ source: URL, to destination: URL) throws {
        guard let input = CGImageSourceCreateWithURL(source as CFURL, nil), CGImageSourceGetCount(input) > 0,
              let output = CGImageDestinationCreateWithURL(destination as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let options = [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary
        CGImageDestinationAddImageFromSource(output, input, CGImageSourceGetPrimaryImageIndex(input), options)
        guard CGImageDestinationFinalize(output) else {
            try? FileManager.default.removeItem(at: destination)
            throw CocoaError(.fileWriteUnknown)
        }
    }
}
