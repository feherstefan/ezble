import SwiftUI
import UIKit
import WebKit
import SafariServices
import AuthenticationServices
import Observation

/// suffer.online's full-screen "app mode" (spec FS-01..09, RUN-01, RUN-03).
enum AppMode {
    static let home = URL(string: "https://suffer.online/")!
    static let hosts: Set<String> = ["suffer.online", "www.suffer.online"]

    static func isAppURL(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host?.lowercased() else { return false }
        return hosts.contains(host)
    }

    /// suffer.online's theme background (#181715 dark, #f6f3ec light), following the phone (FS-07).
    static var themeColor: UIColor {
        UIColor(named: "LaunchBackground") ?? UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0x18 / 255, green: 0x17 / 255, blue: 0x15 / 255, alpha: 1)
                : UIColor(red: 0xF6 / 255, green: 0xF3 / 255, blue: 0xEC / 255, alpha: 1)
        }
    }

    /// FS-09: no pinch or double-tap zoom, no long-press callouts outside text fields.
    static let touchScript = #"""
(function () {
  var meta = document.querySelector('meta[name=viewport]');
  if (!meta) { meta = document.createElement('meta'); meta.name = 'viewport'; document.head.appendChild(meta); }
  var content = meta.content || 'width=device-width, initial-scale=1';
  if (!/maximum-scale/.test(content)) content += ', maximum-scale=1';
  if (!/user-scalable/.test(content)) content += ', user-scalable=no';
  meta.content = content;
  var style = document.createElement('style');
  style.textContent = 'html{-webkit-touch-callout:none;-webkit-text-size-adjust:100%}' +
    'input,textarea,[contenteditable]{-webkit-touch-callout:default}';
  document.head.appendChild(style);
})();
"""#
}

/// RUN-08 helpers. Deliberately an extension, not a WKWebView subclass overriding `keyCommands`:
/// that override made every tap on a web page's text field crash the app (UIKit aborted in
/// -[UIGestureRecognizer _delayTouchesForEvent:inPhase:], "object cannot be nil"), reproduced by
/// EZBLEUITests/BrowserSearchCrashTests. Cmd+. is a SwiftUI keyboard shortcut in AppModeView instead.
extension WKWebView {
    /// Sends Escape to the page, for keyboards without an Esc key (Cmd+.).
    func sendEscape() {
        let script = """
        (function () {
          var target = document.activeElement || document.body || document;
          ['keydown', 'keyup'].forEach(function (type) {
            target.dispatchEvent(new KeyboardEvent(type, { key: 'Escape', code: 'Escape', keyCode: 27, which: 27, bubbles: true, cancelable: true }));
          });
        })();
        """
        callAsyncJavaScript(script, arguments: [:], in: nil, in: .page, completionHandler: nil)
    }

    /// Takes keyboard focus once it's on screen.
    func focus() {
        guard window != nil, !isFirstResponder else { return }
        becomeFirstResponder()
    }
}

/// Builds the app's web views with the Web Bluetooth shim installed.
@MainActor
enum WebViewFactory {
    static func make(bridge: WebBluetoothBridge, appMode: Bool, devTools: DevTools? = nil) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = bridge.space.dataStore // WEB-02: persistent, one per mode
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = [] // RUN-07: beeps without a tap
        config.dataDetectorTypes = []
        // WKWebView's default application name plus our token, e.g. "Mobile/15E148 EZBLE/0.1" (PP-05).
        config.applicationNameForUserAgent = "Mobile/15E148 \(WebBluetoothBridge.userAgentToken)"

        let scripts = config.userContentController
        #if DEBUG
        scripts.addUserScript(WKUserScript(source: "window.__ezbleDebug = true;", injectionTime: .atDocumentStart,
                                           forMainFrameOnly: true, in: .page))
        if appMode && ReplayTrainer.isEnabled {
            scripts.addUserScript(WKUserScript(source: ReplayTrainer.source, injectionTime: .atDocumentStart,
                                               forMainFrameOnly: true, in: .page))
        }
        #endif
        scripts.addUserScript(WKUserScript(source: WebBluetoothPolyfill.source, injectionTime: .atDocumentStart,
                                           forMainFrameOnly: true, in: .page))
        if let devTools {
            // Dev only: console, errors and network requests for the tools drawer.
            scripts.addUserScript(WKUserScript(source: DevConsoleScript.source, injectionTime: .atDocumentStart,
                                               forMainFrameOnly: true, in: .page))
            scripts.add(DevConsoleHandler(tools: devTools), contentWorld: .page, name: DevConsoleScript.handlerName)
        }
        if appMode {
            scripts.addUserScript(WKUserScript(source: AppMode.touchScript, injectionTime: .atDocumentEnd,
                                               forMainFrameOnly: true, in: .page))
        }

        let webView = WKWebView(frame: .zero, configuration: config)
        scripts.addScriptMessageHandler(bridge, contentWorld: .page, name: WebBluetoothBridge.handlerName)
        bridge.webView = webView
        #if DEBUG
        webView.isInspectable = true // Safari › Develop on the Mac
        #else
        webView.isInspectable = bridge.space == .dev // Dev mode: Web Inspector in release builds too
        #endif

        if appMode {
            // FS-01, FS-07, FS-09
            webView.scrollView.contentInsetAdjustmentBehavior = .never
            webView.scrollView.bounces = false
            webView.allowsLinkPreview = false
            webView.allowsBackForwardNavigationGestures = false
            webView.isOpaque = false
            webView.backgroundColor = AppMode.themeColor
            webView.scrollView.backgroundColor = AppMode.themeColor
            webView.underPageBackgroundColor = AppMode.themeColor
        } else {
            webView.allowsBackForwardNavigationGestures = true
        }
        return webView
    }
}

/// JavaScript alert() and confirm() as native alerts.
@MainActor
enum WebDialogs {
    static func show(_ message: String, in webView: WKWebView, cancellable: Bool) async -> Bool {
        guard var presenter = webView.window?.rootViewController else { return false }
        while let presented = presenter.presentedViewController { presenter = presented }
        return await withCheckedContinuation { continuation in
            let alert = UIAlertController(title: webView.url?.host, message: message, preferredStyle: .alert)
            if cancellable {
                alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in continuation.resume(returning: false) })
            }
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in continuation.resume(returning: true) })
            presenter.present(alert, animated: true)
        }
    }
}

struct ExternalLink: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

/// The app-mode web view. It only ever shows suffer.online; anything else opens over it.
@MainActor @Observable
final class AppModeModel: NSObject {
    let bridge: WebBluetoothBridge
    @ObservationIgnored let webView: WKWebView

    var externalLink: ExternalLink?
    var legalLink: ExternalLink?
    var errorMessage: String?
    /// Sign-in running inside this web view (until https callbacks are set up, see SignIn).
    private(set) var signingIn: SignIn.Provider?
    @ObservationIgnored private var signInURL: URL?
    @ObservationIgnored private var authSession: ASWebAuthenticationSession?
    @ObservationIgnored private let downloads = DownloadHandler()
    @ObservationIgnored private var started = false

    private var workoutActive: Bool { bridge.wakeLocks > 0 }

    override init() {
        let bridge = WebBluetoothBridge(space: .ride)
        self.bridge = bridge
        webView = WebViewFactory.make(bridge: bridge, appMode: true)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        downloads.view = webView
        bridge.shareHandler = { [weak self] request in
            guard let self else { return false }
            return await ShareSheet.present(request.items, from: self.webView)
        }
    }

    /// Loads suffer.online the first time, or a specific suffer.online page handed over from the browser.
    func start(at url: URL? = nil) {
        if let url, AppMode.isAppURL(url) {
            started = true
            load(url)
        } else if !started {
            started = true
            load(AppMode.home) // WEB-01, WEB-09: always the root, never a saved OAuth return URL
        }
    }

    /// RUN-08: keyboard focus to the page (launch, return to the app, after any native sheet).
    func focus() {
        DispatchQueue.main.async { self.webView.focus() }
    }

    func reload() {
        errorMessage = nil
        if webView.url == nil { load(AppMode.home) } else { webView.reload() }
    }

    private func load(_ url: URL) {
        errorMessage = nil
        webView.load(URLRequest(url: url))
    }

    /// WEB-07 / RUN-03: carries out a route other than `.stay`.
    private func open(_ route: LinkRoute) {
        switch route {
        case .stay:
            break
        case .legal(let url):
            legalLink = ExternalLink(url: url)
        case .signIn(let url, let provider):
            startSignIn(url, provider)
        case .otherApp(let url):
            Task {
                let opened = await UIApplication.shared.open(url, options: [.universalLinksOnly: true])
                if !opened { externalLink = ExternalLink(url: url) }
            }
        case .safari(let url):
            externalLink = ExternalLink(url: url)
        case .system(let url):
            UIApplication.shared.open(url)
        }
    }

    // MARK: Sign-in (WEB-05, WEB-06)

    /// With https callbacks: ASWebAuthenticationSession (Google blocks OAuth in web views), reusing the
    /// Safari login, and the result loads back into this web view so the page's sessionStorage state matches.
    /// Without: the provider's page loads right here, with a native Cancel bar (no browser chrome to go back).
    private func startSignIn(_ url: URL, _ provider: SignIn.Provider) {
        signInURL = url
        guard SignIn.httpsCallbacksReady else {
            signingIn = provider
            webView.load(URLRequest(url: url))
            return
        }
        let session = ASWebAuthenticationSession(url: url, callback: .https(host: "suffer.online", path: "/")) { [weak self] callback, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.authSession = nil
                    self.load(callback ?? SignIn.cancelURL(for: self.signInURL))
                }
            }
        }
        session.prefersEphemeralWebBrowserSession = false // DEC-09: reuse the Safari login
        session.presentationContextProvider = self
        authSession = session
        if !session.start() { load(SignIn.cancelURL(for: url)) }
    }

    #if DEBUG
    func setDemoSignIn(_ on: Bool) { signingIn = on ? .strava : nil }
    func setDemoError(_ on: Bool) { errorMessage = on ? "The Internet connection appears to be offline." : nil }
    #endif

    func cancelSignIn() {
        signingIn = nil
        load(SignIn.cancelURL(for: signInURL))
    }
}

extension AppModeModel: ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated { webView.window ?? ASPresentationAnchor() }
    }
}

extension AppModeModel: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        if navigationAction.shouldPerformDownload { return .download } // WEB-08: <a download>
        guard let url = navigationAction.request.url, navigationAction.targetFrame?.isMainFrame ?? true else { return .allow }
        switch url.scheme {
        case "about", "blob", "data": return .allow
        default: break
        }
        if signingIn != nil {
            // In-view sign-in: the provider's pages and redirects load here until we're back on suffer.online.
            if AppMode.isAppURL(url) { signingIn = nil }
            return .allow
        }
        let route = LinkRouter.route(url, workout: workoutActive, linkActivated: navigationAction.navigationType == .linkActivated)
        if route == .stay { return .allow }
        if case .signIn(_, let provider) = route, !SignIn.httpsCallbacksReady {
            signInURL = url
            signingIn = provider
            return .allow
        }
        open(route)
        return .cancel
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        navigationResponse.canShowMIMEType ? .allow : .download
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = downloads
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = downloads
    }

    /// RUN-04: the page's process died (often memory). Reload the same page right away; suffer.online
    /// offers "Carry on" from its journal and reconnects its devices through getDevices().
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        BluetoothCore.shared.log("webcontent.terminated", ["url": webView.url?.absoluteString ?? ""])
        bridge.pageWillChange()
        let target = webView.url.flatMap { AppMode.isAppURL($0) && !SignIn.isOAuthReturn($0) ? $0 : nil } ?? AppMode.home
        load(target)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        errorMessage = nil
        bridge.pageWillChange()
        LaunchTimeline.mark("request")
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        LaunchTimeline.mark("commit")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        LaunchTimeline.mark("loaded", finish: true) // PERF-01 target: ≤ 2 s on an iPhone 11-class device
        focus()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        show(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        show(error)
    }

    private func show(_ error: Error) {
        let nsError = error as NSError
        guard !(nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled) else { return }
        // Frame-load-interrupted happens when we cancel a navigation to route it elsewhere.
        guard !(nsError.domain == "WebKitErrorDomain" && nsError.code == 102) else { return }
        errorMessage = error.localizedDescription
    }

    /// target=_blank and window.open (WEB-07): never a second web view; routed like a tapped link.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            let route = LinkRouter.route(url, workout: workoutActive, linkActivated: true)
            if route == .stay { webView.load(navigationAction.request) } else { open(route) }
        }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async {
        _ = await WebDialogs.show(message, in: webView, cancellable: false)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await WebDialogs.show(message, in: webView, cancellable: true)
    }
}

struct AppModeView: View {
    let model: AppModeModel
    let workoutActive: Bool
    let onExit: () -> Void

    var body: some View {
        ZStack {
            Color(uiColor: AppMode.themeColor).ignoresSafeArea()

            // Ride PiP's source layer, under the page: the card floats out from here when you leave mid-ride.
            RidePiPHost().ignoresSafeArea()

            // FS-04: inside the safe area, edges painted in the theme colour, until the page
            // says it pads itself (EZBLE.setEdgeToEdge(true)); then edge to edge.
            WebViewContainer(webView: model.webView)
                .ignoresSafeArea(.container, edges: model.bridge.edgeToEdge ? .all : [])

            if let message = model.errorMessage {
                ContentUnavailableView {
                    Label("Can't reach suffer.online", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try again") { model.reload() }
                        .buttonStyle(.borderedProminent)
                }
                .background(Color(uiColor: AppMode.themeColor))
            }

            // Leaving app mode is deliberate and never available mid-workout.
            if !workoutActive && model.signingIn == nil {
                ExitButton(action: onExit)
            }

            if let provider = model.signingIn {
                SignInBar(provider: provider, onCancel: model.cancelSignIn)
            }

            // RUN-08: Cmd+. sends Escape to the page (keyboards without an Esc key).
            Button("Escape") { model.webView.sendEscape() }
                .keyboardShortcut(".", modifiers: .command)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        // RUN-01: native UI over the page is always a sheet, so the page stays visible and keeps drawing.
        .sheet(item: Binding(
            get: { model.bridge.chooser },
            set: { if $0 == nil { model.bridge.cancelChooser() } }
        ), onDismiss: model.focus) { chooser in
            DeviceChooserView(chooser: chooser,
                              onPick: { model.bridge.pick($0) },
                              onCancel: { model.bridge.cancelChooser() })
        }
        .sheet(item: Binding(
            get: { model.externalLink },
            set: { model.externalLink = $0 }
        ), onDismiss: model.focus) { link in
            SafariView(url: link.url) { model.externalLink = nil }
                .ignoresSafeArea()
        }
        .sheet(item: Binding(
            get: { model.legalLink },
            set: { model.legalLink = $0 }
        ), onDismiss: model.focus) { link in
            LegalSheet(url: link.url) { model.legalLink = nil }
        }
    }
}

/// Shown while a provider's sign-in page is inside app mode: there's no browser chrome to go back with.
struct SignInBar: View {
    let provider: SignIn.Provider
    let onCancel: () -> Void

    var body: some View {
        VStack {
            HStack {
                Label("Signing in with \(provider.rawValue)", systemImage: "person.badge.key")
                    .font(.lapBoard(.subheadline))
                Spacer()
                Button("Cancel", action: onCancel)
                    .buttonStyle(.borderedProminent)
                    .tint(.white)
                    .foregroundStyle(Track.bandInk)
            }
            .foregroundStyle(Track.bandInk)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Track.cote.ignoresSafeArea(edges: .top)) // flat côte d'azur band
            Spacer()
        }
    }
}

/// A small button back to browser mode. It sits in the screen's unused inset band beside the
/// Dynamic Island or notch, away from the rounded corner, and fades after a few seconds.
struct ExitButton: View {
    let action: () -> Void
    @State private var faded = false
    /// Measured where the safe area applies; a view that ignores the safe area always reports zero.
    @State private var insets = EdgeInsets()

    private static let visualSize: CGFloat = 32
    private static let touchSize: CGFloat = 44

    var body: some View {
        ZStack {
            GeometryReader { safe in
                Color.clear
                    .onAppear { insets = safe.safeAreaInsets }
                    .onChange(of: safe.safeAreaInsets) { _, new in insets = new }
            }
            GeometryReader { full in
                Button(action: action) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 14, weight: .bold))
                        .frame(width: Self.visualSize, height: Self.visualSize)
                        .background(Track.cote, in: Circle()) // flat côte d'azur, no glass
                        .frame(width: Self.touchSize, height: Self.touchSize)
                        .contentShape(Rectangle())
                }
                .tint(Track.bandInk)
                .opacity(faded ? 0.4 : 1)
                .position(position(in: full.size))
                .accessibilityLabel("Leave Ride")
                .accessibilityHint("Goes back to Browse")
            }
            .ignoresSafeArea()
        }
        .task {
            try? await Task.sleep(for: .seconds(4))
            withAnimation(.easeOut(duration: 0.6)) { faded = true }
        }
    }

    /// In full-screen coordinates. Portrait: the top band, about a fifth of the way across, left of the
    /// Dynamic Island and clear of the corner curve. Landscape: the side band, above the island.
    /// No band (iPad, home-button iPhones): just inside the top-leading corner.
    private func position(in size: CGSize) -> CGPoint {
        let half = Self.touchSize / 2
        if insets.top >= Self.touchSize {
            return CGPoint(x: max(insets.leading + 60, size.width * 0.2), y: insets.top / 2)
        }
        if insets.leading >= Self.touchSize {
            return CGPoint(x: insets.leading / 2, y: max(insets.top + 70, size.height * 0.22))
        }
        if insets.trailing >= Self.touchSize {
            return CGPoint(x: size.width - insets.trailing / 2, y: max(insets.top + 70, size.height * 0.22))
        }
        return CGPoint(x: insets.leading + 12 + half, y: insets.top + 12 + half)
    }
}

/// SFSafariViewController in a sheet (RUN-03, WEB-07).
struct SafariView: UIViewControllerRepresentable {
    let url: URL
    let onDone: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.delegate = context.coordinator
        controller.dismissButtonStyle = .done
        return controller
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}

    final class Coordinator: NSObject, SFSafariViewControllerDelegate {
        let onDone: () -> Void
        init(onDone: @escaping () -> Void) { self.onDone = onDone }
        func safariViewControllerDidFinish(_ controller: SFSafariViewController) { onDone() }
    }
}

/// Shows the current mode (Browse, Dev or Ride), the first-launch chooser, the Scanner and Settings.
struct RootView: View {
    let modes: ModeController
    /// Built once the scene exists (see EZBLEApp for why the web views must not exist earlier).
    @State private var lifecycle: BackgroundCoordinator?
    @State private var showScanner = false
    @State private var showSettings = false

    private var inRide: Bool { modes.current == .ride }
    /// FS-03: a held wake lock means a workout is running.
    private var workoutActive: Bool { inRide && (modes.ride?.bridge.wakeLocks ?? 0) > 0 }
    /// FS-05: keep the screen on while the visible page holds a wake lock.
    private var keepAwake: Bool { (modes.currentBridge?.wakeLocks ?? 0) > 0 }

    var body: some View {
        ZStack {
            switch modes.current {
            case nil:
                ModeChooserView { space in withAnimation(.easeInOut(duration: 0.25)) { modes.choose(space) } }
                    .transition(.opacity)
            case .browse:
                if let model = modes.browse { browser(model) }
            case .dev:
                if let model = modes.dev {
                    browser(model)
                    if showScanner {
                        ScanView(onClose: { withAnimation(.easeInOut(duration: 0.2)) { showScanner = false } },
                                 onSelectMode: select, onSettings: { showSettings = true })
                            .transition(.opacity)
                    }
                }
            case .ride:
                if let model = modes.ride {
                    // Leaving Ride goes straight back to Browse; the ⋯ menu there switches to anything else.
                    AppModeView(model: model, workoutActive: workoutActive) { select(.browse) }
                        .transition(.move(edge: .bottom))
                        .zIndex(1)
                }
            }
        }
        .statusBarHidden(inRide) // FS-02
        .persistentSystemOverlays(workoutActive ? .hidden : .automatic) // FS-03: home indicator
        .defersSystemGestures(on: workoutActive ? .vertical : []) // FS-03: first edge swipe only shows the indicator
        .sheet(isPresented: $showSettings) {
            SettingsView(modes: modes) { showSettings = false }
        }
        .onAppear {
            if lifecycle == nil { lifecycle = BackgroundCoordinator { modes.bridges } }
            LaunchTimeline.mark("webviews")
            modes.activate()
        }
        #if DEBUG
        .task { TelemetryDemo.startIfRequested(); if DesignDemo.isEnabled { await runDesignDemo() } }
        #endif
        .onChange(of: keepAwake, initial: true) { _, awake in
            UIApplication.shared.isIdleTimerDisabled = awake
        }
        // RUN-05: only a real trip to the background holds the page's events back; .inactive (Control
        // Center, a banner) changes nothing. UIKit notifications, not @Environment(\.scenePhase): reading
        // scenePhase in this root view made every tap on a web page's text field crash the app
        // (-[UIGestureRecognizer _delayTouchesForEvent:inPhase:]), reproduced by BrowserSearchCrashTests.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            lifecycle?.didEnterBackground()
            RidePiP.shared.didEnterBackground()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            lifecycle?.didBecomeActive()
            RidePiP.shared.didBecomeActive()
            if inRide { modes.ride?.focus() }
        }
    }

    private func browser(_ model: BrowserModel) -> some View {
        BrowserView(model: model,
                    onSelectMode: select,
                    onSettings: { showSettings = true },
                    onOpenScanner: { withAnimation(.easeInOut(duration: 0.2)) { showScanner = true } },
                    onOpenInRide: { url in select(.ride, url: url) })
            .id(model.space) // Browse and Dev are separate pages, never one view reused
    }

    private func select(_ space: Space) { select(space, url: nil) }

    private func select(_ space: Space, url: URL?) {
        if space != .dev { showScanner = false }
        withAnimation(.easeInOut(duration: 0.25)) { modes.show(space, url: url) }
    }

    #if DEBUG
    /// `-design-demo`: every native screen in light and dark, saved for design review.
    private func runDesignDemo() async {
        for (style, suffix) in [(UIUserInterfaceStyle.light, "light"), (.dark, "dark")] {
            DesignDemo.setAppearance(style)
            select(.browse)
            try? await Task.sleep(for: .seconds(3))
            DesignDemo.snapshot("browser-\(suffix)")
            guard let browser = modes.browse else { continue }
            browser.bridge.showDemoChooser()
            try? await Task.sleep(for: .seconds(2))
            DesignDemo.snapshot("chooser-\(suffix)")
            browser.bridge.hideDemoChooser()
            try? await Task.sleep(for: .seconds(1))
            browser.bridge.showEmptyDemoChooser()
            try? await Task.sleep(for: .seconds(6.5))
            DesignDemo.snapshot("chooser-empty-\(suffix)")
            browser.bridge.hideDemoChooser()
            try? await Task.sleep(for: .seconds(1))
            select(.dev)
            showScanner = true
            try? await Task.sleep(for: .seconds(6))
            DesignDemo.snapshot("scanner-\(suffix)")
            NotificationCenter.default.post(name: .designDemoOpenDevice, object: nil)
            try? await Task.sleep(for: .seconds(2.5))
            DesignDemo.snapshot("scanner-device-\(suffix)")
            NotificationCenter.default.post(name: .designDemoCloseDevice, object: nil)
            try? await Task.sleep(for: .seconds(1))
            select(.ride)
            guard let app = modes.ride else { continue }
            app.setDemoSignIn(true)
            try? await Task.sleep(for: .seconds(3))
            DesignDemo.snapshot("signin-\(suffix)")
            app.setDemoSignIn(false)
            try? await Task.sleep(for: .seconds(4))
            DesignDemo.snapshot("appmode-\(suffix)")
            app.setDemoError(true)
            try? await Task.sleep(for: .seconds(1.5))
            DesignDemo.snapshot("offline-\(suffix)")
            app.setDemoError(false)
        }
        DesignDemo.setAppearance(.unspecified)
    }
    #endif
}
