import SwiftUI
import UIKit
import WebKit
import Observation

/// The browser of Browse and Dev: any site, with Web Bluetooth. Each mode has its own instance,
/// website data and saved devices.
@MainActor @Observable
final class BrowserModel: NSObject {
    static let home = URL(string: "https://duckduckgo.com/")!
    private let lastURLKey: String

    let space: Space
    let bridge: WebBluetoothBridge
    /// Dev only: what the tools drawer shows for this page.
    let devTools: DevTools?
    @ObservationIgnored let webView: WKWebView

    private(set) var address = ""
    private(set) var progress = 0.0
    private(set) var isLoading = false
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    var errorMessage: String?

    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private let downloads = DownloadHandler()

    /// The page is Ride's website (suffer.online while none is picked): Browse and Dev offer "Open in Ride".
    var isRideSite: Bool { URL(string: address).map((RideSiteStore.shared.site ?? .suffer).contains) ?? false }

    init(space: Space) {
        self.space = space
        lastURLKey = "lastURL.\(space.rawValue)"
        let bridge = WebBluetoothBridge(space: space)
        self.bridge = bridge
        let tools = space == .dev ? DevTools() : nil
        devTools = tools
        bridge.devTools = tools
        webView = WebViewFactory.make(bridge: bridge, devTools: tools)
        tools?.webView = webView
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        downloads.view = webView
        bridge.shareHandler = { [weak self] request in
            guard let self else { return false }
            return await ShareSheet.present(request.items, from: self.webView)
        }

        observations = [
            webView.observe(\.estimatedProgress) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.progress = view.estimatedProgress }
            },
            webView.observe(\.isLoading) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.isLoading = view.isLoading }
            },
            webView.observe(\.canGoBack) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.canGoBack = view.canGoBack }
            },
            webView.observe(\.canGoForward) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.canGoForward = view.canGoForward }
            },
            webView.observe(\.url) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.address = view.url?.absoluteString ?? "" }
            },
        ]

        #if DEBUG
        // UI tests: `-openURL <url>` opens a page directly, no typing into the address bar.
        if let forced = UserDefaults.standard.string(forKey: "openURL").flatMap(URL.init(string:)) {
            load(forced)
            return
        }
        #endif
        load(UserDefaults.standard.url(forKey: lastURLKey) ?? Self.home)
    }

    func load(_ url: URL) {
        errorMessage = nil
        webView.load(URLRequest(url: url))
    }

    func goHome() { load(Self.home) }

    /// Takes what was typed in the address bar: a URL, a bare domain, or a search.
    func go(to text: String) {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        if input.contains(" ") || !input.contains(".") {
            var components = URLComponents(string: "https://duckduckgo.com/")!
            components.queryItems = [URLQueryItem(name: "q", value: input)]
            if let url = components.url { load(url) }
            return
        }
        if let url = URL(string: input.contains("://") ? input : "https://" + input) { load(url) }
    }

    func reloadOrStop() {
        if isLoading { webView.stopLoading() } else { errorMessage = nil; webView.reload() }
    }
}

extension BrowserModel: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        if navigationAction.shouldPerformDownload { return .download }
        return .allow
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

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        bridge.pageWillChange()
        if let url = webView.url { load(url) } else { goHome() }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        errorMessage = nil
        bridge.pageWillChange()
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        devTools?.pageChanged(to: webView.url)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let url = webView.url { UserDefaults.standard.set(url, forKey: lastURLKey) }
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
        guard !(nsError.domain == "WebKitErrorDomain" && nsError.code == 102) else { return }
        errorMessage = error.localizedDescription
    }

    /// Links that open a new window (target="_blank", window.open) load in the same view.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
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

struct BrowserView: View {
    let model: BrowserModel
    let onSelectMode: (Space) -> Void
    let onSettings: () -> Void
    let onOpenInRide: (URL) -> Void

