// A walk through the server's folders as cards and the tag mark, keeping a screenshot of each: Collections' Folders
// opening at its cards (Immich's demo has some 26,000 folders, so it also shows the page coming up quickly from a
// large tree), scrolled, a folder's cards and a folder of photos; then Show Tags on Photos turned on in the account's
// sheet, the Library's tagged photos with the mark (the lab's showcase server tags them all; the demo's newest have
// none), and the switch turned off again. It signs Verso Dev in to a lab server
// where one is given, else to Immich's demo as the other walks do, only reads there, and leaves the switch off, as a
// fresh install has it.

import XCTest

final class FoldersAndTagsWalkTests: XCTestCase {
    @MainActor
    func testFoldersAndTagsWalk() throws {
        continueAfterFailure = true
        let application = XCUIApplication()
        // A lab server where one is given (TEST_RUNNER_IMMICH_URL and TEST_RUNNER_IMMICH_API_KEY to xcodebuild), as the
        // demo is everyone's and its Tags and Folders come and go with its preferences; Immich's demo otherwise.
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

        application.tabBars.buttons["Collections"].firstMatch.tap()
        settle()
        let folders = application.buttons["Folders"].firstMatch
        // Explore shows once the server has said what it holds, which the demo can be slow to.
        reveal(folders, in: window, waiting: 30)
        XCTAssertTrue(folders.isHittable, "Collections offers Folders")
        folders.tap()
        XCTAssertTrue(application.navigationBars["Folders"].waitForExistence(timeout: 30), "Folders opens")
        settle(6)
        keep("01 Folders", application)
        window.swipeUp()
        settle(4)
        keep("02 Folders scrolled", application)
        window.swipeDown()
        settle()

        // Into the first card, and on into the first of its own, a folder of photos on the demo.
        for level in 1...2 {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.27, dy: 0.32)).tap()
            settle(5)
            keep("0\(2 + level) Folder, level \(level)", application)
        }

        // Back out to Collections, where the tab bar shows whole again, and over to the Library.
        goToTab("Library", application)
        setShowsTags(true, application)
        settle(8)
        keep("06 Library with the switch on", application)
        window.swipeDown()
        settle(4)
        keep("07 Library further back, with the mark", application)
        setShowsTags(false, application)
        settle()
        keep("08 Library without tags", application)
    }

    /// Scrolls a page until the element is on screen: up first, as Collections opens where it was left, then down.
    @MainActor
    private func reveal(_ element: XCUIElement, in window: XCUIElement, waiting: TimeInterval = 5) {
        _ = element.waitForExistence(timeout: waiting)
        for _ in 0..<4 where !element.isHittable { window.swipeDown(); settle(1) }
        for _ in 0..<6 where !element.isHittable { window.swipeUp(); settle(1) }
    }

    /// A tab, from a page pushed in another: back out until the tab bar shows it, opening the bar where it has
    /// collapsed to the selected tab and Search.
    @MainActor
    private func goToTab(_ name: String, _ application: XCUIApplication) {
        let tab = application.tabBars.buttons[name].firstMatch
        for _ in 0..<8 where !tab.isHittable {
            let back = application.navigationBars.buttons["BackButton"].firstMatch
            // A collapsed tab bar (the selected tab and Search) opens whole again with a tap on its tab.
            if back.exists { back.tap() } else { application.tabBars.buttons.element(boundBy: 0).tap() }
            settle(1.5)
        }
        tab.tap()
        settle()
    }

    /// Show Tags on Photos in the account's Verso Settings, set as a person sets it, the sheet closed again.
    @MainActor
    private func setShowsTags(_ on: Bool, _ application: XCUIApplication) {
        let account = application.buttons["Account"].firstMatch
        XCTAssertTrue(account.waitForExistence(timeout: 10), "the account's button")
        account.tap()
        settle()
        let settings = application.buttons["Verso Settings"].firstMatch
        for _ in 0..<6 where !settings.isHittable { application.swipeUp() }
        XCTAssertTrue(settings.isHittable, "the account's sheet offers Verso Settings")
        settings.tap()
        settle()
        let toggle = application.switches["Show Tags on Photos"].firstMatch
        for _ in 0..<6 where !toggle.isHittable { application.swipeUp() }
        XCTAssertTrue(toggle.isHittable, "Verso Settings offers Show Tags on Photos")
        if (toggle.value as? String == "1") != on { toggle.switches.firstMatch.tap() }
        XCTAssertEqual(toggle.value as? String == "1", on, "Show Tags on Photos is \(on ? "on" : "off")")
        settle(1)
        keep(on ? "05 Show Tags on Photos turned on" : "08 Show Tags on Photos turned off", application)
        // Back, then the sheet's ✕ (a close role's button, which iOS names Close).
        application.navigationBars["Verso Settings"].buttons.element(boundBy: 0).tap()
        settle(1)
        application.navigationBars["Account"].buttons.element(boundBy: 0).tap()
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
