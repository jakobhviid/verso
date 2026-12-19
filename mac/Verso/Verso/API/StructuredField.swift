import Foundation

/// RFC 9651 structured field values, as Immich's resumable uploads read their headers (`X-Immich-Asset-Data`).
enum StructuredField {
    /// Text as a string, or as a display string (`%"..."`, UTF-8 percent-encoded) when it is not printable ASCII, as
    /// Immich asks for a name in any other script.
    static func string(_ text: String) -> String {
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
}