    @State private var addressText = ""
    @State private var showTools = false
    @FocusState private var addressFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                if model.space == .dev {
                    // Dev's tools drawer opens from this badge.
                    Button { showTools.toggle() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "wrench.and.screwdriver")
                                .font(.caption.weight(.bold))
                            Text("DEV")
                                .font(.lapBoard(.caption))
                        }
                        .foregroundStyle(Track.bandInk)
                        .padding(.horizontal, 7)
                        .frame(minHeight: 28)
                        .background(Track.cote)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dev tools")
                    .accessibilityHint("Opens the Bluetooth inspector, console, network and site tools")
                }
                Button { model.webView.goBack() } label: { Image(systemName: "chevron.backward") }
                    .disabled(!model.canGoBack)
                Button { model.webView.goForward() } label: { Image(systemName: "chevron.forward") }
                    .disabled(!model.canGoForward)
                TextField("Search or enter address", text: $addressText)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 36)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 8))
                    .foregroundStyle(Track.bandInk)
                    .tint(Track.stayer)
                    .environment(\.colorScheme, .light)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .focused($addressFocused)
                    .onSubmit { model.go(to: addressText) }
                Button { model.reloadOrStop() } label: {
                    Image(systemName: model.isLoading ? "xmark" : "arrow.clockwise")
                }
                Menu {
                    Button("Home", systemImage: "house") { model.goHome() }
                    Divider()
                    ModeMenuItems(current: model.space, onSelect: onSelectMode, onSettings: onSettings)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
            .font(.body.weight(.semibold))
            .tint(.white)
            .padding(.horizontal)
            .padding(.vertical, 10)
            // The browser's area colour: measurement ink at full strength, under the status bar too.
            .background(Track.inkBand.ignoresSafeArea(edges: [.top, .horizontal]))
            .environment(\.colorScheme, .dark) // white controls and a light status bar on the ink band

            ProgressView(value: model.progress)
                .progressViewStyle(.linear)
                .tint(Track.cote)
                .opacity(model.isLoading ? 1 : 0)
                .background(Track.inkBand.ignoresSafeArea(edges: .horizontal)) // after the opacity: the band stays when the bar hides

            if model.isRideSite, let url = URL(string: model.address) {
                RideBanner(site: RideSiteStore.shared.site ?? .suffer) { onOpenInRide(url) }
            }

            ZStack {
                // Under the home indicator (and the side insets in landscape), so no bare strip shows there.
                // The web view insets the page itself. `.container` only: the keyboard still shrinks it.
                WebViewContainer(webView: model.webView)
                    .ignoresSafeArea(.container, edges: [.bottom, .horizontal])
                if let message = model.errorMessage {
                    ContentUnavailableView {
                        Label("Can't open page", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("Try again") { model.reloadOrStop() }
                    }
                    .background(.background)
                }
            }
        }
        .onAppear { addressText = model.address }
        .onChange(of: model.address) { _, new in
            if !addressFocused { addressText = new }
        }
        .onChange(of: addressFocused) { _, focused in
            if !focused { addressText = model.address }
        }
        .alert(
            "Allow \(model.bridge.permissionRequest?.host ?? "this site") to use Bluetooth devices?",
            isPresented: Binding(get: { model.bridge.permissionRequest != nil },
                                 set: { if !$0 && model.bridge.permissionRequest != nil { model.bridge.answerPermission(.deny) } })
        ) {
            Button("Allow") { model.bridge.answerPermission(.allow) }
            Button("Allow once") { model.bridge.answerPermission(.allowOnce) }
            Button("Don't allow", role: .cancel) { model.bridge.answerPermission(.deny) }
        } message: {
            Text("The site can then ask to pair with a nearby device. You can change this in Settings.")
        }
        // While the tools drawer is up, the device chooser is presented from the drawer instead
        // (SwiftUI shows one sheet per view).
        .deviceChooserSheet(model.bridge, enabled: !showTools)
        .sheet(isPresented: $showTools) {
            if let tools = model.devTools {
                DevDrawer(model: model, tools: tools)
                .presentationDetents([.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .presentationDragIndicator(.visible)
                .deviceChooserSheet(model.bridge, enabled: true)
            }
        }
    }
}

struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// Shown when a page calls navigator.bluetooth.requestDevice().
struct DeviceChooserView: View {
    let chooser: DeviceChooser
    let onPick: (String) -> Void
    let onCancel: () -> Void

    /// PP-07: on iPhone the sheet covers the page's own pairing tips, so show them here.
    @State private var showTips = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TrackBand(title: "Pair with \(chooser.site)",
                          subtitle: "Only devices that match what \(chooser.site) asked for are listed.")
                List {
                    if chooser.entries.isEmpty {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Looking for devices…").foregroundStyle(.secondary)
                        }
                        .listRowBackground(Track.ground)
                        .listRowSeparator(.hidden)
                    }
                    ForEach(chooser.entries) { entry in
                        Button { onPick(entry.id) } label: { DeviceChooserRow(entry: entry) }
                            .buttonStyle(.plain)
                            .listRowInsets(EdgeInsets())
                            .listRowSeparator(.hidden)
                            .listRowBackground(Track.ground)
                    }

                    if showTips && chooser.entries.isEmpty {
                        Section {
                            Label {
                                Text("**Wake it.** Turn the pedals a few times, or put the strap on with damp contacts.")
                            } icon: { Image(systemName: "figure.outdoor.cycle").foregroundStyle(Track.measure) }
                            Label {
                                Text("**Free it.** Disconnect it from Zwift or the maker's app; most devices accept one connection at a time.")
                            } icon: { Image(systemName: "link.badge.plus").foregroundStyle(Track.measure) }
                        } header: {
                            Text("Can't see your device?").font(.lapBoard(.subheadline)).textCase(nil)
                        }
                        .listRowBackground(Track.lane)
                    }

                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(Track.ground)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // The côte d'azur closes the sheet and carries the key to the lines.
                LaneLegend(onBand: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.top, 14)
                    .padding(.bottom, 10)
                    .background(Track.cote.ignoresSafeArea(edges: .bottom))
            }
            .task {
                try? await Task.sleep(for: .seconds(5))
                withAnimation { showTips = true }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Track.cote, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.light, for: .navigationBar) // ink controls on côte d'azur in both appearances
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel).tint(Track.bandInk)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// One lane of the device list: kind icon, name, state word with its proof, signal as a lap-board number,
/// and the state line painted underneath.
struct DeviceChooserRow: View {
    let entry: DeviceChooser.Entry

