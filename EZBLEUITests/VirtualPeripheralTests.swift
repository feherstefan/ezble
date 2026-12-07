import XCTest

/// Dev's "Advertise from this iPhone": a virtual heart-rate strap is served as a real Bluetooth
/// peripheral. Run with Tools/CentralProbe on a Mac nearby to see a central connect; on its own,
/// the test checks the iPhone starts advertising and that a central subscribes within 60 s.
final class VirtualPeripheralTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testAdvertiseAVirtualStrap() {
        let app = XCUIApplication()
        app.launchArguments = ["-startMode", "dev"]
        app.launch()
        let tools = app.buttons["Dev tools"]
        XCTAssertTrue(tools.waitForExistence(timeout: 10))
        tools.tap()
        let virtualTab = app.buttons["Virtual"]
        if !virtualTab.waitForExistence(timeout: 5) { tools.tap() }
        virtualTab.tap()
        app.swipeUp()

        app.buttons["Add"].tap()
        app.buttons["Heart-rate strap"].tap()
        let strap = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Virtual HR strap'")).firstMatch
        XCTAssertTrue(strap.waitForExistence(timeout: 5))
        strap.tap()

        let advertise = app.switches["Advertise from this iPhone"]
        XCTAssertTrue(advertise.waitForExistence(timeout: 5))
        advertise.switches.firstMatch.exists ? advertise.switches.firstMatch.tap() : advertise.tap()
        let status = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Advertising as'")).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 15), "Didn't start advertising")

        // The Mac probe connects and subscribes; then push a new heart rate (99 bpm).
        let subscribed = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'A central subscribed'")).firstMatch
        XCTAssertTrue(subscribed.waitForExistence(timeout: 60), "No central subscribed (is CentralProbe running on the Mac?)")
        shot(app, "subscribed")
        let field = app.textFields.matching(NSPredicate(format: "value == '00 8C'")).firstMatch
        for _ in 0..<4 where !field.isHittable { app.swipeUp() } // below the log and the faults
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Heart-rate value field not found")
        field.tap()
        field.press(forDuration: 1.0)
        if app.menuItems["Select All"].waitForExistence(timeout: 2) { app.menuItems["Select All"].tap() }
        field.typeText("00 63")
        app.buttons.matching(NSPredicate(format: "label == 'Set & notify'")).firstMatch.tap()
        let notified = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Notified'")).firstMatch
        for _ in 0..<4 where !notified.exists { app.swipeDown() } // back up to the log
        XCTAssertTrue(notified.waitForExistence(timeout: 5), "Value not sent to the central")
        shot(app, "notified")
        sleep(3)

        // Clean up: stop advertising and remove the strap.
        if advertise.exists { advertise.switches.firstMatch.exists ? advertise.switches.firstMatch.tap() : advertise.tap() }
    }

    override func tearDown() {
        let app = XCUIApplication()
        guard app.state == .runningForeground else { return }
        // Remove virtual devices this test left (the strap is saved between launches).
        let back = app.buttons["BackButton"]
        if back.exists { back.tap() }
        for _ in 0..<5 {
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Virtual HR strap'")).firstMatch
            guard row.exists else { break }
            row.swipeLeft()
            app.buttons["Delete"].firstMatch.tap()
        }
    }
}
