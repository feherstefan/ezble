import SwiftUI
import UIKit
import WebKit
import AuthenticationServices
import Observation

// MARK: - Link routing (WEB-07, RUN-03)

/// Where a link from Ride's website goes. The app-mode web view only leaves that site to sign in.
enum LinkRoute: Equatable {
    case stay
    /// suffer.online/faq, /privacy, /terms: a sheet with a second web view.
    case legal(URL)
    /// Google or Strava OAuth (WEB-05, WEB-06).
    case signIn(URL, SignIn.Provider)
    /// Another site opened in place by a website the rider picked: most often its login page, whose
    /// provider EZ BLE can't know. Shown with a bar to get back, and without Bluetooth.
    case offSite(URL)
    /// Strava, Instagram: their app through a universal link, else a Safari sheet.
    case otherApp(URL)
    case safari(URL)
    /// App Store and non-web schemes (mailto:, tel:).
    case system(URL)
}

enum LinkRouter {
    static let legalPaths = ["/faq", "/privacy", "/terms"]

    /// `workout`: during a workout nothing may take the rider out of the app, so everything web is a sheet.
    /// `linkActivated`: the rider tapped a link or it opens a new window, as opposed to the page navigating itself.
    /// `newWindow`: target=_blank or window.open.
    static func route(_ url: URL, site: RideSite, workout: Bool, linkActivated: Bool, newWindow: Bool = false) -> LinkRoute {
        guard let scheme = url.scheme?.lowercased() else { return .stay }
        guard scheme == "http" || scheme == "https" else { return .system(url) }
        if site.contains(url) {
            return site.isSuffer && linkActivated && isLegal(url) ? .legal(url) : .stay
        }
        if let provider = SignIn.provider(for: url) { return .signIn(url, provider) }
        let host = url.host?.lowercased() ?? ""
        if host == "apps.apple.com" || host == "itunes.apple.com" { return workout ? .safari(url) : .system(url) }
        if !workout && (host == "strava.com" || host.hasSuffix(".strava.com") || host == "instagram.com" || host.hasSuffix(".instagram.com")) {
            return .otherApp(url)
        }
        if !site.isSuffer && !workout && !newWindow { return .offSite(url) }
        return .safari(url)
    }

    static func isLegal(_ url: URL) -> Bool {
        legalPaths.contains { url.path == $0 || url.path.hasPrefix($0 + "/") }
    }
}

// MARK: - Sign-in (WEB-05, WEB-06, WEB-09)

enum SignIn {
    enum Provider: String { case google = "Google", strava = "Strava" }

    static func provider(for url: URL) -> Provider? {
        guard let host = url.host?.lowercased() else { return nil }
        if host == "accounts.google.com" && url.path.hasPrefix("/o/oauth2") { return .google }
        if (host == "www.strava.com" || host == "strava.com") && url.path.hasPrefix("/oauth/") { return .strava }
        return nil
    }

    /// https callbacks to suffer.online need the paid developer account, the
    /// `webcredentials:suffer.online` associated domain, and EZ BLE listed in suffer.online's AASA file.
    /// Until then (`EZBLEHTTPSCallbacks` = NO in EZBLE-Info.plist) sign-in runs inside the app-mode web view.
    static var httpsCallbacksReady: Bool {
        Bundle.main.object(forInfoDictionaryKey: "EZBLEHTTPSCallbacks") as? Bool ?? false
    }

    /// What suffer.online expects back when sign-in is cancelled: its own state plus access_denied,
    /// so the page shows its message and unlocks the button.
    static func cancelURL(for authorizeURL: URL?) -> URL {
        var components = URLComponents(url: AppMode.sufferHome, resolvingAgainstBaseURL: false)!
        let state = authorizeURL.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems }?
            .first { $0.name == "state" }?.value
        components.queryItems = (state.map { [URLQueryItem(name: "state", value: $0)] } ?? [])
            + [URLQueryItem(name: "error", value: "access_denied")]
        return components.url ?? AppMode.sufferHome
    }

    /// WEB-09: an OAuth return URL (code + state) must never be loaded twice.
    static func isOAuthReturn(_ url: URL) -> Bool {
        let names = Set(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.map(\.name) ?? [])
        return names.contains("code") || names.contains("state")
    }
}

// MARK: - Sharing and downloads (WEB-08)

/// A navigator.share() call from the page, with its files written to a temporary folder.
struct ShareRequest {
    var files: [URL] = []
    var text: String?
    var url: URL?

