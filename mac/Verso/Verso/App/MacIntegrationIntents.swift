import AppIntents
import Observation

@MainActor @Observable
final class MacIntegrationRouter {
    static let shared = MacIntegrationRouter()
    weak var app: AppModel?
    var pending: [MacWindowRoute] = []
    var widgetLinks: [WidgetFeed.Link] = [] // Widget
    var crosslinks: [String] = [] // Crosslink: links other apps sent, as they came
}

struct SearchPhotosIntent: AppIntent {
    static let title = LocalizedStringResource("Search Photos", table: "Verso", comment: "The name of Verso's Shortcuts action that searches the library in a new window, in the Shortcuts app and Spotlight.")
    static let description = IntentDescription(LocalizedStringResource("Search your signed-in Immich library in a new window.", table: "Verso", comment: "The description of Verso's Search Photos action in the Shortcuts app."))
    static let openAppWhenRun = true
    @Parameter(title: LocalizedStringResource("Search", table: "Verso", comment: "In the Shortcuts app: the label of the Search Photos action's field for the words to search for. A noun, the search text.")) var query: String

    @MainActor func perform() async throws -> some IntentResult {
        _ = try MacIntentAccount.require()
        MacIntegrationRouter.shared.pending.append(MacWindowRoute(query: query))
        return .result()
    }
}

struct OpenAlbumIntent: AppIntent {
    static let title = LocalizedStringResource("Open Album", table: "Verso", comment: "The name of Verso's Shortcuts action that opens an album by its name, in the Shortcuts app and Spotlight.")
    static let description = IntentDescription(LocalizedStringResource("Open an Immich album by its exact name.", table: "Verso", comment: "The description of Verso's Open Album action in the Shortcuts app."))
    static let openAppWhenRun = true
    @Parameter(title: LocalizedStringResource("Album Name", table: "Verso", comment: "In the Shortcuts app: the label of the Open Album action's field for the name of the album to open.")) var name: String

    @MainActor func perform() async throws -> some IntentResult {
        let account = try MacIntentAccount.require()
        let client = ImmichClient(serverURL: account.serverURL, apiURL: account.apiURL, credential: account.credential)
        let matches = try await client.albums().filter { $0.albumName.localizedCaseInsensitiveCompare(name) == .orderedSame }
        guard matches.count == 1, let album = matches.first else { throw MacIntentError.albumName }
        let current = try MacIntentAccount.require()
        guard current.apiURL == account.apiURL, current.credential == account.credential else { throw MacIntentError.signIn }
        MacIntegrationRouter.shared.pending.append(MacWindowRoute(albumID: album.id))
        return .result()
    }
}

@MainActor private enum MacIntentAccount {
    static func require() throws -> AccountStore.Account {
        guard let services = MacIntegrationRouter.shared.app?.services,
              let account = (try? AccountVault.load())?.account,
              account.apiURL == services.client.apiURL,
              account.credential == services.client.credential else { throw MacIntentError.signIn }
        return account
    }
}

private enum MacIntentError: LocalizedError {
    case signIn, albumName
    var errorDescription: String? {
        switch self {
        case .signIn: tr("Sign in to Verso first.", comment: "The error a Shortcuts action of Verso's gives while Verso is signed out.")
        case .albumName: tr("Choose a unique, existing album name.", comment: "The error Verso's Open Album action gives in Shortcuts when no album, or more than one, has the name given.")
        }
    }
}

struct VersoShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        // Translators: What a person says to Siri, or types in Spotlight, to search Verso's library. Keep
        // ${applicationName}, which is the app's name, Verso.
        AppShortcut(intent: SearchPhotosIntent(), phrases: ["Search photos in \(.applicationName)"],
                    shortTitle: LocalizedStringResource("Search Photos", table: "Verso", comment: "The name of Verso's Shortcuts action that searches the library in a new window, in the Shortcuts app and Spotlight."), systemImageName: "magnifyingglass")
        // Translators: What a person says to Siri, or types in Spotlight, to open an album in Verso. Keep
        // ${applicationName}, which is the app's name, Verso.
        AppShortcut(intent: OpenAlbumIntent(), phrases: ["Open album in \(.applicationName)"],
                    shortTitle: LocalizedStringResource("Open Album", table: "Verso", comment: "The name of Verso's Shortcuts action that opens an album by its name, in the Shortcuts app and Spotlight."), systemImageName: "rectangle.stack")
    }
}
