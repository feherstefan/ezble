import XCTest

/// Dev's fake adapter end to end on Google's notifications sample: a page script adds a virtual
/// heart-rate strap through EZBLE.virtual, the page pairs with it in the chooser and subscribes,
/// and a value pushed through EZBLE.virtual reaches the page. Cleans up after itself.
final class VirtualDevicesTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func console(_ app: XCUIApplication, _ code: String) {
        let tools = app.buttons["Dev tools"]
        if !app.buttons["Console"].exists { tools.tap() }
        let consoleTab = app.buttons["Console"]
        if !consoleTab.waitForExistence(timeout: 5) { tools.tap() }
        XCTAssertTrue(consoleTab.waitForExistence(timeout: 5), "Drawer didn't open")
        consoleTab.tap()
        let field = app.textFields["Run JavaScript in the page"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(code + "\n") // Return runs it and closes the keyboard
        sleep(1)
    }

    /// The DEV badge toggles the drawer; the page stays tappable above it at half height.
    private func closeDrawer(_ app: XCUIApplication) {
        let grabber = app.buttons["Sheet Grabber"]
        guard grabber.exists else { return }
        app.buttons["Dev tools"].tap()
        let gone = NSPredicate(format: "exists == false")
        _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: gone, object: grabber)], timeout: 5)
    }

    func testPageDrivesAVirtualStrap() {
        let app = XCUIApplication()
        app.launchArguments = ["-startMode", "dev",
                               "-openURL", "https://googlechrome.github.io/samples/web-bluetooth/notifications.html"]
        app.launch()
        XCTAssertTrue(app.webViews.buttons["Start notifications"].waitForExistence(timeout: 20), "Sample page didn't load")

        // Start clean: a failed earlier run can leave devices behind (they're saved between launches).
        console(app, "EZBLE.virtual.list().then(function (l) { return Promise.all(l.map(function (d) { return EZBLE.virtual.remove(d.id); })); })")
        console(app, "document.querySelector('#service').value='heart_rate'; document.querySelector('#characteristic').value='heart_rate_measurement'; EZBLE.virtual.enable(true); EZBLE.virtual.add({name:'Test HR', services:[{uuid:'180d', characteristics:[{uuid:'2a37', properties:['notify'], value:'00 50'}]}]}).then(function (id) { window.__vid = id; console.log('virtual ' + id); })")
        let added = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'virtual '")).firstMatch
        XCTAssertTrue(added.waitForExistence(timeout: 5), "EZBLE.virtual.add didn't answer")
        closeDrawer(app)
        shot(app, "after-close")

        app.webViews.buttons["Start notifications"].tap()
        sleep(2)
        shot(app, "after-start")
        let strap = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Test HR'")).firstMatch
        XCTAssertTrue(strap.waitForExistence(timeout: 10), "Virtual strap not in the chooser")
        shot(app, "chooser")
        strap.tap()
        let started = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Notifications started'")).firstMatch
        XCTAssertTrue(started.waitForExistence(timeout: 10), "The page didn't subscribe")

        console(app, "EZBLE.virtual.setValue(window.__vid, 'heart_rate', 'heart_rate_measurement', [0, 99])")
        app.buttons["Inspector"].tap()
        let virtualCall = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'virtual'")).firstMatch
        XCTAssertTrue(virtualCall.waitForExistence(timeout: 5), "Inspector doesn't mark virtual traffic")
        shot(app, "inspector")
        closeDrawer(app)
        let value = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS '0x63'")).firstMatch
        XCTAssertTrue(value.waitForExistence(timeout: 5), "The pushed value didn't reach the page")
        shot(app, "page")

        console(app, "EZBLE.virtual.remove(window.__vid); EZBLE.virtual.enable(false)")
    }

    func testVirtualTabAddsAPresetWithFaults() {
        let app = XCUIApplication()
        app.launchArguments = ["-startMode", "dev"]
        app.launch()
        let tools = app.buttons["Dev tools"]
        XCTAssertTrue(tools.waitForExistence(timeout: 10))
        tools.tap()
        let virtualTab = app.buttons["Virtual"]
        if !virtualTab.waitForExistence(timeout: 5) { tools.tap() }
        virtualTab.tap()
        app.swipeUp() // full height

        app.buttons["Add"].tap()
        app.buttons["Smart trainer (FTMS)"].tap()
        let trainer = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Virtual trainer'")).firstMatch
        XCTAssertTrue(trainer.waitForExistence(timeout: 5), "Preset not added")
        shot(app, "virtual-tab")
        trainer.tap()
        let fault = app.switches["Fail the next read"]
        XCTAssertTrue(fault.waitForExistence(timeout: 5), "Device screen didn't open")
        fault.switches.firstMatch.exists ? fault.switches.firstMatch.tap() : fault.tap()
        sleep(1)
        XCTAssertEqual(fault.value as? String, "1", "The fault switch didn't turn on")
        let indoorBike = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Indoor Bike'")).firstMatch
        for _ in 0..<4 where !indoorBike.exists { app.swipeUp() } // below Real Bluetooth and Faults
        XCTAssertTrue(indoorBike.exists, "Trainer characteristics not named")
        shot(app, "virtual-device")
    }

    override func tearDown() {
        // Leave the phone as it was even if the test failed half-way.
        let app = XCUIApplication()
        guard app.state == .runningForeground, app.buttons["Dev tools"].exists else { return }
        console(app, "EZBLE.virtual.list().then(function (l) { return Promise.all(l.map(function (d) { return EZBLE.virtual.remove(d.id); })); }).then(function () { return EZBLE.virtual.enable(false); })")
    }
}