    init(_ body: [String: Any]) throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("Share/\(UUID().uuidString)", isDirectory: true)
        let list = body["files"] as? [[String: Any]] ?? []
        if !list.isEmpty { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        for file in list {
            guard let base64 = file["data"] as? String, let data = Data(base64Encoded: base64) else {
                throw WebBluetoothError.type("Couldn't read a shared file.")
            }
            let name = (file["name"] as? String).map { ($0 as NSString).lastPathComponent } ?? "file"
            let destination = folder.appendingPathComponent(name.isEmpty ? "file" : name)
            try data.write(to: destination)
            files.append(destination)
        }
        text = [body["title"] as? String, body["text"] as? String].compactMap { $0 }.joined(separator: "\n").nilIfEmpty
        url = (body["url"] as? String).flatMap(URL.init(string:))
    }

    var items: [Any] { files as [Any] + [text as Any?, url as Any?].compactMap { $0 } }

    /// The temporary folder this share wrote, once the sheet is done with it.
    func removeFiles() {
        guard let folder = files.first?.deletingLastPathComponent() else { return }
        try? FileManager.default.removeItem(at: folder)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

@MainActor
enum ShareSheet {
    /// Presents the system share sheet over everything; true when the rider completed an action.
    static func present(_ items: [Any], from view: UIView) async -> Bool {
        guard !items.isEmpty, var presenter = view.window?.rootViewController else { return false }
        while let presented = presenter.presentedViewController { presenter = presented }
        return await withCheckedContinuation { continuation in
            let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
            if let popover = controller.popoverPresentationController {
                popover.sourceView = view
                popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
                popover.permittedArrowDirections = []
            }
            var finished = false
            controller.completionWithItemsHandler = { _, completed, _, _ in
                guard !finished else { return }
                finished = true
                continuation.resume(returning: completed)
            }
            presenter.present(controller, animated: true)
        }
    }
}

/// `<a download>` and other downloads: saved to a temporary file with the suggested name,
/// then offered through the share sheet (Save to Files, AirDrop, Strava…). The page never
/// navigates to the blob: URL.
@MainActor
final class DownloadHandler: NSObject, WKDownloadDelegate {
    weak var view: UIView?
    private var destinations: [ObjectIdentifier: URL] = [:]

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String) async -> URL? {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("Downloads/\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = (suggestedFilename as NSString).lastPathComponent
        let destination = folder.appendingPathComponent(name.isEmpty ? "download" : name)
        destinations[ObjectIdentifier(download)] = destination
        WebBluetoothBridge.log("download → \(destination.lastPathComponent)")
        return destination
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let file = destinations.removeValue(forKey: ObjectIdentifier(download)), let view else { return }
        Task { _ = await ShareSheet.present([file], from: view) }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        destinations[ObjectIdentifier(download)] = nil
        WebBluetoothBridge.log("download failed: \(error.localizedDescription)")
    }
}

// MARK: - FAQ / Privacy / Terms sheet (WEB-07)

/// A second web view on the same data store (so the theme and settings match), without the
/// Bluetooth shim. A link back into the app closes the sheet instead of starting a second app.
@MainActor @Observable
final class LegalPageModel: NSObject, WKNavigationDelegate {
    @ObservationIgnored let webView: WKWebView
    @ObservationIgnored private let onClose: () -> Void
    private(set) var title = ""

    init(url: URL, onClose: @escaping () -> Void) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.applicationNameForUserAgent = "Mobile/15E148 \(WebBluetoothBridge.userAgentToken)"
        webView = WKWebView(frame: .zero, configuration: config)
        self.onClose = onClose
        super.init()
        webView.navigationDelegate = self
        webView.allowsLinkPreview = false
        webView.load(URLRequest(url: url))
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url else { return .allow }
        if AppMode.isSuffer(url) && !LinkRouter.isLegal(url) {
            onClose()
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        title = webView.title ?? ""
    }
}

struct LegalSheet: View {
    @State private var model: LegalPageModel
    let onClose: () -> Void

    init(url: URL, onClose: @escaping () -> Void) {
        self.onClose = onClose
        _model = State(initialValue: LegalPageModel(url: url, onClose: onClose))
    }

    var body: some View {
        NavigationStack {
            WebViewContainer(webView: model.webView)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(model.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", action: onClose)
                    }
                }
        }
    }
}
