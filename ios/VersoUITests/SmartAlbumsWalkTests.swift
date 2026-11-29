// A walk through smart albums on the iPhone, keeping a screenshot of each step: Smart Albums turned on in the
// account's sheet, New Smart Album from Albums' New Album menu, the sheet with its name and Favorites Only, its page
// opening as it is saved, the Albums page with it, and the album deleted and the switch turned off again, as a fresh
// install has them. It signs Verso Dev in to a lab server where one is given (TEST_RUNNER_IMMICH_URL and
// TEST_RUNNER_IMMICH_API_KEY to xcodebuild), else to Immich's demo, and changes nothing on the server: a smart album is
// kept on the device.

import XCTest

final class SmartAlbumsWalkTests: XCTestCase {
    private let albumName = "Verso Walk Favorites"

    @MainActor
    func testSmartAlbumsWalk() throws {
        continueAfterFailure = false
        let application = XCUIApplication()
        let environment = ProcessInfo.processInfo.environment
        if let server = environment["IMMICH_URL"], let key = environment["IMMICH_API_KEY"] {
            application.launchArguments = ["-signInServer", server, "-signInAPIKey", key]
        } else {
            application.launchArguments = ["-signInServer", "https://demo.immich.app",
                                           "-signInEmail", "demo@immich.app", "-signInPassword", "demo"]
        }
        application.launch()
        XCTAssertTrue(application.buttons["Select"].waitForExistence(timeout: 45), "the Library shows once signed in")
        let window = application.windows.firstMatch

        setSmartAlbums(true, application)
        goToTab("Albums", application)
        let newAlbum = application.buttons["New Album"].firstMatch
        XCTAssertTrue(newAlbum.waitForExistence(timeout: 10), "Albums' New Album menu")
        newAlbum.tap()
        settle(1)
        keep("02 New Album's menu", application)
        application.buttons["New Smart Album"].firstMatch.tap()
        settle()

        let name = application.textFields["Name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10), "the smart album's name")
        name.tap()
        name.typeText(albumName)
        let favorites = application.switches["Favorites Only"].firstMatch
        // Down the form a little at a time, as the keyboard and the bar cover its ends.
        for _ in 0..<8 where !favorites.isHittable {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
            settle(1)
        }
        for _ in 0..<4 where !favorites.isHittable { window.swipeDown(); settle(1) }
        favorites.switches.firstMatch.tap()
        settle(1)
        keep("03 The smart album's rules, its note at the foot", application)
        application.buttons["Save"].firstMatch.tap()
        settle(6)
        keep("04 Its page, opened as it is saved", application)
        XCTAssertTrue(application.staticTexts[albumName].exists, "the smart album's page")

        application.navigationBars.buttons["BackButton"].firstMatch.tap()
        settle(4)
        keep("05 Albums with the smart album", application)
        let card = application.buttons.containing(.staticText, identifier: albumName).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "the smart album among the albums")

        // Each of the walk's own deleted from its page, one a run that failed may have left among them.
        for _ in 0..<3 where card.exists {
            card.tap()
            settle(6)
            let menu = application.buttons["Smart Album"].firstMatch
            XCTAssertTrue(menu.waitForExistence(timeout: 10), "the smart album's menu")
            menu.tap()
            settle(1)
            application.buttons["Delete Smart Album"].firstMatch.tap()
            settle(1)
            application.buttons["Delete Smart Album"].firstMatch.tap()
            settle(4)
        }
        keep("06 Deleted", application)
        XCTAssertFalse(card.exists, "the smart album is gone")
        setSmartAlbums(false, application)
    }

    /// Smart Albums in the account's Verso Settings, set as a person sets it, the sheet closed again.
    @MainActor
    private func setSmartAlbums(_ on: Bool, _ application: XCUIApplication) {
        goToTab("Library", application)
        let account = application.buttons["Account"].firstMatch
        XCTAssertTrue(account.waitForExistence(timeout: 10), "the account's button")
        account.tap()
        settle()
        let settings = application.buttons["Verso Settings"].firstMatch
        for _ in 0..<6 where !settings.isHittable { application.swipeUp() }
        XCTAssertTrue(settings.isHittable, "the account's sheet offers Verso Settings")
        settings.tap()
        settle()
        let toggle = application.switches["Smart Albums"].firstMatch
        for _ in 0..<6 where !toggle.isHittable { application.swipeUp() }
        XCTAssertTrue(toggle.isHittable, "Verso Settings offers Smart Albums")
        if (toggle.value as? String == "1") != on { toggle.switches.firstMatch.tap() }
        XCTAssertEqual(toggle.value as? String == "1", on, "Smart Albums is \(on ? "on" : "off")")
        settle(1)
        keep(on ? "01 Smart Albums turned on" : "07 Smart Albums turned off", application)
        application.navigationBars["Verso Settings"].buttons.element(boundBy: 0).tap()
        settle(1)
        application.navigationBars["Account"].buttons.element(boundBy: 0).tap()
        settle()
    }

    /// A tab, from a page pushed in another: back out until the tab bar shows it, opening the bar where it has
    /// collapsed to the selected tab and Search.
    @MainActor
    private func goToTab(_ name: String, _ application: XCUIApplication) {
        let tab = application.tabBars.buttons[name].firstMatch
        for _ in 0..<8 where !tab.isHittable {
            let back = application.navigationBars.buttons["BackButton"].firstMatch
            if back.exists { back.tap() } else { application.tabBars.buttons.element(boundBy: 0).tap() }
            settle(1.5)
        }
        tab.tap()
        settle()
    }

    private func settle(_ seconds: TimeInterval = 2.5) {
        Thread.sleep(forTimeInterval: seconds)
    }

    @MainActor
    private func keep(_ name: String, _ application: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: application.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
