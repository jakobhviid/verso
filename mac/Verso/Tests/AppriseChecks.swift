// Offline checks for Immich Features' Apprise settings: the preferences' group, and where the server sends
// notifications through Apprise. No app, account or server access.
import Foundation
import Synchronization

/// Answers as an Immich v4 server whose admin turned Apprise on (`apprise` "on"), on without tags for accounts
/// ("untagged"), or off.
final class AppriseProtocol: URLProtocol, @unchecked Sendable {
    static let apprise = Mutex("on")
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let setting = Self.apprise.withLock { $0 }
        let (status, body): (Int, String) = switch request.url!.path {
        case "/api/config": (200, #"{"notifications":{"apprise":{"enabled":\#(setting != "off")},"smtp":{"enabled":false}}}"#)
        case "/api/notifications/apprise/tags" where setting == "on": (200, #"{"enabled":true,"tags":["family","me"]}"#)
        case "/api/notifications/apprise/tags": (200, #"{"enabled":false,"tags":[]}"#)
        default: (404, #"{"message":"Not found"}"#)
        }
        client!.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!,
                            cacheStoragePolicy: .notAllowed)
        client!.urlProtocol(self, didLoad: Data(body.utf8))
        client!.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main struct AppriseChecks {
    static func main() async throws {
        let stored = #"""
            {"emailNotifications":{"enabled":true,"albumInvite":true,"albumUpdate":true},
             "appriseNotifications":{"enabled":true,"albumInvite":true,"albumUpdate":false,"urls":["discord://a/b"],"useServerConfig":false,"tag":""}}
            """#
        let preferences = try JSONDecoder().decode(AccountPreferences.self, from: Data(stored.utf8))
        precondition(preferences.appriseNotifications?.urls == ["discord://a/b"] && preferences.appriseNotifications?.albumUpdate == false)
        var changed = preferences
        changed.appriseNotifications?.useServerConfig = true
        changed.appriseNotifications?.tag = "family"
        let changes = changed.changes(from: preferences)
        precondition(changes.emailNotifications == nil && changes.appriseNotifications?.tag == "family", "only the group that changed")
        let sent = try JSONSerialization.jsonObject(with: JSONEncoder().encode(changes)) as! [String: Any]
        precondition(Set(sent.keys) == ["appriseNotifications"])
        let older = try JSONDecoder().decode(AccountPreferences.self, from: Data(#"{"emailNotifications":{"enabled":true}}"#.utf8))
        precondition(older.appriseNotifications == nil, "a 3.x server has no Apprise group, and the section shows none")

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AppriseProtocol.self]
        let client = ImmichClient(serverURL: URL(string: "https://example.com")!, apiURL: URL(string: "https://example.com/api")!,
                                  credential: .accessToken("test"), session: URLSession(configuration: config))
        let on = await client.appriseSetup()
        precondition(on == AppriseTags(enabled: true, tags: ["family", "me"]))
        AppriseProtocol.apprise.withLock { $0 = "untagged" }
        let untagged = await client.appriseSetup()
        precondition(untagged == AppriseTags(enabled: false, tags: []), "URLs alone")
        AppriseProtocol.apprise.withLock { $0 = "off" }
        let off = await client.appriseSetup()
        precondition(off == nil, "hidden while the admin has not turned Apprise on")
        print("Apprise checks passed: the preferences' group and its changes, and where the server sends through Apprise.")
    }
}
