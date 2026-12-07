import XCTest

/// Reproduces the browser crash: tapping a web page's search field (DuckDuckGo) aborted in
/// -[UIGestureRecognizer _delayTouchesForEvent:inPhase:] ("object cannot be nil").
final class BrowserSearchCrashTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testTappingDuckDuckGoSearchDoesNotCrash() throws {
        let app = XCUIApplication()
        // Start in browser mode, not suffer.online's app mode (UserDefaults argument domain).
        app.launchArguments = ["-startMode", "browse", "-openAppModeAtLaunch", "<false/>"] // older builds read the second
        app.launch()

        // Go to DuckDuckGo through the browser's menu: ⋯ → Home (in every build since Phase 3).
        let more = app.buttons["More"]
        XCTAssertTrue(more.waitForExistence(timeout: 20), "browser menu not found")
        print("STEP menu")
        more.tap()
        let home = app.buttons["Home"]
        XCTAssertTrue(home.waitForExistence(timeout: 5), "Home item not found")
        home.tap()
        print("STEP home")
        sleep(4)

        let web = app.webViews.firstMatch
        XCTAssertTrue(web.waitForExistence(timeout: 20), "browser web view never appeared")

        // DuckDuckGo's box: the text field whose placeholder is "Search privately".
        let ddg = web.textFields.matching(NSPredicate(format: "placeholderValue == %@", "Search privately")).firstMatch
        let anySearch = web.searchFields.firstMatch
        var field: XCUIElement?
        for _ in 0..<30 where field == nil {
            if ddg.exists { field = ddg } else if anySearch.exists { field = anySearch } else { sleep(1) }
        }
        guard let field else {
            print("WEB TREE BEGIN\n\(web.debugDescription)\nWEB TREE END")
            XCTFail("no DuckDuckGo search field")
            return
        }
        print("FIELD \(field.debugDescription)")
        for (i, f) in web.descendants(matching: .any).allElementsBoundByIndex.enumerated()
            where [.searchField, .textField, .textView].contains(f.elementType) {
            print("CANDIDATE \(i) type=\(f.elementType.rawValue) frame=\(f.frame) hittable=\(f.isHittable) label=\(f.label) placeholder=\(f.placeholderValue ?? "")")
        }
        // Tap the page's search box until the keyboard is up, type, dismiss; repeat. The crash was intermittent.
        for attempt in 1...5 {
            print("STEP tap-page-search \(attempt)")
            var focused = false
            for _ in 0..<4 where !focused {
                field.tap()
                focused = app.keyboards.firstMatch.waitForExistence(timeout: 2)
                XCTAssertEqual(app.state, .runningForeground, "app is no longer running after tap \(attempt)")
            }
            print("STEP keyboard \(focused)")
            if focused {
                app.typeText("ez ble ")
                sleep(1)
                XCTAssertEqual(app.state, .runningForeground, "app is no longer running after typing \(attempt)")
                web.swipeDown() // dismiss the keyboard by scrolling, as a person would
                sleep(1)
            }
        }
    }
}
