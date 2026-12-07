import SwiftUI

@main
struct EZBLEApp: App {
    // These use State's deferred initializer: the models (and their WKWebViews) are created when the
    // scene first needs them, not in init. Creating the web views in App.init, before any window or
    // scene existed, made every tap on a web page's text field crash the app (UIKit aborted in
    // -[UIGestureRecognizer _delayTouchesForEvent:inPhase:]); reproduced by BrowserSearchCrashTests.
    @State private var ble = BLEManager()
    /// Creates no web view itself: each mode's is made when that mode is first shown.
    @State private var modes = ModeController()

    init() {
        // Writing to a closed pipe (stderr after the debug console disconnects) must not kill the app.
        signal(SIGPIPE, SIG_IGN)
        LaunchTimeline.begin()
        AudioSetup.configure()
        MemoryMonitor.start()
    }

    var body: some Scene {
        WindowGroup {
            RootView(modes: modes)
                .environment(ble)
        }
    }
}
