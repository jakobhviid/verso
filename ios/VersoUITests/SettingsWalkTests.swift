// A walk through the account's sheet on the iPhone, keeping a screenshot of each page: the sheet, its Verso Settings
// (Photos, Albums, Storage, Verso Drive and Appearance), Password and Security with the devices as one row, and the
// Devices page that row opens. It signs Verso Dev in to a lab server where one is given (TEST_RUNNER_IMMICH_URL and
// TEST_RUNNER_IMMICH_API_KEY to xcodebuild), else to Immich's demo, and only reads: nothing is switched or signed out.

import XCTest

final class SettingsWalkTests: XCTestCase {
    @MainActor
    func testSettingsWalk() throws {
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

        let account = application.buttons["Account"].firstMatch
        XCTAssertTrue(account.waitForExistence(timeout: 10), "the account's button")
        account.tap()
        settle()
        keep("01 Account", application)

        open("Verso Settings", application)
        keep("02 Verso Settings", application)
        for setting in ["Show Tags on Photos", "Look Up Place Names with Apple Maps", "Smart Albums"] {
            XCTAssertTrue(application.switches[setting].exists, "Verso Settings offer \(setting)")
        }
        application.swipeUp()
        settle(1)
        keep("03 Verso Settings, its foot", application)
        application.navigationBars["Verso Settings"].buttons.element(boundBy: 0).tap()
        settle(1)

        open("Password and Security", application)
        let devices = application.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Devices")).firstMatch
        for _ in 0..<4 where !(devices.exists && devices.isHittable) { application.swipeUp(); settle(1) }
        keep("04 Password and Security", application)
        XCTAssertTrue(devices.isHittable, "the devices are one row")
        devices.tap()
        settle()
        XCTAssertTrue(application.navigationBars["Devices"].exists, "the Devices page")
        keep("05 Devices", application)
    }

    /// A link of the sheet's, scrolled to and opened.
    @MainActor
    private func open(_ page: String, _ application: XCUIApplication) {
        let link = application.buttons[page].firstMatch
        for _ in 0..<6 where !(link.exists && link.isHittable) { application.swipeUp(); settle(1) }
        for _ in 0..<6 where !(link.exists && link.isHittable) { application.swipeDown(); settle(1) }
        XCTAssertTrue(link.isHittable, "the account's sheet offers \(page)")
        link.tap()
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
