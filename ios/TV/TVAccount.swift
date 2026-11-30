import Foundation
import Security

/// The server and the read-only key the iPhone made for this TV, kept in the TV's Keychain. The person never sees the key:
/// the iPhone makes it and hands it over, and Forget on the iPhone's Apple TV page, or deleting it in Immich, ends it.
/// With Manage Photos on, a second key beside it, which may change and delete photos alone. Immich's public demo, which
/// makes no keys, is a session of its own instead (Try the Demo), from the sign-in Immich publishes for it.
struct TVAccount: Codable, Sendable {
    let server: String
    let key: String
    var changeKey: String?
    /// The demo's session, in place of a key.
    var demoSession: String?

    /// Immich's public demo, with the sign-in Immich publishes for it, as the iPhone's Try the Demo has it.
    static let demo = (server: "https://demo.immich.app", email: "demo@immich.app", password: "demo")

    var isDemo: Bool { demoSession != nil }

    private static let service = (Bundle.main.bundleIdentifier ?? "dev.hviid.Verso") + ".tv-account"

    static func load() -> TVAccount? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(TVAccount.self, from: data)
    }

    func save() {
        Self.remove()
        guard let data = try? JSONEncoder().encode(self) else { return }
        let item: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Self.service,
                                   kSecValueData as String: data,
                                   kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        SecItemAdd(item as CFDictionary, nil)
    }

    static func remove() {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service] as CFDictionary)
    }
}
