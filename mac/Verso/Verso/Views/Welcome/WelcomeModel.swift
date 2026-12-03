// The welcome, "Welcome to Verso", on the Mac, the iPhone and the iPad (ROADMAP.md, "The library as Photos or as Immich,
// and the welcome"; SPEC.md, "The welcome"): a few pages, each showing a setting that stays where it is and changing it
// there, shown once on each device and again from the menu. Which pages a device has still to see, and the settings a
// look sets, come from the shared core (`verso_core::welcome`), as on Linux.

import Foundation
import Observation
import VersoCore

/// A page of the welcome, by the core's code.
enum WelcomePage: String, CaseIterable, Identifiable {
    case look, more, drive, backup

    var id: Self { self }
}

/// Like Apple Photos or like Immich: the grid's two settings at once (GridLooks).
enum WelcomeLook: String, CaseIterable, Identifiable {
    case photos, immich

    var id: Self { self }
}

/// What the welcome shows and changes while it is open.
@MainActor @Observable final class WelcomeModel: Identifiable {
    let pages: [WelcomePage]
    var index = 0
    /// The look chosen, or none: on a new device until one is, on another where the settings are a mix of the two.
    private(set) var look: WelcomeLook?
    /// The device starts with nothing chosen and Continue waits for a choice (a new device's first welcome).
    let choiceNeeded: Bool
    /// The newest photos of the library, the newest first, for the looks' pictures and Verso Drive's.
    private(set) var newest: [AssetItem] = []
    /// The account's settings in Immich (Folders, Tags), once read; none where the server has none or the sign-in may
    /// not read them.
    private(set) var preferences: AccountPreferences?
    /// Why a change to the account's settings in Immich did not save.
    var preferencesError: String?

    let services: AccountServices
    @ObservationIgnored private let defaults: UserDefaults

    /// The pages a device has still to see, or every page (Welcome to Verso… from the menu); `choiceNeeded` on a
    /// device that signed in for the first time in this run and has seen no welcome.
    init(services: AccountServices, pages: [WelcomePage], choiceNeeded: Bool, defaults: UserDefaults = .standard) {
        self.services = services
        self.pages = pages
        self.choiceNeeded = choiceNeeded
        self.defaults = defaults
        look = choiceNeeded ? nil : Self.currentLook(defaults)
    }

    var page: WelcomePage? { pages.indices.contains(index) ? pages[index] : nil }
    var isLast: Bool { index >= pages.count - 1 }

    /// Continue goes on, except on the looks' page of a new device until one is chosen.
    var canContinue: Bool { page != .look || !choiceNeeded || look != nil }

    // MARK: Which pages, when

    /// The pages this device has not seen, in order: Verso Drive's wherever the platform has a drive (every Apple one),
    /// backing up's where it may back up (the iPhone and the iPad, signed in to a server of their own).
    static func unseen(backup: Bool, defaults: UserDefaults = .standard) -> [WelcomePage] {
        let seen = defaults.string(forKey: welcomeKeys().seen) ?? ""
        return welcomeUnseen(seen: seen, drive: true, backup: backup).compactMap(WelcomePage.init(rawValue:))
    }

    /// Every page this platform shows, for Welcome to Verso….
    static func all(backup: Bool) -> [WelcomePage] {
        welcomeUnseen(seen: "", drive: true, backup: backup).compactMap(WelcomePage.init(rawValue:))
    }

    /// The pages count as seen, whether the welcome was finished or closed.
    func finish() {
        let key = welcomeKeys().seen
        let seen = defaults.string(forKey: key) ?? ""
        defaults.set(welcomeSeenWith(seen: seen, pages: pages.map(\.rawValue)), forKey: key)
    }

    #if DEBUG
    /// A run signed in by script (`-signInServer`) has seen the welcome, kept in no setting, so it stands in no check's
    /// way; `-askWelcome YES` shows it, for its own check.
    static func answerForScriptedSignIn() {
        let defaults = UserDefaults.standard
        let scripted = defaults.string(forKey: "signInServer") != nil
            || ProcessInfo.processInfo.environment["VERSO_SIGN_IN_SERVER"] != nil
        guard scripted, !defaults.bool(forKey: "askWelcome") else { return }
        defaults.register(defaults: [welcomeKeys().seen: WelcomePage.allCases.map(\.rawValue).joined(separator: ",")])
    }
    #endif

    // MARK: Your Library

    /// The look the device's settings are, if they are one.
    static func currentLook(_ defaults: UserDefaults) -> WelcomeLook? {
        let grid = WelcomeGrid(newestEnd: GridNewestEnd.kept(defaults).rawValue,
                               monthHeadings: GridMonthHeadings.shown(defaults), squares: nil)
        return welcomeLookOf(grid: grid).flatMap(WelcomeLook.init(rawValue:))
    }

    /// Sets the look's settings at once, as View Options would.
    func choose(_ chosen: WelcomeLook) {
        look = chosen
        guard let settings = welcomeLookSettings(look: chosen.rawValue) else { return }
        defaults.set(settings.newestEnd, forKey: GridNewestEnd.storageKey)
        defaults.set(settings.monthHeadings, forKey: GridMonthHeadings.storageKey)
        #if os(iOS)
        // The pinch on from the densest level into Months and Years is Photos' and not Immich's.
        defaults.set(chosen == .photos, forKey: GridZoom.pinchesOnKey)
        #endif
    }

    /// The library's newest photos, for the pictures.
    func loadNewest() async {
        guard newest.isEmpty else { return }
        let found = try? await services.client.metadataSearch(visibility: "timeline", order: "desc",
                                                               page: ImmichClient.SearchPage(page: 1), size: 16)
        newest = (found?.items ?? []).map(AssetItem.init)
    }

    // MARK: More in Your Library

    /// The account's settings in Immich, for Folders and Tags.
    func loadPreferences() async {
        guard preferences == nil else { return }
        let services = services
        preferences = try? await services.queuePreferences { try await services.client.accountPreferences() }
    }

    /// Folders or Tags switched in Immich, for every app the account uses; Tags also shows a tag on the photos that have
    /// one (Show Tags on Photos).
    func setFeature(_ feature: WritableKeyPath<AccountPreferences, AccountPreferences.Feature?>, on: Bool) {
        guard let base = preferences else { return }
        var changes = AccountPreferences()
        changes[keyPath: feature] = AccountPreferences.Feature(enabled: on)
        var shown = base
        shown[keyPath: feature]?.enabled = on
        preferences = shown
        if feature == \AccountPreferences.tags { defaults.set(on, forKey: TaggedPhotos.shownKey) }
        let services = services
        Task {
            do {
                let stored = try await services.queuePreferences { try await services.client.updateAccountPreferences(changes) }
                services.setPreferences(stored)
                preferences = stored
            } catch {
                services.handle(error)
                preferencesError = error.localizedDescription
                preferences = base
            }
        }
    }
}
