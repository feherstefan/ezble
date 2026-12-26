import SwiftUI
import UIKit
import WebKit
import SafariServices
import AuthenticationServices
import Observation

/// The full-screen "app mode" behind Ride (spec FS-01..09, RUN-01, RUN-03), and what's particular to
/// suffer.online, the site it was built with. RideSite says which website it shows.
enum AppMode {
    static let sufferHome = URL(string: "https://suffer.online/")!
    private static let sufferHosts: Set<String> = ["suffer.online", "www.suffer.online"]

    static func isSuffer(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host?.lowercased() else { return false }
        return sufferHosts.contains(host)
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
    static func make(bridge: WebBluetoothBridge, rideSite: RideSite? = nil, devTools: DevTools? = nil) -> WKWebView {
        let appMode = rideSite != nil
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
            // FS-01, FS-09
            webView.scrollView.bounces = false
            webView.allowsLinkPreview = false
            webView.allowsBackForwardNavigationGestures = false
            if rideSite?.isSuffer == true {
                // FS-07: its theme colour all round. Other sites keep WebKit's own insets and colours.
                webView.scrollView.contentInsetAdjustmentBehavior = .never
                webView.isOpaque = false
                webView.backgroundColor = AppMode.themeColor
                webView.scrollView.backgroundColor = AppMode.themeColor
                webView.underPageBackgroundColor = AppMode.themeColor
            }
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

/// The app-mode web view. It shows Ride's website and its sign-in pages; anything else opens over it.
@MainActor @Observable
final class AppModeModel: NSObject {
    let site: RideSite
    let bridge: WebBluetoothBridge
    @ObservationIgnored let webView: WKWebView

    /// What's painted above the page: suffer.online's theme, or the colour another site's page has.
    private(set) var frameColor: UIColor
    var externalLink: ExternalLink?
    var legalLink: ExternalLink?
    var errorMessage: String?
    /// Another site showing inside this web view, with a bar to come back.
    enum Away: Equatable {
        /// Sign-in (until https callbacks are set up, see SignIn).
        case signIn(SignIn.Provider)
        case page(host: String)
    }
    private(set) var away: Away?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private var signInURL: URL?
    @ObservationIgnored private var authSession: ASWebAuthenticationSession?
    @ObservationIgnored private let downloads = DownloadHandler()
    @ObservationIgnored private var started = false

    private var workoutActive: Bool { bridge.wakeLocks > 0 }

    init(site: RideSite) {
        self.site = site
        let bridge = WebBluetoothBridge(space: .ride)
        bridge.rideSite = site
        self.bridge = bridge
        webView = WebViewFactory.make(bridge: bridge, rideSite: site)
        frameColor = site.isSuffer ? AppMode.themeColor : .systemBackground
        super.init()
        if !site.isSuffer {
            observations = [
                webView.observe(\.themeColor) { [weak self] _, _ in MainActor.assumeIsolated { self?.updateFrameColor() } },
                webView.observe(\.underPageBackgroundColor) { [weak self] _, _ in MainActor.assumeIsolated { self?.updateFrameColor() } },
            ]
        }
        webView.navigationDelegate = self
        webView.uiDelegate = self
        downloads.view = webView
        bridge.shareHandler = { [weak self] request in
            guard let self else { return false }
            return await ShareSheet.present(request.items, from: self.webView)
        }
    }

    private func updateFrameColor() {
        frameColor = webView.themeColor ?? webView.underPageBackgroundColor ?? .systemBackground
    }

    /// Loads the site the first time, or a specific page of it handed over from the browser.
    func start(at url: URL? = nil) {
        if let url, site.contains(url) {
            started = true
            load(url)
        } else if !started {
            started = true
            load(site.home) // WEB-01, WEB-09: always the start page, never a saved OAuth return URL
        }
    }

    /// RUN-08: keyboard focus to the page (launch, return to the app, after any native sheet).
    func focus() {
        DispatchQueue.main.async { self.webView.focus() }
    }

    func reload() {
        errorMessage = nil
        if webView.url == nil { load(site.home) } else { webView.reload() }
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
        case .offSite(let url):
            away = .page(host: url.host ?? "")
            load(url)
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

    /// https callbacks are registered for suffer.online only.
    private var systemSignIn: Bool { SignIn.httpsCallbacksReady && site.isSuffer }

    /// With https callbacks: ASWebAuthenticationSession (Google blocks OAuth in web views), reusing the
    /// Safari login, and the result loads back into this web view so the page's sessionStorage state matches.
    /// Without: the provider's page loads right here, with a native Cancel bar (no browser chrome to go back).
    private func startSignIn(_ url: URL, _ provider: SignIn.Provider) {
        signInURL = url
        guard systemSignIn else {
            away = .signIn(provider)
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
    func setDemoSignIn(_ on: Bool) { away = on ? .signIn(.strava) : nil }
    func setDemoError(_ on: Bool) { errorMessage = on ? "The Internet connection appears to be offline." : nil }
    #endif

    /// The bar's button: back to the site from a sign-in or another site's page.
    func comeBack() {
        away = nil
        load(site.isSuffer ? SignIn.cancelURL(for: signInURL) : site.home)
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
        if let away {
            // The provider's pages and redirects load here until we're back on the site.
            if site.contains(url) {
                self.away = nil
            } else if case .page = away {
                self.away = .page(host: url.host ?? "")
            }
            return .allow
        }
        let route = LinkRouter.route(url, site: site, workout: workoutActive, linkActivated: navigationAction.navigationType == .linkActivated)
        if route == .stay { return .allow }
        // Allowed as they are, not loaded again: a login can be a POST.
        if case .signIn(_, let provider) = route, !systemSignIn {
            signInURL = url
            away = .signIn(provider)
            return .allow
        }
        if case .offSite(let url) = route {
            away = .page(host: url.host ?? "")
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

    /// RUN-04: the page's process died (often memory). Reload the same page right away: suffer.online
    /// offers "Carry on" from its journal and reconnects its devices through getDevices().
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        BluetoothCore.shared.log("webcontent.terminated", ["url": webView.url?.absoluteString ?? ""])
        bridge.pageWillChange()
        let target = webView.url.flatMap { site.contains($0) && !SignIn.isOAuthReturn($0) ? $0 : nil } ?? site.home
        away = nil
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
            let route = LinkRouter.route(url, site: site, workout: workoutActive, linkActivated: true, newWindow: true)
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
    let onChangeSite: () -> Void
    let onExit: () -> Void

    /// Another site's page also runs under the home indicator, where WebKit insets it. The top stays
    /// below the Dynamic Island, in the page's own colour.
    private var pageEdges: Edge.Set {
        if model.bridge.edgeToEdge { return .all }
        return model.site.isSuffer ? [] : [.bottom, .horizontal]
    }

    var body: some View {
        ZStack {
            Color(uiColor: model.frameColor).ignoresSafeArea()

            // Ride PiP's source layer, under the page: the card floats out from here when you leave mid-ride.
            // Inside the safe area, where the page covers it: its ink ground would paint the edges.
            RidePiPHost()

            VStack(spacing: 0) {
                // Above the page, not over it: a sign-in page keeps its own header.
                switch model.away {
                case .signIn(let provider):
                    AwayBar(title: "Signing in with \(provider.rawValue)", symbol: "person.badge.key", button: "Cancel", onBack: model.comeBack)
                case .page(let host):
                    AwayBar(title: host, symbol: "globe", button: "Back to \(model.site.name)", onBack: model.comeBack)
                case nil:
                    EmptyView()
                }

                ZStack {
                    // FS-04: inside the safe area, edges painted in the theme colour, until the page
                    // says it pads itself (EZBLE.setEdgeToEdge(true)); then edge to edge.
                    WebViewContainer(webView: model.webView)
                        .ignoresSafeArea(.container, edges: pageEdges)

                    if let message = model.errorMessage {
                        ContentUnavailableView {
                            Label("Can't reach \(model.away == nil ? model.site.name : "this page")", systemImage: "wifi.exclamationmark")
                        } description: {
                            Text(message)
                        } actions: {
                            Button("Try again") { model.reload() }
                                .buttonStyle(.borderedProminent)
                            if model.away == nil {
                                Button("Change website", action: onChangeSite)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(uiColor: model.site.isSuffer ? AppMode.themeColor : .systemBackground)
                            .ignoresSafeArea(edges: model.away == nil ? .all : [.bottom, .horizontal]))
                    }
                }
            }

            // Leaving app mode is deliberate and never available mid-workout.
            if !workoutActive && model.away == nil {
                ExitButton(action: onExit)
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

/// Shown while another site (a sign-in page) is inside app mode: there's no browser chrome to go back with.
struct AwayBar: View {
    let title: String
    let symbol: String
    let button: String
    let onBack: () -> Void

    var body: some View {
        HStack {
            Label(title, systemImage: symbol)
                .font(.lapBoard(.subheadline))
                .lineLimit(1)
                .truncationMode(.head) // the end of a host name says whose it is
            Spacer()
            Button(button, action: onBack)
                .lineLimit(1)
                .buttonStyle(.borderedProminent)
                .tint(.white)
                .foregroundStyle(Track.bandInk)
        }
        .foregroundStyle(Track.bandInk)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Track.cote.ignoresSafeArea(edges: [.top, .horizontal])) // flat côte d'azur band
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
    @State private var showSettings = false

    /// Ride with its website on screen (not the screen that asks for one).
    private var inRide: Bool { modes.current == .ride && modes.ride != nil && !modes.changingRideSite }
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
                if let model = modes.dev { browser(model) }
            case .ride:
                if let model = modes.ride, !modes.changingRideSite {
                    // Leaving Ride goes straight back to Browse; the ⋯ menu there switches to anything else.
                    AppModeView(model: model, workoutActive: workoutActive, onChangeSite: modes.changeRideSite) { select(.browse) }
                        .transition(.move(edge: .bottom))
                        .zIndex(1)
                } else if modes.ride != nil || RideSiteStore.shared.site == nil {
                    RideSiteChooserView(current: RideSiteStore.shared.site) { site in
                        withAnimation(.easeInOut(duration: 0.25)) { modes.setRideSite(site) }
                    } onCancel: {
                        withAnimation(.easeInOut(duration: 0.25)) { modes.cancelRideSite() }
                    }
                    .transition(.opacity)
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
                    onOpenInRide: { url in select(.ride, url: url) })
            .id(model.space) // Browse and Dev are separate pages, never one view reused
    }

    private func select(_ space: Space) { select(space, url: nil) }

    private func select(_ space: Space, url: URL?) {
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
            select(.ride, url: AppMode.sufferHome)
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
