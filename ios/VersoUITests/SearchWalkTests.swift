// A walk through Search on the iPhone, keeping a screenshot of each step: the tab before its field is touched, its
// View Options with the search's order and filters, the field being typed in, a search's results with the keyboard up
// and then put away, an order chosen there, and the filters' sheet. The top bar stays while the field is up, and in
// the iPhone's narrow width it holds what the Library's does (View Options, Select, the account), clear of the title:
// the order and the filters are in View Options (#10). It signs Verso Dev in to a lab server where one is given
// (TEST_RUNNER_IMMICH_URL and TEST_RUNNER_IMMICH_API_KEY to xcodebuild), else to Immich's demo, and changes nothing
// on the server.

import XCTest

final class SearchWalkTests: XCTestCase {
    private let words = "sky"

    @MainActor
    func testSearchWalk() throws {
        continueAfterFailure = false
        let application = XCUIApplication()
        let environment = ProcessInfo.processInfo.environment
        let onDemo = environment["IMMICH_URL"] == nil
        if let server = environment["IMMICH_URL"], let key = environment["IMMICH_API_KEY"] {
            application.launchArguments = ["-signInServer", server, "-signInAPIKey", key]
        } else {
            application.launchArguments = ["-signInServer", "https://demo.immich.app",
                                           "-signInEmail", "demo@immich.app", "-signInPassword", "demo"]
        }
        application.launch()
        XCTAssertTrue(application.buttons["Select"].waitForExistence(timeout: 45), "the Library shows once signed in")

        let searchTab = application.tabBars.buttons["Search"].firstMatch
        XCTAssertTrue(searchTab.waitForExistence(timeout: 10), "the Search tab")
        searchTab.tap()
        settle()
        keep("01 Search", application)
        expectBar(["View Options", "Account"], "on the Search tab", application)
        XCTAssertFalse(application.navigationBars.buttons["Sort Results"].exists, "the order is in View Options, not the bar")

        openViewOptions(application)
        keep("02 View Options, before a search", application)
        XCTAssertTrue(application.buttons["Filters…"].exists, "View Options offers the filters")
        // Default Order, as it was: choosing closes the menu.
        application.buttons["Default Order"].firstMatch.tap()
        settle(1)

        let field = application.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the search field")
        field.tap()
        field.typeText(words)
        settle(1)
        keep("03 Typing", application)
        expectBar(["View Options"], "while typing", application)

        field.typeText("\n")
        settle(5)
        keep("04 Results, the keyboard up", application)
        expectResultsBar("over the results", application)

        // The keyboard put away by a drag on the results, as a person scrolls them; the field stays up.
        let window = application.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)))
        settle()
        keep("05 Results, the keyboard away", application)
        XCTAssertFalse(application.keyboards.firstMatch.exists, "the keyboard is away")
        expectResultsBar("over the results with the keyboard away", application)

        openViewOptions(application)
        keep("06 View Options over the results", application)
        XCTAssertTrue(application.buttons["Filters…"].exists, "View Options offers the filters")
        // The menu's own View Options, a submenu below the bar (the bar's button is not listed while the menu shows).
        let submenu = application.buttons.matching(NSPredicate(format: "label == 'View Options'")).allElementsBoundByIndex
            .contains { $0.frame.minY > 150 }
        XCTAssertTrue(submenu, "and the grid's own view options")
        application.buttons["Newest First"].firstMatch.tap()
        settle(5)
        keep("07 Newest first", application)
        if onDemo {
            XCTAssertTrue(application.staticTexts.containing(NSPredicate(format: "label CONTAINS '500 most relevant'")).firstMatch.exists,
                          "smart search's results sorted by date say so")
        }
        expectResultsBar("over the results sorted", application)

        openViewOptions(application)
        application.buttons["Filters…"].firstMatch.tap()
        settle()
        keep("08 Filters", application)
        let cancel = application.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), "the filters' sheet")
        cancel.tap()
        settle()
        keep("09 Back at the results", application)
        expectResultsBar("after the filters' sheet", application)
    }

    /// The top bar's buttons, each there to be tapped.
    @MainActor
    private func expectBar(_ names: [String], _ when: String, _ application: XCUIApplication) {
        for name in names {
            let button = application.navigationBars.buttons[name].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 5) && button.isHittable, "\(name) in the top bar \(when)")
        }
    }

    /// Over the results the bar is the Library's: View Options, Select and one account button, all right of the title.
    @MainActor
    private func expectResultsBar(_ when: String, _ application: XCUIApplication) {
        let names = ["View Options", "Select", "Account"]
        expectBar(names, when, application)
        let accounts = application.buttons.matching(NSPredicate(format: "label == 'Account'")).count
        XCTAssertEqual(accounts, 1, "one account button \(when)")
        let title = application.staticTexts.matching(NSPredicate(format: "label == %@", words)).allElementsBoundByIndex
            .filter { $0.frame.minY < 200 }.min { $0.frame.minY < $1.frame.minY }
        guard let title else { return XCTFail("the results' title \(when)") }
        for name in names {
            let button = application.navigationBars.buttons[name].firstMatch
            XCTAssertGreaterThan(button.frame.minX, title.frame.maxX, "\(name) clear of the title \(when)")
        }
    }

    @MainActor
    private func openViewOptions(_ application: XCUIApplication) {
        application.navigationBars.buttons["View Options"].firstMatch.tap()
        settle(1)
        XCTAssertTrue(application.buttons["Newest First"].waitForExistence(timeout: 5), "View Options offers the order")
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
