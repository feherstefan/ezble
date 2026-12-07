import XCTest

/// Browse asks before a site uses Bluetooth. "Allow once" opens the device chooser and saves nothing.
final class BrowsePermissionTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testAllowOnceShowsChooserAndSavesNothing() {
        let app = XCUIApplication()
        app.launchArguments = ["-startMode", "browse",
                               "-openURL", "https://googlechrome.github.io/samples/web-bluetooth/device-info.html"]
        app.launch()

        let button = app.webViews.buttons["Get Bluetooth Device Info"]
        XCTAssertTrue(button.waitForExistence(timeout: 20), "Sample page didn't load")
        let all = app.webViews.switches.firstMatch
        if all.waitForExistence(timeout: 3) { all.tap() } // "All devices": the chooser lists everything
        button.tap()

        let prompt = app.alerts.firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 10), "No Bluetooth permission prompt")
        XCTAssertTrue(prompt.label.contains("googlechrome.github.io"), "Prompt names the wrong site: \(prompt.label)")
        shot(app, "prompt")
        prompt.buttons["Allow once"].tap()

        let cancel = app.buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 10), "Device chooser didn't open after Allow once")
        shot(app, "chooser")
        cancel.tap()

        app.buttons["More"].tap()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["No sites yet. A site asks the first time it wants a Bluetooth device."].waitForExistence(timeout: 5),
                      "Allow once was saved as a site permission")
        shot(app, "settings-after")
        app.buttons["Done"].tap()
    }
}
