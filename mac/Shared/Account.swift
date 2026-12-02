// Where the app and the extension meet (ARCHITECTURE.md, "Verso Drive on the Mac"): the App Group container holds the
// server's address with the certificate trusted for it, config.toml and the extension's metadata store; a Keychain
// access group holds the credential.

import Foundation
import Security

enum AppGroup {
    /// The team-prefixed group both targets carry in their entitlements, read from Info.plist, where Xcode writes it
    /// with the signing team's prefix.
    static let identifier = infoString("VersoAppGroup")
    static let keychainGroup = infoString("VersoKeychainGroup")

    static var container: URL {
        guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier) else {
            fatalError("the App Group \(identifier) is missing from the entitlements")
        }
        return url
    }

    /// The server's address, as checked when signing in. Not secret, so a plain file.
    static var serverFile: URL { container.appendingPathComponent("server") }
    /// The certificate trusted for that server where the system does not trust its own: its SHA-256 fingerprint
    /// (ARCHITECTURE.md, "A certificate of the server's own"). Not secret either.
    static var certificateFile: URL { container.appendingPathComponent("certificate") }
    /// The account's email, when the sign-in told it (a password or single sign-on; an API key does not).
    static var emailFile: URL { container.appendingPathComponent("account") }
    /// The same settings table as on Linux (SPEC.md, "Configuration"); absent means the defaults.
    static var configFile: URL { container.appendingPathComponent("config.toml") }
    /// The settings' text, empty before any was changed.
    static var configText: String { (try? String(contentsOf: configFile, encoding: .utf8)) ?? "" }
    /// The extension's own files: the metadata store. Only the extension opens it.
    static var libraryDirectory: URL { container.appendingPathComponent("Library", isDirectory: true) }

    private static func infoString(_ key: String) -> String {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String, !value.isEmpty else {
            fatalError("\(key) is missing from Info.plist")
        }
        return value
    }
}

/// The signed-in account: the server's address and its credential, an API key or a session, and the certificate
/// trusted for the server, the gallery's account's (AccountVault), where there is one.
struct Account {
    let server: String
    let credential: Credential
    var certificate: String? = nil

    /// The certificate kept with the account: what Trust This Certificate and Forget in the app change, which the
    /// extension follows (`Library.trustCertificate`).
    static var keptCertificate: String? {
        (try? String(contentsOf: AppGroup.certificateFile, encoding: .utf8))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : $0 }
    }

    private static let service = "dev.hviid.Verso"
    private static let accessible = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String

    /// The account the app saved, or `nil` when nobody signed in (or the Keychain cannot be read).
    static func load() -> Account? {
        guard let server = try? String(contentsOf: AppGroup.serverFile, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines), !server.isEmpty else { return nil }
        var query = keychainQuery(server: server)
        query[kSecReturnData as String] = true
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let item = found as? [String: Any],
              let data = item[kSecValueData as String] as? Data, let kept = String(data: data, encoding: .utf8) else { return nil }
        // Kept by an earlier Verso, which let it travel: kept on this device, in place.
        if item[kSecAttrAccessible as String] as? String != accessible {
            SecItemUpdate(keychainQuery(server: server) as CFDictionary, [kSecAttrAccessible as String: accessible] as CFDictionary)
        }
        // The kind, a line break, and the secret.
        let parts = kept.split(separator: "\n", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        switch parts[0] {
        case "api-key": return Account(server: server, credential: .apiKey(key: parts[1]), certificate: keptCertificate)
        case "session": return Account(server: server, credential: .session(token: parts[1]), certificate: keptCertificate)
        default: return nil
        }
    }

    /// Keep the account: the credential in the Keychain, readable by the extension after the first unlock and kept on
    /// this device (a backup, Quick Start or Migration Assistant never carries it to another), and the address beside
    /// it.
    func save() throws {
        Account.forget()
        let kept: String
        switch credential {
        case .apiKey(let key): kept = "api-key\n\(key)"
        case .session(let token): kept = "session\n\(token)"
        }
        var item = Account.keychainQuery(server: server)
        item[kSecValueData as String] = Data(kept.utf8)
        item[kSecAttrAccessible as String] = Account.accessible
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        try FileManager.default.createDirectory(at: AppGroup.container, withIntermediateDirectories: true)
        try server.write(to: AppGroup.serverFile, atomically: true, encoding: .utf8)
        if let certificate {
            try certificate.write(to: AppGroup.certificateFile, atomically: true, encoding: .utf8)
        } else {
            try? FileManager.default.removeItem(at: AppGroup.certificateFile)
        }
    }

    /// The signed-in account's email, when known.
    static var email: String? {
        (try? String(contentsOf: AppGroup.emailFile, encoding: .utf8)).flatMap { $0.isEmpty ? nil : $0 }
    }

    static func keepEmail(_ email: String?) {
        if let email {
            try? email.write(to: AppGroup.emailFile, atomically: true, encoding: .utf8)
        } else {
            try? FileManager.default.removeItem(at: AppGroup.emailFile)
        }
    }

    /// Forget the account: the credential, the address, the certificate trusted for it, the email and the last
    /// status. Nothing else is touched.
    static func forget() {
        try? FileManager.default.removeItem(at: AppGroup.emailFile)
        try? FileManager.default.removeItem(at: AppGroup.certificateFile)
        try? FileManager.default.removeItem(at: Status.file)
        if let server = try? String(contentsOf: AppGroup.serverFile, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines) {
            SecItemDelete(keychainQuery(server: server) as CFDictionary)
        }
        try? FileManager.default.removeItem(at: AppGroup.serverFile)
    }

    private static func keychainQuery(server: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: server,
            kSecAttrAccessGroup as String: AppGroup.keychainGroup,
            kSecUseDataProtectionKeychain as String: true,
        ]
    }
}

struct KeychainError: LocalizedError {
    let status: OSStatus

    var errorDescription: String? {
        let detail = (SecCopyErrorMessageString(status, nil) as String?) ?? "\(status)"
        return tr("The Keychain refused the credential: {detail}", ["detail": detail],
                  comment: "An error when Verso cannot keep or read the account's credential in the Mac's Keychain. {detail} is the system's own explanation, or its error number.")
    }
}
