import XCTest

/// App Store screenshots on a real iPhone with real devices nearby (the trainer powered on, the
/// heart-rate strap worn). Not part of the normal test run: run one with
/// `-only-testing:EZBLEUITests/ScreenshotTests`, then export the "store-…" attachments.
final class ScreenshotTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func shot(_ name: String, screen: Bool = false, _ app: XCUIApplication) {
        let image = screen ? XCUIScreen.main.screenshot() : app.screenshot()
        let attachment = XCTAttachment(screenshot: image)
        attachment.name = "store-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func openDrawer(_ app: XCUIApplication, tab: String) {
        let tools = app.buttons["Dev tools"]
        XCTAssertTrue(tools.waitForExistence(timeout: 10))
        if !app.buttons[tab].exists { tools.tap() }
        if !app.buttons[tab].waitForExistence(timeout: 5) { tools.tap() }
        XCTAssertTrue(app.buttons[tab].waitForExistence(timeout: 5), "Drawer didn't open")
        app.buttons[tab].tap()
    }

    private func console(_ app: XCUIApplication, _ code: String) {
        openDrawer(app, tab: "Console")
        let field = app.textFields["Run JavaScript in the page"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(code + "\n")
        sleep(1)
    }

    /// 1. Ride: suffer.online full screen.
    func test1Ride() {
        let app = XCUIApplication()
        app.launchArguments = ["-startMode", "ride", "-rideSite", "https://suffer.online/"]
        app.launch()
        sleep(12)
        shot("1-ride", app)
    }

    /// 2 and 4. The device chooser showing the real trainer, then the inspector with its live notifications.
    func test2ChooserAndInspector() {
        XCUIDevice.shared.press(.home) // no "◀ Calculator" back link from an earlier run
        let app = XCUIApplication()
        app.launchArguments = ["-startMode", "dev",
                               "-openURL", "https://googlechrome.github.io/samples/web-bluetooth/notifications.html"]
        app.launch()
        let start = app.webViews.buttons["Start notifications"]
        XCTAssertTrue(start.waitForExistence(timeout: 20), "Sample page didn't load")
        console(app, "EZBLE.virtual.enable(false); document.querySelector('#service').value='fitness_machine'; document.querySelector('#characteristic').value='indoor_bike_data'; 'ok'")
        app.buttons["Dev tools"].tap() // close the drawer
        sleep(1)
        start.tap()
        let trainer = app.buttons.matching(NSPredicate(format: "label CONTAINS 'VANRYSEL'")).firstMatch
        XCTAssertTrue(trainer.waitForExistence(timeout: 15), "Trainer not in the chooser")
        sleep(3) // more devices and signal bars settle
        shot("2-chooser", app)
        trainer.tap()
        sleep(10) // connect, subscribe, a few notifications
        openDrawer(app, tab: "Inspector")
        let grabber = app.buttons["Sheet Grabber"] // full height: more of the log
        if grabber.exists {
            grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.2, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)))
        }
        sleep(2)
        shot("4-inspector", app)
    }

    /// 3. Ride's picture-in-picture over another app (Calculator, so no personal Home Screen; synthetic ride data).
    func test3PiP() {
        let app = XCUIApplication()
        app.launchArguments = ["-startMode", "ride", "-rideSite", "https://suffer.online/", "-pip-demo", "-ridePiPEnabled", "<true/>"]
        app.launch()
        sleep(10)
        XCUIDevice.shared.press(.home)
        sleep(2)
        let calculator = XCUIApplication(bundleIdentifier: "com.apple.calculator")
        calculator.activate()
        sleep(2)
        let clear = calculator.coordinate(withNormalizedOffset: CGVector(dx: 0.38, dy: 0.448)) // AC
        clear.tap(); clear.tap()
        for i in 1...4 { // the demo's power swings: a few to choose from
            sleep(3)
            shot("3-pip-\(i)", screen: true, app)
        }
        app.activate()
    }

    /// 5. The Scanner: the trainer with its signal graph.
    func test5Scanner() {
        let app = XCUIApplication()
        app.launchArguments = ["-startMode", "dev"]
        app.launch()
        openDrawer(app, tab: "Scanner")
        app.swipeUp() // full height
        sleep(6) // (no list shot: it shows other people's devices by name)
        let trainer = app.buttons.matching(NSPredicate(format: "label CONTAINS 'VANRYSEL'")).firstMatch
        XCTAssertTrue(trainer.waitForExistence(timeout: 10), "Trainer not in the Scanner")
        let search = app.textFields["Name, UUID, maker or service"]
        search.tap()
        search.typeText("VANRYSEL")
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'VANRYSEL'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.staticTexts["Connected"].waitForExistence(timeout: 15), "Didn't connect")
        sleep(25) // the signal graph fills in
        shot("5b-device", app)
    }

    /// 6. Virtual devices: a strap and a trainer, from the page API. Removed afterwards.
    func test6Virtual() {
        let app = XCUIApplication()
        app.launchArguments = ["-startMode", "dev",
                               "-openURL", "https://googlechrome.github.io/samples/web-bluetooth/notifications.html"]
        app.launch()
        XCTAssertTrue(app.webViews.buttons["Start notifications"].waitForExistence(timeout: 20), "Sample page didn't load")
        let clear = "EZBLE.virtual.list().then(function (l) { return Promise.all(l.map(function (d) { return EZBLE.virtual.remove(d.id); })); })"
        console(app, clear)
        console(app, "EZBLE.virtual.add({name:'Virtual HR strap', services:[{uuid:'180d', characteristics:[{uuid:'2a37', properties:['notify'], value:'00 8C'}]}]}).then(function () { return EZBLE.virtual.add({name:'Virtual trainer', services:[{uuid:'1826', characteristics:[{uuid:'2ad2', properties:['notify'], value:'44 00 B8 0B B4 00 F0 00'}, {uuid:'2ad9', properties:['write','indicate'], value:''}]}, {uuid:'1818', characteristics:[{uuid:'2a63', properties:['notify'], value:'00 00 F0 00'}]}]}); }).then(function () { return 'added'; })")
        sleep(1)
        openDrawer(app, tab: "Virtual")
        sleep(2)
        shot("6-virtual", app)
        console(app, clear)
    }

    /// 7. The mode chooser a new install opens with.
    func test7Modes() {
        let app = XCUIApplication()
        app.launchArguments = ["-firstLaunch"]
        app.launch()
        sleep(4)
        shot("7-modes", app)
    }
}
