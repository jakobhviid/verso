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

    static func randomText(byteCount: Int) throws -> String {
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

/// One passkey sign-in, as Immich's mobile app does it on Immich v4: the server's own web page (`/auth/passkey`) is
/// opened with a PKCE challenge, asks the system for the passkey, and sends the browser to
/// `app.immich:///passkey-callback` with a one-time code made for that challenge, which only this verifier exchanges for
/// a session (`POST /auth/exchange`). Passkeys need the server's https address, which they were made for.
struct PasskeyAttempt: Sendable {
    static let redirectPrefix = "app.immich:///passkey-callback"

    let codeVerifier: String
    var codeChallenge: String { OAuthAttempt.challenge(for: codeVerifier) }

    /// A fresh 256-bit verifier.
    init() throws { codeVerifier = try OAuthAttempt.randomText(byteCount: 32) }
    init(codeVerifier: String) { self.codeVerifier = codeVerifier }

    /// The server's passkey page, at the origin of its API address: where the web app, and the passkeys, are.
    func page(apiURL: URL) -> URL? {
        guard apiURL.scheme?.lowercased() == "https", let host = apiURL.host() else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.port = apiURL.port
        components.path = "/auth/passkey"
        components.fragment = "codeChallenge=\(codeChallenge)"
        return components.url
    }

    /// The code in the page's redirect, or nil when the person cancelled the passkey (no code and no error). The page's
    /// failure, in its own words, is thrown.
    func code(in redirect: URL) throws -> String? {
        guard redirect.absoluteString.hasPrefix(Self.redirectPrefix) else { throw OAuthError.otherAttempt }
        let items = URLComponents(url: redirect, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty { return code }
        if let error = items.first(where: { $0.name == "error" })?.value, !error.isEmpty { throw OAuthError.passkeyFailed(error) }
        return nil
    }
}

enum OAuthError: LocalizedError {
    case noRandomness
    case invalidProviderURL
    case refused(String)
    case otherAttempt
    case passkeyFailed(String)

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
        case .passkeyFailed(let message):
            tr("Signing in with a passkey failed: {reason}", ["reason": message], comment: "An error while signing in with a passkey on the Immich server's own page. {reason} is what the page said, in English, as \"NotAllowedError: The operation either timed out\".")
        }
    }
}

/// The ways a server lets people sign in, from its public configuration.
struct SignInOptions: Sendable {
    var passwordLogin = true
    /// The single sign-on button's label, as Immich's web app shows it; nil when the server has no single sign-on.
    var oauthButton: String?
    /// Passkeys are on (`passkey`); signing in with one is offered on Immich v4 over https alone (`offersPasskey`).
    var passkey = false

    /// Signing in with a passkey on the server's page: Immich v4 with passkeys on, at an https address.
    func offersPasskey(apiURL: URL, version: ServerVersion?) -> Bool {
        passkey && (version?.major ?? 0) >= 4 && apiURL.scheme?.lowercased() == "https"
    }
}

extension ImmichClient {
    /// How the server lets people sign in: `GET /public/config`, which needs no account. It replaces the deprecated
    /// `/server/features` and `/server/config` for this, on every supported version. A server that does not answer
    /// gets the defaults: passwords, and no single sign-on.
    func signInOptions() async -> SignInOptions {
        struct Switch: Decodable { var enabled: Bool? }
        struct OAuth: Decodable { var enabled: Bool?; var buttonText: String? }
        struct Config: Decodable { var oauth: OAuth?; var passwordLogin: Switch?; var passkey: Switch? }
        guard let config: Config = try? await get("public/config") else { return SignInOptions() }
        var options = SignInOptions(passwordLogin: config.passwordLogin?.enabled ?? true, passkey: config.passkey?.enabled ?? false)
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

    /// Finishes a passkey sign-in with the code the server's page sent the browser back with (`POST /auth/exchange`,
    /// Immich v4). The answer holds a session token.
    func exchangeAuthCode(_ code: String, _ attempt: PasskeyAttempt) async throws -> LoginResponse {
        struct Body: Encodable { let code: String; let codeVerifier: String }
        return try await send("POST", "auth/exchange", body: Body(code: code, codeVerifier: attempt.codeVerifier))
    }
}
