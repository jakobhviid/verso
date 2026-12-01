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

    /// The folders' own walk, keeping a screenshot of each step: the cards of folders that hold folders with the folder's
    /// sign in the corner, View Options' Name Z to A turning the cards round (and A to Z again at the end, as a fresh
    /// install has it), a folder's photo made its cover from the photo's long press (Use as Folder Cover), its card
    /// then showing it first, and the card's long press making it automatic again (Use Automatic Cover); then Search,
    /// the folder's name typed showing it under Folders among the suggestions, and its card above the results. It reads
    /// only, as the other walks do: the cover is kept on the device. On the lab's showcase server the folders are its
    /// storage template's years and days.
    @MainActor
    func testFolderOrderCoverAndSearch() throws {
        continueAfterFailure = true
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

        application.tabBars.buttons["Collections"].firstMatch.tap()
        settle()
        let folders = application.buttons["Folders"].firstMatch
        reveal(folders, in: window, waiting: 30)
        folders.tap()
        XCTAssertTrue(application.navigationBars["Folders"].waitForExistence(timeout: 30), "Folders opens")
        XCTAssertTrue(firstCard(application) != nil, "Folders shows cards")
        settle(4)
        keep("11 Folders, A to Z, the sign on folders of folders", application)

        // Z to A: the first card is another, later by name.
        let first = firstCard(application)?.identifier ?? ""
        chooseOrder("Name Z to A", application)
        settle(3)
        let reversed = firstCard(application)?.identifier ?? ""
        keep("12 Folders, Z to A", application)
        XCTAssertNotEqual(first, reversed, "Z to A turns the cards round")
        XCTAssertEqual(reversed.localizedStandardCompare(first), .orderedDescending, "the last by name comes first")
        chooseOrder("Name A to Z", application)
        settle(3)
        XCTAssertEqual(firstCard(application)?.identifier, first, "A to Z again")

        // Down into the first folder that holds photos, through the folders of folders above it.
        var opened: String?
        for _ in 0..<4 {
            guard let card = firstCard(application) else { break }
            let path = String(card.identifier.dropFirst("folder:".count))
            card.tap()
            settle(4)
            if firstPhoto(application) != nil { opened = path; break }
        }
        guard let folder = opened, let photo = firstPhoto(application) else {
            XCTFail("a folder of photos opens")
            return
        }
        keep("13 A folder's photos", application)

        // Use as Folder Cover, from the photo's long press.
        photo.press(forDuration: 1.2)
        let useAsCover = application.buttons["Use as Folder Cover"].firstMatch
        XCTAssertTrue(useAsCover.waitForExistence(timeout: 5), "a photo on a folder's page offers Use as Folder Cover")
        keep("14 The photo's menu", application)
        useAsCover.tap()
        settle(2)

        // Back on the cards: the folder's card shows the photo first, and its long press offers Use Automatic Cover.
        application.navigationBars.buttons.element(boundBy: 0).tap()
        settle(4)
        let card = application.buttons.matching(identifier: "folder:" + folder).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "the folder's card")
        keep("15 The folder's card with its chosen cover", application)
        card.press(forDuration: 1.2)
        let automatic = application.buttons["Use Automatic Cover"].firstMatch
        XCTAssertTrue(automatic.waitForExistence(timeout: 5), "a card with a chosen cover offers Use Automatic Cover")
        keep("16 The card's menu", application)
        automatic.tap()
        settle(3)
        keep("17 The folder's card with its newest photo again", application)
        card.press(forDuration: 1.2)
        XCTAssertFalse(application.buttons["Use Automatic Cover"].waitForExistence(timeout: 2),
                       "a card with its automatic cover has no Use Automatic Cover")
        application.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        settle()

        // Search: the folder's name typed, it shows under Folders; searched, its card is above the results.
        let name = URL(fileURLWithPath: folder).lastPathComponent
        let searchTab = application.tabBars.buttons["Search"].firstMatch
        for _ in 0..<6 where !searchTab.isHittable {
            application.navigationBars.buttons.element(boundBy: 0).tap()
            settle(1.5)
        }
        searchTab.tap()
        settle()
        let field = application.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the search field")
        field.tap()
        field.typeText(name)
        settle(3)
        XCTAssertTrue(application.staticTexts["Folders"].waitForExistence(timeout: 10), "the suggestions have Folders")
        XCTAssertTrue(application.buttons[name].firstMatch.exists, "the folder among them")
        keep("18 Typing a folder's name", application)
        field.typeText("\n")
        settle(6)
        let resultCard = application.buttons.matching(identifier: "folder:" + folder).firstMatch
        XCTAssertTrue(resultCard.waitForExistence(timeout: 10), "the folder's card above the results")
        keep("19 Results with the folder's card", application)
        resultCard.tap()
        settle(4)
        XCTAssertNotNil(firstPhoto(application), "the card opens the folder's photos")
        keep("20 The folder opened from Search", application)
    }

    /// The card at the top of the page, first in reading order; nil while none shows.
    @MainActor
    private func firstCard(_ application: XCUIApplication) -> XCUIElement? {
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            let cards = application.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'folder:'")).allElementsBoundByIndex
                .filter { $0.isHittable }
            if let card = cards.min(by: { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }) { return card }
            Thread.sleep(forTimeInterval: 1)
        }
        return nil
    }

    /// The first photo of a grid shown; nil when the page shows none.
    @MainActor
    private func firstPhoto(_ application: XCUIApplication) -> XCUIElement? {
        let photos = application.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'photo-'"))
        guard photos.firstMatch.waitForExistence(timeout: 6) else { return nil }
        return photos.allElementsBoundByIndex.filter { $0.isHittable }
            .min(by: { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) })
    }

    /// Folders' View Options: Sort By, then the order.
    @MainActor
    private func chooseOrder(_ order: String, _ application: XCUIApplication) {
        application.navigationBars.buttons["View Options"].firstMatch.tap()
        settle(1)
        let sortBy = application.buttons["Sort By"].firstMatch
        XCTAssertTrue(sortBy.waitForExistence(timeout: 5), "View Options offers Sort By")
        sortBy.tap()
        settle(1)
        let choice = application.buttons[order].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5), "Sort By offers \(order)")
        choice.tap()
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
