import XCTest

/// Dev's tools drawer on Google's Web Bluetooth sample page: the inspector records the page's calls,
/// the console runs JavaScript, network requests show, and the Site tab describes the page.
final class DevToolsTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testDrawerRecordsAndRuns() {
        let app = XCUIApplication()
        app.launchArguments = ["-startMode", "dev",
                               "-openURL", "https://googlechrome.github.io/samples/web-bluetooth/device-info.html"]
        app.launch()

        // The page asks for a device (Dev doesn't prompt), and the rider cancels the chooser.
        let button = app.webViews.buttons["Get Bluetooth Device Info"]
        XCTAssertTrue(button.waitForExistence(timeout: 20), "Sample page didn't load")
        let all = app.webViews.switches.firstMatch
        if all.waitForExistence(timeout: 3) { all.tap() }
        button.tap()
        let cancel = app.buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 10), "No device chooser in Dev")
        cancel.tap()

        // The inspector shows the call and its error.
        app.buttons["Dev tools"].tap()
        XCTAssertTrue(app.staticTexts["Dev tools"].waitForExistence(timeout: 5), "Drawer didn't open")
        let call = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'requestDevice'")).firstMatch
        XCTAssertTrue(call.waitForExistence(timeout: 5), "requestDevice not in the inspector")
        let cancelled = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'NotFoundError'")).firstMatch
        XCTAssertTrue(cancelled.exists, "The cancelled chooser's error isn't shown")
        shot(app, "inspector")

        // The console runs JavaScript in the page.
        app.buttons["Console"].tap()
        let field = app.textFields["Run JavaScript in the page"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("6 * 7\n")
        XCTAssertTrue(app.staticTexts["42"].waitForExistence(timeout: 5), "Console result missing")
        field.tap() // Return closed the keyboard; tap for the next command
        field.typeText("fetch('/samples/web-bluetooth/'); console.warn('hello from the page')\n")
        XCTAssertTrue(app.staticTexts["hello from the page"].waitForExistence(timeout: 5), "console.warn not captured")
        shot(app, "console")

        app.buttons["Network"].tap()
        let request = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '/samples/web-bluetooth/'")).firstMatch
        XCTAssertTrue(request.waitForExistence(timeout: 10), "fetch not in Network")
        shot(app, "network")

        app.buttons["Site"].tap()
        XCTAssertTrue(app.staticTexts["Saved Bluetooth devices"].waitForExistence(timeout: 5) ||
                      app.staticTexts["SAVED BLUETOOTH DEVICES"].exists, "Site tab missing")
        shot(app, "site")
    }
}
