import XCTest

/// The three modes: the first-launch chooser, switching from the ⋯ menu, Dev's Scanner, Ride's mode menu.
final class ModesTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testFirstLaunchChooserOpensTheMode() {
        let app = XCUIApplication()
        app.launchArguments = ["-firstLaunch"]
        app.launch()
        XCTAssertTrue(app.staticTexts["How do you want to use it?"].waitForExistence(timeout: 10), "No chooser")
        shot(app, "chooser")
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'Dev'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Dev tools"].waitForExistence(timeout: 10), "Dev mode didn't open")
        shot(app, "dev")
    }

    func testSwitchingModesFromTheMenu() {
        let app = XCUIApplication()
        app.launchArguments = ["-startMode", "browse"]
        app.launch()
        let more = app.buttons["More"]
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Dev tools"].exists, "Browse shouldn't show the Dev marker")
        shot(app, "browse")

        more.tap()
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 5))
        shot(app, "browse-menu")
        app.buttons["Dev"].tap()
        XCTAssertTrue(app.buttons["Dev tools"].waitForExistence(timeout: 10), "Dev mode didn't open")

        app.buttons["Dev tools"].tap() // the DEV badge opens the tools drawer
        let scannerTab = app.buttons["Scanner"]
        if !scannerTab.waitForExistence(timeout: 5) { app.buttons["Dev tools"].tap() }
        XCTAssertTrue(scannerTab.waitForExistence(timeout: 5), "Drawer didn't open")
        scannerTab.tap()               // the Scanner is a tab of the drawer
        let scan = app.buttons.matching(NSPredicate(format: "label == 'Stop' OR label == 'Scan'")).firstMatch
        XCTAssertTrue(scan.waitForExistence(timeout: 10), "Scanner tab didn't open")
        sleep(3)
        shot(app, "scanner")
        app.swipeDown(velocity: .fast) // close the drawer
        sleep(1)

        app.buttons["More"].tap()
        app.buttons["Ride"].tap()
        let exit = app.buttons["Leave Ride"]
        XCTAssertTrue(exit.waitForExistence(timeout: 15), "Ride's exit button not found")
        sleep(3)
        shot(app, "ride")

        exit.tap() // straight back to Browse, no menu
        XCTAssertTrue(app.buttons["More"].waitForExistence(timeout: 10), "Leaving Ride didn't return to Browse")
        XCTAssertFalse(app.buttons["Dev tools"].exists, "Leaving Ride should land in Browse, not Dev")
        shot(app, "back-in-browse")

        app.buttons["More"].tap()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5), "Settings didn't open")
        shot(app, "settings")
        app.buttons["Done"].tap()
    }
}
