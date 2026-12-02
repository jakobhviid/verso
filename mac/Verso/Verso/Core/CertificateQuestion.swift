// What Verso asks on the Mac, the iPhone and the iPad when a server presents a certificate the system does not trust,
// nor the one trusted for the server (ARCHITECTURE.md, "A certificate of the server's own"; SPEC.md, "Signing in and
// credentials"), in the words Linux uses: whether to trust it, with what to compare. What the certificate says about
// itself is read by the core from its DER (`certificateDetails`), as iOS lets no app read a certificate's dates or
// issuer. Each platform draws it in its own controls (the Mac's CertificateQuestionSheet, the iPhone's).

import Foundation
import VersoCore
#if canImport(UIKit)
import UIKit
#endif

struct CertificateQuestion: Identifiable, Equatable, Sendable {
    /// One line of the certificate's details.
    struct Detail: Identifiable, Equatable, Sendable {
        let title: String
        let value: String
        /// A fingerprint, shown in a fixed-width font to compare pair by pair.
        let fingerprint: Bool
        var id: String { title }
    }

    /// The server it was presented for, as its certificates are trusted (ServerTrust).
    let server: URL
    /// The certificate's SHA-256 fingerprint, in pairs: what Trust This Certificate trusts.
    let sha256: String
    /// The server presented another certificate than the one trusted for it.
    let changed: Bool
    let host: String
    let heading: String
    let body: String
    let details: [Detail]

    var id: String { sha256 }

    @MainActor init(_ refused: ServerTrust.Refused, now: Date = .now) {
        let said = certificateDetails(der: refused.der)
        server = refused.server
        sha256 = refused.sha256
        changed = refused.trustedUntilNow != nil
        host = refused.host
        if changed {
            heading = tr("The Server's Certificate Changed", comment: "The title of the question Verso asks when an Immich server's certificate is not one the device trusts, when the server presents another certificate than the one trusted for it before.")
        } else {
            heading = tr("Trust This Server's Certificate?", comment: "The title of the question Verso asks when an Immich server's certificate is not one the device trusts, the first time.")
        }
        let device = Self.thisDevice
        var sentences = [changed
            ? tr("{server} presented another certificate than the one you trusted for it. If its certificate was renewed or replaced, that is expected; if not, someone between Verso and the server may be pretending to be it. Verso sends nothing to it until you decide.", ["server": host], comment: "In the question Verso asks when an Immich server's certificate is not one the device trusts, when the certificate changed. {server} is the server's address, as photos.example.org.")
            : tr("The certificate {server} presented is not one this {device} trusts. A server at home often has a certificate of its own, but anyone between Verso and the server could also be pretending to be it.", ["server": host, "device": device], comment: "In the question Verso asks when an Immich server's certificate is not one the device trusts, the first time. {server} is the server's address, as photos.example.org; {device} is Mac, iPhone, iPad or Apple TV.")]
        if let until = said.validUntil, until < now {
            sentences.append(tr("It expired on {date}.", ["date": Self.day(until)], comment: "In the question Verso asks when an Immich server's certificate is not one the device trusts: the certificate is out of date. {date} is a day, as the device writes dates."))
        } else if let from = said.validFrom, from > now {
            sentences.append(tr("It is not valid before {date}.", ["date": Self.day(from)], comment: "In the question Verso asks when an Immich server's certificate is not one the device trusts: the certificate is not valid yet. {date} is a day, as the device writes dates."))
        } else if refused.otherName {
            sentences.append(tr("It was not made for {server}.", ["server": host], comment: "In the question Verso asks when an Immich server's certificate is not one the device trusts: the certificate names another server. {server} is the server's address."))
        }
        sentences.append(tr("Trust it only if this fingerprint is your server's: on the server, “openssl x509 -noout -fingerprint -sha256 -in” with its certificate file shows it.", comment: "The last sentence of the question Verso asks when an Immich server's certificate is not one the device trusts. Keep the command in quotes as it is."))
        body = sentences.joined(separator: " ")
        let unknown = tr("Not stated", comment: "In the details of the question Verso asks when an Immich server's certificate is not one the device trusts: shown where the certificate does not say a value.")
        let stated = { (text: String) in text.trimmingCharacters(in: .whitespaces).isEmpty ? unknown : text }
        var details = [
            Detail(title: tr("Fingerprint (SHA-256)", comment: "In the details of the question Verso asks when an Immich server's certificate is not one the device trusts: the label of the certificate's fingerprint."), value: Self.lines(sha256), fingerprint: true),
            Detail(title: tr("Issued To", comment: "In the details of the question Verso asks when an Immich server's certificate is not one the device trusts: the label of whom the certificate was made for."), value: stated(said.subject), fingerprint: false),
            Detail(title: tr("Issued By", comment: "In the details of the question Verso asks when an Immich server's certificate is not one the device trusts: the label of who made the certificate."),
                   value: said.selfSigned ? tr("Itself (self-signed)", comment: "In the details of the question Verso asks when an Immich server's certificate is not one the device trusts: the certificate was made by the server itself.") : stated(said.issuer), fingerprint: false),
            Detail(title: tr("Valid From", comment: "In the details of the question Verso asks when an Immich server's certificate is not one the device trusts: the label of the day the certificate is valid from."), value: said.validFrom.map(Self.day) ?? unknown, fingerprint: false),
            Detail(title: tr("Valid Until", comment: "In the details of the question Verso asks when an Immich server's certificate is not one the device trusts: the label of the day the certificate is valid until."), value: said.validUntil.map(Self.day) ?? unknown, fingerprint: false),
        ]
        if let trusted = refused.trustedUntilNow {
            details.append(Detail(title: tr("Trusted Until Now", comment: "In the details of the question Verso asks when an Immich server's certificate is not one the device trusts: the label of the fingerprint of the certificate trusted before it changed."), value: Self.lines(trusted), fingerprint: true))
        }
        self.details = details
    }

    /// A fingerprint in lines of eight pairs, so it breaks between pairs rather than inside one.
    static func lines(_ fingerprint: String, pairs: Int = 8) -> String {
        let all = fingerprint.split(separator: ":")
        return stride(from: 0, to: all.count, by: pairs)
            .map { all[$0..<min($0 + pairs, all.count)].joined(separator: ":") }
            .joined(separator: "\n")
    }

    private static func day(_ date: Date) -> String {
        date.formatted(date: .long, time: .omitted)
    }

    /// "Mac", "Apple TV", "iPhone" or "iPad", as the question names the device that does not trust the certificate.
    @MainActor private static var thisDevice: String {
        #if os(macOS)
        "Mac"
        #elseif os(tvOS)
        "Apple TV"
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #endif
    }
}
