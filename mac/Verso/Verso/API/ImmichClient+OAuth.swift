import CryptoKit
import Foundation
import Security

/// One browser sign-in (OIDC), the way the Immich mobile app does it: the server is the OAuth client, the app sends a
/// PKCE challenge (S256) and a state, and the identity provider ends at the mobile app's redirect URI. Servers set up
/// for the phone app already allow that URI, so no server or provider changes are needed. On servers with Immich's
/// "mobile redirect override", the provider goes to `<server>/api/oauth/mobile-redirect`, which bounces to the same URI.
struct OAuthAttempt: Sendable {
    static let redirectURI = "app.immich:///oauth-callback"
    static let callbackScheme = "app.immich"

    let state: String
    let codeVerifier: String
    var codeChallenge: String { Self.challenge(for: codeVerifier) }

    /// Fresh secrets: a 256-bit verifier and a 128-bit state.
    init() throws {
        try self.init(state: Self.randomText(byteCount: 16), codeVerifier: Self.randomText(byteCount: 32))
    }

    init(state: String, codeVerifier: String) {
        self.state = state
        self.codeVerifier = codeVerifier
    }

    /// The S256 challenge for a verifier (RFC 7636, section 4.2).
    static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    /// Whether the address the provider sent the browser to ends this attempt: it carries a code and our state.
    func isRedirect(_ redirect: URL) -> Bool {
        let items = Self.queryItems(redirect)
        return items["code"]?.isEmpty == false && items["state"] == state
    }

    /// The provider's refusal (`error`, with our state), as a message for people.
    func refusal(in redirect: URL) -> String? {
        let items = Self.queryItems(redirect)
        guard let error = items["error"], items["state"] == state else { return nil }
        return items["error_description"].flatMap { $0.isEmpty ? nil : $0 } ?? error
    }

    private static func queryItems(_ url: URL) -> [String: String] {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(items.compactMap { item in item.value.map { (item.name, $0) } }, uniquingKeysWith: { first, _ in first })
    }

    private static func randomText(byteCount: Int) throws -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        guard SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes) == errSecSuccess else { throw OAuthError.noRandomness }
        return base64URL(Data(bytes))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

enum OAuthError: LocalizedError {
    case noRandomness
    case invalidProviderURL
    case refused(String)
    case otherAttempt

    var errorDescription: String? {
        switch self {
        case .noRandomness:
            tr("Couldn't start single sign-on. Please try again.", comment: "An error while signing in with single sign-on (the server's own sign-in page, often OAuth).")
        case .invalidProviderURL:
            tr("The server sent a sign-in address that can't be opened.", comment: "An error while signing in with single sign-on (the server's own sign-in page, often OAuth).")
        case .refused(let message):
            tr("The sign-in provider refused: {reason}", ["reason": message], comment: "An error while signing in with single sign-on (the server's own sign-in page, often OAuth). {reason} is the provider's own words.")
        case .otherAttempt:
            tr("That sign-in belongs to another attempt. Please sign in again.", comment: "An error while signing in with single sign-on (the server's own sign-in page, often OAuth).")
        }
    }
}

/// The ways a server lets people sign in, from its public configuration.
struct SignInOptions: Sendable {
    var passwordLogin = true
    /// The single sign-on button's label, as Immich's web app shows it; nil when the server has no single sign-on.
    var oauthButton: String?
}

extension ImmichClient {
    /// How the server lets people sign in: `GET /public/config`, which needs no account. It replaces the deprecated
    /// `/server/features` and `/server/config` for this, on every supported version. A server that does not answer
    /// gets the defaults: passwords, and no single sign-on.
    func signInOptions() async -> SignInOptions {
        struct Switch: Decodable { var enabled: Bool? }
        struct OAuth: Decodable { var enabled: Bool?; var buttonText: String? }
        struct Config: Decodable { var oauth: OAuth?; var passwordLogin: Switch? }
        guard let config: Config = try? await get("public/config") else { return SignInOptions() }
        var options = SignInOptions(passwordLogin: config.passwordLogin?.enabled ?? true)
        if config.oauth?.enabled == true {
            let text = config.oauth?.buttonText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            options.oauthButton = text.isEmpty ? tr("Sign in with SSO", comment: "The button in the sign-in window that signs in with the server's own sign-in page, when the server names it no other way. SSO is single sign-on.") : text
        }
        return options
    }

    /// Starts browser sign-in: the identity provider's address to open.
    func oauthAuthorize(_ attempt: OAuthAttempt) async throws -> URL {
        struct Body: Encodable { let redirectUri: String; let state: String; let codeChallenge: String }
        struct Answer: Decodable { let url: String }
        let answer: Answer = try await send("POST", "oauth/authorize", body: Body(
            redirectUri: OAuthAttempt.redirectURI, state: attempt.state, codeChallenge: attempt.codeChallenge))
        guard let url = URL(string: answer.url), ["http", "https"].contains(url.scheme?.lowercased()) else {
            throw OAuthError.invalidProviderURL
        }
        return url
    }

    /// Finishes browser sign-in with the address the provider sent the browser to. The answer holds a session token.
    func oauthCallback(_ redirect: URL, _ attempt: OAuthAttempt) async throws -> LoginResponse {
        if let refusal = attempt.refusal(in: redirect) { throw OAuthError.refused(refusal) }
        guard attempt.isRedirect(redirect) else { throw OAuthError.otherAttempt }
        struct Body: Encodable { let url: String; let state: String; let codeVerifier: String }
        return try await send("POST", "oauth/callback", body: Body(
            url: redirect.absoluteString, state: attempt.state, codeVerifier: attempt.codeVerifier))
    }
}
