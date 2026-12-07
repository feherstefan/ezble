import XCTest

/// The Scanner in Dev's drawer, on the shared Bluetooth core: open a real nearby device, see it
/// connect with its signal graph and services, and open a characteristic with its descriptors.
final class ScannerTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testOpenADeviceAndACharacteristic() {
        let app = XCUIApplication()
        app.launchArguments = ["-startMode", "dev"]
        app.launch()
        let tools = app.buttons["Dev tools"]
        XCTAssertTrue(tools.waitForExistence(timeout: 10))
        tools.tap()
        let scannerTab = app.buttons["Scanner"]
        if !scannerTab.waitForExistence(timeout: 5) { tools.tap() } // the first tap can land while the page loads
        XCTAssertTrue(scannerTab.waitForExistence(timeout: 5), "Drawer didn't open")
        scannerTab.tap()
        sleep(4)
        shot(app, "list")

        // Prefer the trainer; else a named device that accepts connections (a Mac nearby works).
        // Searching isolates the row, so the list re-sorting by signal can't move it under the tap.
        let trainer = app.buttons.matching(NSPredicate(format: "label CONTAINS 'VANRYSEL'")).firstMatch
        let connectable = app.buttons.matching(NSPredicate(format:
            "label CONTAINS 'dBm' AND NOT label BEGINSWITH 'Unnamed' AND NOT label CONTAINS 'Not connectable'")).firstMatch
        _ = trainer.waitForExistence(timeout: 6)
        // Whichever is in the list right now: a device can drop out of range between checks.
        guard let candidate = [trainer, connectable].first(where: { $0.exists }) ?? (connectable.waitForExistence(timeout: 5) ? connectable : nil) else {
            return XCTFail("No device to open")
        }
        let name = String(candidate.label.split(separator: ",").first ?? "")
        let search = app.textFields["Name, UUID, maker or service"]
        search.tap()
        search.typeText(name)
        app.swipeUp() // full height, so the device screen has room
        let target = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5), "\(name) not found after searching")
        target.tap()

        XCTAssertTrue(app.staticTexts["Connected"].waitForExistence(timeout: 15), "Didn't connect")
        sleep(5) // services, and a few RSSI samples for the graph
        shot(app, "device")
        XCTAssertTrue(app.staticTexts["Signal, last minute"].exists || app.staticTexts["SIGNAL, LAST MINUTE"].exists,
                      "No signal graph")

        let characteristic = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Read'")).firstMatch
        if characteristic.waitForExistence(timeout: 5) {
            characteristic.tap()
            sleep(3)
            XCTAssertTrue(app.staticTexts["Descriptors"].exists || app.staticTexts["DESCRIPTORS"].exists, "No descriptors section")
            shot(app, "characteristic")
        }
    }
}