    private var state: LaneState {
        if entry.rssi == nil { return .live }
        if entry.lastUsed { return .saved }
        if let rssi = entry.rssi, rssi < -80 { return .faint }
        return .available
    }

    private var icon: String {
        switch entry.kind {
        case .trainer: return "bicycle"
        case .heart: return "heart.fill"
        case .other: return "dot.radiowaves.left.and.right"
        }
    }

    private var stateWord: String {
        if entry.rssi == nil { return "Connected to this iPhone" }
        if entry.lastUsed { return "Last used" }
        return "Available"
    }

    private var kindWord: String {
        switch entry.kind {
        case .trainer: return "trainer"
        case .heart: return "heart rate"
        case .other: return "device"
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(state == .faint ? Color.secondary : state.color)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.displayName)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(entry.name == nil ? .secondary : .primary)
                (Text(stateWord).fontWeight(.semibold).foregroundColor(state == .faint ? .secondary : state.color)
                    + Text(" · \(kindWord)").foregroundColor(.secondary))
                    .font(.footnote)
            }
            Spacer(minLength: 8)
            if let rssi = entry.rssi {
                LapNumber(rssi: rssi)
            } else {
                LapNumber(value: "LIVE", unit: "", color: Track.sprint)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .frame(minHeight: 64)
        .background(Track.lane)
        .lane(state)
        .padding(.bottom, 8) // the arena floor between lanes
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Pairs this device")
    }
}

extension View {
    /// The pairing sheet for a page's `requestDevice()`.
    func deviceChooserSheet(_ bridge: WebBluetoothBridge, enabled: Bool) -> some View {
        sheet(item: Binding(
            get: { enabled ? bridge.chooser : nil },
            set: { if $0 == nil { bridge.cancelChooser() } }
        )) { chooser in
            DeviceChooserView(chooser: chooser,
                              onPick: { bridge.pick($0) },
                              onCancel: { bridge.cancelChooser() })
        }
    }
}
