import XCTest

/// Regression tests for the December 2026 security audit (see SECURITY.md for reporting).
/// H2 needs a real Bluetooth device nearby (any will do: the sample accepts all devices).
final class SecurityFixesTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private let getDevicesPage = "https://googlechrome.github.io/samples/web-bluetooth/get-devices.html"

    private func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func pageLog(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// Requests any device on Google's getDevices sample, answering the Browse prompt with `answer`.
    private func requestAnyDevice(_ app: XCUIApplication, answer: String) {
        let request = app.webViews.buttons["Request Bluetooth Device"]
        XCTAssertTrue(request.waitForExistence(timeout: 20), "Sample page didn't load")
        XCTAssertTrue(pageLog(app, "Got 0 Bluetooth devices").waitForExistence(timeout: 10), "The site already had a device")
        request.tap()
        let prompt = app.alerts.firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 10), "No Bluetooth permission prompt")
        prompt.buttons[answer].tap()
        // Any named, connectable device in the chooser.
        let device = app.buttons.matching(NSPredicate(format: "label CONTAINS 'dBm' AND NOT label BEGINSWITH 'Unnamed'")).firstMatch
        XCTAssertTrue(device.waitForExistence(timeout: 15), "No device in the chooser")
        device.tap()
        XCTAssertTrue(pageLog(app, "Got 1 Bluetooth devices").waitForExistence(timeout: 10), "The picked device isn't listed during the visit")
    }

    private func reload(_ app: XCUIApplication) {
        let button = ["Refresh", "Reload", "arrow.clockwise"].map { app.buttons[$0] }.first { $0.exists }
        XCTAssertNotNil(button, "No reload button")
        button?.tap()
    }

    /// H2: a device picked after "Allow once" is gone once the page reloads (it used to stay saved).
    func testAllowOnceEndsWithTheVisit() {
        let app = XCUIApplication()
        app.launchArguments = ["-startMode", "browse", "-openURL", getDevicesPage]
        app.launch()
        requestAnyDevice(app, answer: "Allow once")
        shot(app, "during-visit")
        reload(app)
        XCTAssertTrue(app.webViews.buttons["Request Bluetooth Device"].waitForExistence(timeout: 20))
        XCTAssertTrue(pageLog(app, "Got 0 Bluetooth devices").waitForExistence(timeout: 10),
                      "The Allow once device outlived the visit")
        shot(app, "after-reload")
    }

    /// H2: resetting a site in Settings removes the devices it was given.
    func testResetRemovesTheSitesDevices() {
        let app = XCUIApplication()
        app.launchArguments = ["-startMode", "browse", "-openURL", getDevicesPage]
        app.launch()
        requestAnyDevice(app, answer: "Allow")

        app.buttons["More"].tap()
        app.buttons["Settings"].tap()
        let site = app.buttons.matching(NSPredicate(format: "label CONTAINS 'googlechrome.github.io'")).firstMatch
        XCTAssertTrue(site.waitForExistence(timeout: 5), "The allowed site isn't in Settings")
        site.swipeLeft()
        app.buttons["Reset"].tap()
        XCTAssertTrue(app.staticTexts["No sites yet. A site asks the first time it wants a Bluetooth device."].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()

        reload(app)
        XCTAssertTrue(app.webViews.buttons["Request Bluetooth Device"].waitForExistence(timeout: 20))
        XCTAssertTrue(pageLog(app, "Got 0 Bluetooth devices").waitForExistence(timeout: 10),
                      "The reset site still has its device")
        shot(app, "after-reset")
    }

    // MARK: Dev (virtual devices, no radio)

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
        field.typeText(code + "\n")
        sleep(1)
    }

    private func closeDrawer(_ app: XCUIApplication) {
        let grabber = app.buttons["Sheet Grabber"]
        guard grabber.exists else { return }
        app.buttons["Dev tools"].tap()
        let gone = NSPredicate(format: "exists == false")
        _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: gone, object: grabber)], timeout: 5)
    }

    private let clearVirtual = "EZBLE.virtual.list().then(function (l) { return Promise.all(l.map(function (d) { return EZBLE.virtual.remove(d.id); })); })"

    /// M1: a site granted Heart Rate can't reach the device's Battery service by guessing ids.
    /// L1: EZBLE.virtual.enable() lasts for the page only; the drawer's saved switch doesn't move.
    func testServiceIdsAreCheckedAndEnableIsPerPage() {
        let app = XCUIApplication()
        app.launchArguments = ["-startMode", "dev",
                               "-openURL", "https://googlechrome.github.io/samples/web-bluetooth/notifications.html"]
        app.launch()
        XCTAssertTrue(app.webViews.buttons["Start notifications"].waitForExistence(timeout: 20), "Sample page didn't load")

        console(app, clearVirtual)
        console(app, "EZBLE.virtual.enable(true); EZBLE.virtual.add({name:'M1 test', services:[{uuid:'180d', characteristics:[{uuid:'2a37', properties:['notify'], value:'00 50'}]}, {uuid:'180f', characteristics:[{uuid:'2a19', properties:['read'], value:'64'}]}]}).then(function () { console.log('m1 added'); })")
        XCTAssertTrue(app.staticTexts["m1 added"].waitForExistence(timeout: 5), "EZBLE.virtual.add didn't answer")
        // Started from a timer, so the console returns before the chooser opens.
        console(app, "setTimeout(function () { navigator.bluetooth.requestDevice({filters:[{services:['heart_rate']}]}).then(function (d) { window.__d = d; return d.gatt.connect(); }).then(function () { console.log('m1 connected'); }, function (e) { console.log('m1 failed ' + e); }); }, 3000); 'started'")
        closeDrawer(app)
        let device = app.buttons.matching(NSPredicate(format: "label CONTAINS 'M1 test'")).firstMatch
        XCTAssertTrue(device.waitForExistence(timeout: 10), "Virtual device not in the chooser")
        device.tap()
        sleep(2)

        // Straight to the native handler, past the polyfill, with Battery's predictable ids.
        console(app, "var h = window.webkit.messageHandlers.ezble; Promise.all([h.postMessage({cmd:'read', device: __d.id, characteristic:'vc1_0'}), h.postMessage({cmd:'getCharacteristics', device: __d.id, service:'vs1'})].map(function (p) { return p.then(function (v) { return 'LEAK ' + JSON.stringify(v); }, function (e) { return 'BLOCKED ' + e; }); })).then(function (r) { console.log('m1 ' + r.join(' | ')); })")
        let result = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'm1 ' AND label CONTAINS '|'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 5), "No result from the raw calls")
        shot(app, "m1-result")
        XCTAssertFalse(result.label.contains("LEAK"), "A guessed id reached an ungranted service: \(result.label)")
        XCTAssertEqual(result.label.components(separatedBy: "SecurityError").count - 1, 2, result.label)

        // The page's enable(true) didn't flip the saved switch.
        app.buttons["Virtual"].tap()
        let toggle = app.switches["Virtual devices only"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "0", "A page changed the saved Virtual devices only switch")
        shot(app, "virtual-switch")
    }

    override func tearDown() {
        let app = XCUIApplication()
        guard app.state == .runningForeground, app.buttons["Dev tools"].exists else { return }
        console(app, clearVirtual)
    }
}
