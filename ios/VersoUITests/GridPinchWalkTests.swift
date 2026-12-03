// The photo grid's pinch between Photos' levels, recorded to set beside Photos' (PhotosReferenceTests.testGridPinch):
// the Library on Immich's demo, read only, or on a lab server where the run's environment names one (IMMICH_URL and
// IMMICH_API_KEY), from 3 a row closed level by level to the densest, opened far (one level a pinch, however far the
// fingers go) and back to 3 slowly and quickly, each step marked for the recording; the photo under the fingers stays
// under them, and the grid is left at 3 a row. Once as the months run on, and once with Month Headings, each level laid
// out with them.
//   ios/tools/live/record.sh GridPinchWalkTests

import XCTest

final class GridPinchWalkTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor
    func testPinches() throws {
        try pinches(monthHeadings: false)
    }

    @MainActor
    func testPinchesWithMonthHeadings() throws {
        try pinches(monthHeadings: true)
    }

    /// On past the densest level into Months, from there into Years, and back by opening pinches: Years to Months, and
    /// Months to All Photos at its densest level; the grid is left at 3 a row.
    @MainActor
    func testPinchesIntoMonthsAndYears() throws {
        // Without the date scroller, which a pinch made on the whole grid would drag with a finger on its edge.
        let application = launched(["-grid.showsDateScroller", "NO"])
        let tiles = application.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'photo-'"))
        XCTAssertTrue(tiles.firstMatch.waitForExistence(timeout: 45), "the Library's photos show once signed in")
        Thread.sleep(forTimeInterval: 3)
        let grid = application.collectionViews.firstMatch
        for _ in 0..<10 { grid.swipeDown(velocity: .fast) }
        Thread.sleep(forTimeInterval: 2)
        // To the densest level by View Options: past 25 a row (the iPhone's dense level has 13 or 15, the iPad's 19). A
        // View Options opened to find no Zoom Out would stay open, as nothing XCUITest does outside it closes it.
        for _ in 0..<5 {
            guard columns(application, grid: grid) <= 25 else { break }
            zoom("Zoom Out", application)
            Thread.sleep(forTimeInterval: 2)
        }
        let densest = columns(application, grid: grid)
        keep("densest", application)
        print("RESULT densest: \(densest) a row")
        // Closing on: Months. XCUITest closes a pinch on a tile of the densest level not at all, and one made on the
        // whole grid starts a finger on a bar where one runs across the bottom (the iPhone's tab bar); there Months'
        // own button stands in.
        mark("into Months")
        grid.pinch(withScale: 0.6, velocity: -3)
        Thread.sleep(forTimeInterval: 2)
        if tiles.firstMatch.exists {
            print("RESULT the pinch made on the grid did not close: Months by its button")
            application.buttons["Months"].firstMatch.tap()
            Thread.sleep(forTimeInterval: 2)
        } else {
            print("RESULT a pinch closing on at the densest level went to Months")
        }
        keep("Months", application)
        XCTAssertFalse(tiles.firstMatch.exists, "Months shows in place of All Photos")
        // Closing on a month's large photo: Years.
        mark("into Years")
        // A month's large photo: a button below the bars, larger than any of theirs. XCUITest finds one on an iPad and
        // none on an iPhone, where Years' own button stands in.
        let monthPhoto = application.buttons.allElementsBoundByIndex
            .filter { $0.frame.width > 150 && $0.frame.height > 150 && $0.frame.minY > 150 && $0.isHittable }.first
        if let monthPhoto {
            monthPhoto.pinch(withScale: 0.6, velocity: -3)
            print("RESULT a pinch closing on a month")
        } else {
            print("RESULT no month's photo to pinch on: Years by its button")
            application.buttons["Years"].firstMatch.tap()
        }
        Thread.sleep(forTimeInterval: 2)
        keep("Years", application)
        XCTAssertTrue(application.buttons.matching(NSPredicate(format: "label MATCHES '[0-9]{4}'")).firstMatch.exists,
                      "a pinch closing on Months goes to Years")
        // Opening: Months, then All Photos at its densest level.
        mark("back to Months")
        application.windows.firstMatch.pinch(withScale: 2, velocity: 2)
        Thread.sleep(forTimeInterval: 2)
        keep("Months again", application)
        mark("back to All Photos")
        application.windows.firstMatch.pinch(withScale: 2, velocity: 2)
        Thread.sleep(forTimeInterval: 3)
        keep("All Photos", application)
        XCTAssertTrue(tiles.firstMatch.waitForExistence(timeout: 10), "an opening pinch on Months goes back to All Photos")
        let back = columns(application, grid: application.collectionViews.firstMatch)
        print("RESULT back in All Photos: \(back) a row")
        XCTAssertEqual(back, densest, "All Photos opens at its densest level")
        // At 3 a row again.
        for _ in 0..<5 {
            let now = columns(application, grid: application.collectionViews.firstMatch)
            guard now > 3 else { break }
            zoom("Zoom In", application)
            Thread.sleep(forTimeInterval: 2)
        }
    }

    /// The app signed in to Immich's demo, or to a lab server the run's environment names.
    @MainActor
    private func launched(_ arguments: [String] = []) -> XCUIApplication {
        let application = XCUIApplication()
        let environment = ProcessInfo.processInfo.environment
        if let server = environment["IMMICH_URL"], let key = environment["IMMICH_API_KEY"] {
            application.launchEnvironment = ["VERSO_SIGN_IN_SERVER": server, "VERSO_SIGN_IN_API_KEY": key]
        } else {
            application.launchArguments = ["-signInServer", "https://demo.immich.app",
                                           "-signInEmail", "demo@immich.app", "-signInPassword", "demo"]
        }
        application.launchArguments += arguments
        application.launch()
        return application
    }

    @MainActor
    private func pinches(monthHeadings: Bool) throws {
        let application = XCUIApplication()
        let environment = ProcessInfo.processInfo.environment
        if let server = environment["IMMICH_URL"], let key = environment["IMMICH_API_KEY"] {
            // A lab server from the run's environment instead, as LiveWalkTests signs in.
            application.launchEnvironment = ["VERSO_SIGN_IN_SERVER": server, "VERSO_SIGN_IN_API_KEY": key]
        } else {
            application.launchArguments = ["-signInServer", "https://demo.immich.app",
                                           "-signInEmail", "demo@immich.app", "-signInPassword", "demo"]
        }
        // For this run only, as a launch argument is: the setting kept stays as it is.
        application.launchArguments += ["-grid.monthHeadings", monthHeadings ? "YES" : "NO"]
        application.launch()
        let tiles = application.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'photo-'"))
        XCTAssertTrue(tiles.firstMatch.waitForExistence(timeout: 45), "the Library's photos show once signed in")
        Thread.sleep(forTimeInterval: 3)
        let grid = application.collectionViews.firstMatch
        XCTAssertTrue(grid.exists, "the photo grid is a collection view")
        // Back in time, away from the newest end, where the densest level has photos enough below the one under the
        // fingers to keep it there: a few of its screens, which at 3 a row are scores of screens.
        for _ in 0..<30 { grid.swipeDown(velocity: .fast) }
        Thread.sleep(forTimeInterval: 3)
        // At 3 a row, a fresh install's, by View Options from wherever an earlier run left it.
        for _ in 0..<4 {
            let now = columns(application, grid: grid)
            guard now != 3, now > 0 else { break }
            zoom(now > 3 ? "Zoom In" : "Zoom Out", application)
            Thread.sleep(forTimeInterval: 2)
        }
        keep("start", application)
        let startColumns = columns(application, grid: grid)
        XCTAssertEqual(startColumns, 3, "the walk starts at 3 a row")
        // XCUITest closes a pinch only to 0.6, so the closing steps are quick ones, which go on past half of the way:
        // the levels are far apart (3 to 5, 5 to 15, 15 to 31 on an iPhone), and a slow one would go back. On a tile as
        // small as the dense level's it closes none, so View Options' Zoom Out goes on to the densest, and Zoom In
        // back from the dense level (scale 0: a menu's step, 1 Zoom In and -1 Zoom Out).
        let steps: [(name: String, scale: CGFloat, velocity: CGFloat)] = [
            ("close to 5", 0.6, -3), ("close to dense", 0.6, -3), ("Zoom Out to densest", 0, -1),
            ("open far", 6, 2), ("Zoom In to 5", 0, 1), ("open slow", 2.4, 0.3), ("close fast", 0.6, -3),
            ("open fast", 3.5, 2),
        ]
        // The counts a row seen, one a level: an opening pinch goes back one of them, however far.
        var seen = [startColumns]
        for step in steps {
            let before = columns(application, grid: grid)
            let middle = tileNearMiddle(application, grid: grid)
            let closing = step.scale == 0 ? step.velocity < 0 : step.scale < 1
            mark(step.name)
            if step.scale == 0 {
                zoom(step.velocity < 0 ? "Zoom Out" : "Zoom In", application)
            } else {
                pinchTarget(closing: closing, middle: middle, application, grid: grid)
                    .pinch(withScale: step.scale, velocity: step.velocity)
            }
            Thread.sleep(forTimeInterval: 2)
            keep(step.name, application)
            if step.name == "Zoom Out to densest", let tile = tileNearMiddle(application, grid: grid) {
                // A light tile opens its photo, which flies out of it and back into it.
                mark("open at the densest")
                application.descendants(matching: .any)[tile.identifier].tap()
                Thread.sleep(forTimeInterval: 1.5)
                keep("opened at the densest", application)
                let back = application.buttons["Back"].firstMatch
                XCTAssertTrue(back.waitForExistence(timeout: 5), "a light tile opens the viewer")
                mark("close at the densest")
                back.tap()
                Thread.sleep(forTimeInterval: 1.5)
                keep("closed at the densest", application)
            }
            let after = columns(application, grid: grid)
            print("RESULT \(step.name): \(before) to \(after) a row")
            XCTAssertTrue(closing ? after > before : after < before,
                          "\(step.name) changes the zoom level: \(before) to \(after) a row")
            if closing {
                if !seen.contains(after) { seen.append(after) }
            } else if let index = seen.firstIndex(of: before), index > 0 {
                XCTAssertEqual(after, seen[index - 1], "\(step.name) goes one level, \(before) to \(seen[index - 1]) a row")
            }
            // View Options zooms about the middle of the view, not the tile nearest it.
            if let middle, step.scale != 0 {
                let tile = tileFrames(application).first { $0.identifier == middle.identifier }
                XCTAssertNotNil(tile, "the photo under the fingers is in view after \(step.name)")
                if let frame = tile?.frame {
                    XCTAssertLessThan(abs(frame.midY - middle.frame.midY), max(frame.height, middle.frame.height),
                                      "the photo under the fingers stays under them: \(middle.frame) to \(frame)")
                }
            }
        }
        // Back to the level it was at, one level a pinch.
        for _ in 0..<6 {
            let now = columns(application, grid: grid)
            if now == startColumns || now == 0 { break }
            let target = pinchTarget(closing: now < startColumns, middle: tileNearMiddle(application, grid: grid),
                                     application, grid: grid)
            target.pinch(withScale: now < startColumns ? 0.6 : 3, velocity: now < startColumns ? -3 : 0.5)
            Thread.sleep(forTimeInterval: 1.5)
        }
        XCTAssertEqual(columns(application, grid: grid), startColumns, "the grid is left at the level it was at")
    }

    /// View Options' Zoom In or Zoom Out: the page's View Options button, its View Options submenu, and the item.
    @MainActor
    private func zoom(_ title: String, _ application: XCUIApplication) {
        let options = NSPredicate(format: "label == 'View Options'")
        application.navigationBars.buttons.matching(options).firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        application.buttons.matching(options).allElementsBoundByIndex.last { $0.isHittable }?.tap()
        Thread.sleep(forTimeInterval: 1)
        let item = application.buttons[title]
        XCTAssertTrue(item.waitForExistence(timeout: 3), "View Options has \(title)")
        item.tap()
    }

    /// What a pinch is made on: a closing pinch on the photo in the middle, as one on the whole grid starts with the
    /// fingers on the bars; an opening one on the grid, as XCUITest opens a pinch only so far beyond what it is made
    /// on, and a small tile allows little.
    @MainActor
    private func pinchTarget(closing: Bool, middle: (identifier: String, frame: CGRect)?, _ application: XCUIApplication,
                             grid: XCUIElement) -> XCUIElement {
        guard closing, let middle else { return grid }
        return application.descendants(matching: .any)[middle.identifier]
    }

    /// The tile nearest the middle of the grid, where XCUITest's pinch is.
    @MainActor
    private func tileNearMiddle(_ application: XCUIApplication, grid: XCUIElement) -> (identifier: String, frame: CGRect)? {
        let middle = CGPoint(x: grid.frame.midX, y: grid.frame.midY)
        return tileFrames(application).min { first, second in
            hypot(first.frame.midX - middle.x, first.frame.midY - middle.y)
                < hypot(second.frame.midX - middle.x, second.frame.midY - middle.y)
        }
    }

    /// How many tiles a row holds: the most of any row on the screen, as with Month Headings a month's last row may
    /// hold fewer.
    @MainActor
    private func columns(_ application: XCUIApplication, grid: XCUIElement) -> Int {
        let rows = Dictionary(grouping: tileFrames(application)) { Int($0.frame.midY.rounded()) }
        return rows.values.map(\.count).max() ?? 0
    }

    /// The tiles on the screen, from one snapshot of the app rather than a query for each.
    @MainActor
    private func tileFrames(_ application: XCUIApplication) -> [(identifier: String, frame: CGRect)] {
        guard let snapshot = try? application.snapshot() else { return [] }
        let screen = application.windows.firstMatch.frame
        var found: [(identifier: String, frame: CGRect)] = []
        func walk(_ element: XCUIElementSnapshot) {
            if element.identifier.hasPrefix("photo-") {
                if screen.contains(CGPoint(x: element.frame.midX, y: element.frame.midY)) {
                    found.append((element.identifier, element.frame))
                }
                return
            }
            element.children.forEach(walk)
        }
        walk(snapshot)
        return found
    }

    private func mark(_ step: String) {
        print("REFERENCE \(step) at \(Date.now.timeIntervalSince1970)")
    }

    @MainActor
    private func keep(_ name: String, _ application: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: application.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
