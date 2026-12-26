import XCTest

/// Ride PiP: with a live (synthetic) ride in app mode, leaving the app floats the card.
final class RidePiPTests: XCTestCase {
    func testLeavingMidRideStartsPiP() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-startMode", "ride", "-rideSite", "https://suffer.online/", "-openAppModeAtLaunch", "<true/>", "-pip-demo", "-ridePiPEnabled", "<true/>"]
        app.launch()
        sleep(6) // page loads, demo telemetry goes live, card is enqueued

        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let pip = springboard.otherElements["PIPUIView"]
        let window = springboard.descendants(matching: .any).matching(
            NSPredicate(format: "identifier CONTAINS[c] 'pip' OR label CONTAINS[c] 'picture in picture'")).firstMatch
        let appeared = pip.waitForExistence(timeout: 6) || window.waitForExistence(timeout: 2)

        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "home-with-pip"
        shot.lifetime = .keepAlways
        add(shot)
        sleep(3)
        let later = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        later.name = "home-with-pip-later"
        later.lifetime = .keepAlways
        add(later)

        XCTAssertTrue(appeared, "No PiP window on the home screen")
        app.activate()
    }
}
