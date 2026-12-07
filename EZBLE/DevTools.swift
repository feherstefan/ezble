import SwiftUI
import WebKit
import Observation

/// Dev mode's tools for the page on screen: a Web Bluetooth inspector, the page's console and network
/// requests, and the site's Bluetooth devices and data. Recorded only in Dev, per page, in memory.
@MainActor @Observable
final class DevTools {
    enum Level { case info, warning, error }

    struct Entry: Identifiable {
        let id = UUID()
        let time: Date
        let level: Level
        /// Short label in the left column: "call", "notify", "native", "log", "GET"…
        let tag: String
        let title: String
        let detail: String
        let ms: Int?
    }

    enum Tab: String, CaseIterable, Identifiable {
        case bluetooth = "Inspector", scanner = "Scanner", virtual = "Virtual", console = "Console", network = "Network", site = "Site"
        var id: Self { self }

        var symbol: String {
            switch self {
            case .bluetooth: "waveform.path.ecg"
            case .scanner: "dot.radiowaves.left.and.right"
            case .virtual: "cpu"
            case .console: "terminal"
            case .network: "network"
            case .site: "globe"
            }
        }
    }

    static let limit = 2000

    private(set) var bluetooth: [Entry] = []
    private(set) var console: [Entry] = []
    private(set) var network: [Entry] = []
    private(set) var pageStarted = Date()

    @ObservationIgnored weak var webView: WKWebView?

    func entries(_ tab: Tab) -> [Entry] {
        switch tab {
        case .bluetooth: bluetooth
        case .console: console
        case .network: network
        case .scanner, .virtual, .site: []
        }
    }

    func add(_ tab: Tab, _ level: Level = .info, tag: String, title: String, detail: String = "", ms: Int? = nil) {
        let entry = Entry(time: Date(), level: level, tag: tag, title: title, detail: detail, ms: ms)
        switch tab {
        case .bluetooth: append(&bluetooth, entry)
        case .console: append(&console, entry)
        case .network: append(&network, entry)
        case .scanner, .virtual, .site: break
        }
    }

    private func append(_ list: inout [Entry], _ entry: Entry) {
        list.append(entry)
        if list.count > Self.limit { list.removeFirst(list.count - Self.limit) }
    }

    func clear(_ tab: Tab) {
        switch tab {
        case .bluetooth: bluetooth = []
        case .console: console = []
        case .network: network = []
        case .scanner, .virtual, .site: break
        }
    }

    /// A new page: the Console and Network tabs start over; Bluetooth keeps its history, marked.
    func pageChanged(to url: URL?) {
        pageStarted = Date()
        console = []
        network = []
        add(.bluetooth, tag: "page", title: url?.absoluteString ?? "New page")
    }

    func seconds(_ entry: Entry) -> String {
        String(format: "%.3f", entry.time.timeIntervalSince(pageStarted))
    }

    /// Plain text for the share sheet: time since the page loaded, tag, title, detail, duration.
    func export(_ tab: Tab) -> String {
        let header = "EZ BLE \(tab.rawValue) log · \(webView?.url?.absoluteString ?? "") · \(Date().formatted(.iso8601))\n"
        return header + entries(tab).map { entry in
            var line = "\(seconds(entry))\t\(entry.tag)\t\(entry.title)"
            if !entry.detail.isEmpty { line += "\t\(entry.detail)" }
            if let ms = entry.ms { line += "\t\(ms) ms" }
            return line
        }.joined(separator: "\n")
    }

    /// The console's command line: runs JavaScript in the page and logs the result.
    func run(_ code: String) {
        guard let webView, !code.isEmpty else { return }
        add(.console, tag: "›", title: code)
        // Global scope (indirect eval), and promises are awaited, as in a desktop console.
        webView.callAsyncJavaScript("return await (0, eval)(code)", arguments: ["code": code], in: nil, in: .page) { [weak self] result in
            MainActor.assumeIsolated {
                switch result {
                case .success(let value): self?.add(.console, tag: "←", title: Self.describe(value))
                case .failure(let error): self?.add(.console, .error, tag: "←", title: error.localizedDescription)
                }
            }
        }
    }

    nonisolated static func describe(_ value: Any?) -> String {
        guard let value else { return "undefined" }
        if let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys]),
           let text = String(data: data, encoding: .utf8) { return text }
        return String(describing: value)
    }

    static func hex(_ data: Data, limit: Int = 64) -> String {
        let bytes = data.prefix(limit).map { String(format: "%02x", $0) }.joined(separator: " ")
        return data.count > limit ? bytes + " … (\(data.count) bytes)" : bytes
    }
}

// MARK: - Console and network capture

/// Injected into Dev pages only: forwards console output, uncaught errors and fetch/XHR requests.
enum DevConsoleScript {
    static let handlerName = "ezbleDev"

    static let source = #"""
(function () {
  if (window.__ezbleDevConsole) return;
  window.__ezbleDevConsole = true;
  function post(m) { try { window.webkit.messageHandlers.ezbleDev.postMessage(m); } catch (e) {} }
  function text(args) {
    return Array.prototype.map.call(args, function (a) {
      if (a instanceof Error) return a.name + ': ' + a.message;
      if (typeof a === 'object' && a !== null) { try { return JSON.stringify(a); } catch (e) { return String(a); } }
      return String(a);
    }).join(' ').slice(0, 4000);
  }
  ['log', 'info', 'warn', 'error', 'debug'].forEach(function (level) {
    var original = console[level];
    console[level] = function () {
      post({ t: 'console', level: level, text: text(arguments) });
      return original.apply(console, arguments);
    };
  });
  window.addEventListener('error', function (e) {
    post({ t: 'console', level: 'error', text: 'Uncaught ' + String(e.message) + (e.filename ? ' @ ' + e.filename + ':' + e.lineno : '') });
  });
  window.addEventListener('unhandledrejection', function (e) {
    var r = e.reason;
    post({ t: 'console', level: 'error', text: 'Unhandled rejection: ' + (r && r.name ? r.name + ': ' + r.message : String(r)) });
  });
  var originalFetch = window.fetch;
  if (originalFetch) {
    window.fetch = function (input, init) {
      var start = performance.now();
      var method = (init && init.method) || (input && input.method) || 'GET';
      var url = typeof input === 'string' ? input : (input && input.url) || String(input);
      return originalFetch.apply(this, arguments).then(function (response) {
        post({ t: 'net', kind: 'fetch', method: method, url: url, status: response.status, ms: Math.round(performance.now() - start) });
        return response;
      }, function (error) {
        post({ t: 'net', kind: 'fetch', method: method, url: url, status: 0, error: String(error), ms: Math.round(performance.now() - start) });
        throw error;
      });
    };
  }
  var open = XMLHttpRequest.prototype.open, send = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.open = function (method, url) { this.__ezble = { method: method, url: String(url) }; return open.apply(this, arguments); };
  XMLHttpRequest.prototype.send = function () {
    var info = this.__ezble, start = performance.now(), xhr = this;
    if (info) this.addEventListener('loadend', function () {
      post({ t: 'net', kind: 'xhr', method: info.method, url: info.url, status: xhr.status, ms: Math.round(performance.now() - start) });
    });
    return send.apply(this, arguments);
  };
})();
"""#
}

/// Receives the console script's messages, from the page's main frame only.
final class DevConsoleHandler: NSObject, WKScriptMessageHandler {
    weak var tools: DevTools?
    init(tools: DevTools) { self.tools = tools }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any] else { return }
        MainActor.assumeIsolated {
            guard let tools else { return }
            switch body["t"] as? String {
            case "console":
                let level = body["level"] as? String ?? "log"
                tools.add(.console, level == "error" ? .error : level == "warn" ? .warning : .info,
                          tag: level, title: body["text"] as? String ?? "")
            case "net":
                let status = body["status"] as? Int ?? 0
                let failed = status == 0 || status >= 400
                tools.add(.network, failed ? .error : .info,
                          tag: (body["method"] as? String ?? "GET").uppercased(),
                          title: body["url"] as? String ?? "",
                          detail: [status == 0 ? "failed" : "\(status)", body["kind"] as? String, body["error"] as? String]
                              .compactMap { $0 }.joined(separator: " · "),
                          ms: body["ms"] as? Int)
            default:
                break
            }
        }
    }
}

// MARK: - The drawer

/// Dev's tools drawer: opens at half height over the page, which stays usable, or full height.
struct DevDrawer: View {
    let model: BrowserModel
    let tools: DevTools
    @State private var tab: DevTools.Tab = .bluetooth
    @State private var filter = ""
    @State private var command = ""
    @FocusState private var commandFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                if tab == .site {
                    DevSiteTab(model: model)
                } else if tab == .scanner {
                    ScanView()
                } else if tab == .virtual {
                    VirtualDevicesTab()
                } else {
                    DevLogList(tools: tools, tab: tab, filter: filter)
                    if tab == .console { commandLine } else { filterField }
                }
            }
            .frame(maxHeight: .infinity)
            .background(Track.ground)
        }
    }

    private var header: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("Dev tools")
                    .font(.lapBoard(.headline))
                Spacer()
                if tab == .bluetooth || tab == .console || tab == .network {
                    ShareLink(item: tools.export(tab)) { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("Export the \(tab.rawValue) log")
                    Button("Clear", systemImage: "trash") { tools.clear(tab) }
                        .labelStyle(.iconOnly)
                        .accessibilityLabel("Clear the \(tab.rawValue) log")
                }
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(Track.bandInk)
            .tint(Track.bandInk)
            .padding(.horizontal)
            .padding(.top, 18)
            .padding(.bottom, 10)

            // Six tools, all visible: equal tabs with an icon over a short label.
            HStack(spacing: 4) {
                ForEach(DevTools.Tab.allCases) { item in
                    Button { tab = item } label: {
                        VStack(spacing: 3) {
                            Image(systemName: item.symbol).font(.body.weight(.semibold))
                            Text(item.rawValue).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(tab == item ? Color.white : Track.bandInk.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Track.bandInk)
                    .accessibilityLabel(item.rawValue)
                    .accessibilityAddTraits(tab == item ? .isSelected : [])
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        .background(Track.cote)
        .environment(\.colorScheme, .light)
    }

    private var filterField: some View {
        TextField("Filter", text: $filter)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Track.lane)
            .overlay(alignment: .top) { Rectangle().fill(Track.measure.opacity(0.3)).frame(height: Track.faintLineWeight) }
    }

    private var commandLine: some View {
        HStack(spacing: 8) {
            Text("›").font(.body.monospaced().weight(.bold))
            TextField("Run JavaScript in the page", text: $command)
                .font(.callout.monospaced())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .focused($commandFocused)
                .onSubmit {
                    tools.run(command)
                    command = ""
                }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(Track.lane)
        .overlay(alignment: .top) { Rectangle().fill(Track.measure.opacity(0.3)).frame(height: Track.faintLineWeight) }
    }
}

/// One tab's entries, newest at the bottom, following new entries while scrolled to the end.
struct DevLogList: View {
    let tools: DevTools
    let tab: DevTools.Tab
    let filter: String

    private var rows: [DevTools.Entry] {
        let all = tools.entries(tab)
        guard !filter.isEmpty else { return all }
        return all.filter { "\($0.tag) \($0.title) \($0.detail)".localizedCaseInsensitiveContains(filter) }
    }

    var body: some View {
        let rows = rows
        ScrollViewReader { proxy in
            List(rows) { entry in
                DevLogRow(entry: entry, seconds: tools.seconds(entry))
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                    .listRowBackground(Track.lane)
                    .id(entry.id)
            }
            .listStyle(.plain)
            .overlay {
                if rows.isEmpty {
                    ContentUnavailableView(emptyTitle, systemImage: emptySymbol, description: Text(emptyHint))
                }
            }
            // Opens on the newest entry and follows new ones.
            .onAppear { if let last = rows.last?.id { proxy.scrollTo(last, anchor: .bottom) } }
            .onChange(of: rows.last?.id) { _, last in
                if let last { proxy.scrollTo(last, anchor: .bottom) }
            }
        }
    }

    private var emptyTitle: String {
        filter.isEmpty ? "Nothing yet" : "No matches"
    }

    private var emptySymbol: String {
        switch tab {
        case .bluetooth: "dot.radiowaves.left.and.right"
        case .console: "terminal"
        case .network: "network"
        case .scanner: "dot.radiowaves.left.and.right"
        case .virtual: "cpu"
        case .site: "globe"
        }
    }

    private var emptyHint: String {
        switch tab {
        case .bluetooth: "Every Web Bluetooth call the page makes shows here, with bytes and timings."
        case .console: "The page's console messages and errors show here. Run JavaScript below."
        case .network: "The page's fetch and XHR requests show here."
        case .scanner, .virtual, .site: ""
        }
    }
}

struct DevLogRow: View {
    let entry: DevTools.Entry
    let seconds: String

    private var color: Color {
        switch entry.level {
        case .error: Track.sprint
        case .warning: .orange
        case .info: Track.measure
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: seconds)
                    .foregroundStyle(.secondary)
                Text(entry.tag)
                    .fontWeight(.bold)
                    .foregroundStyle(entry.level == .info ? Track.stayer : color)
                Spacer(minLength: 0)
                if let ms = entry.ms {
                    Text(verbatim: "\(ms) ms").foregroundStyle(.secondary) // no locale grouping: 2004 ms, not 2.004
                }
            }
            .font(.caption.monospaced())
            Text(entry.title)
                .font(.callout.monospaced())
                .foregroundStyle(color)
                .lineLimit(4)
            if !entry.detail.isEmpty {
                Text(entry.detail)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        }
        .textSelection(.enabled)
        .accessibilityElement(children: .combine)
    }
}

/// The page's site: its Bluetooth devices in Dev, its data, its user agent, how to inspect it.
struct DevSiteTab: View {
    let model: BrowserModel
    @State private var userAgent = ""
    @State private var cleared = false

    private var url: URL? { URL(string: model.address) }

    var body: some View {
        List {
            Section("Page") {
                LabeledContent("Address") { Text(model.address).textSelection(.enabled).lineLimit(3) }
                LabeledContent("User agent") { Text(userAgent).font(.caption.monospaced()).textSelection(.enabled) }
            }
            Section {
                let devices = model.bridge.savedDevices()
                if devices.isEmpty {
                    Text("None yet. Devices the page pairs with in Dev show here.").foregroundStyle(.secondary)
                }
                ForEach(devices, id: \.id) { grant in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(grant.name ?? "Unnamed device")
                            Text("\(grant.services.count) service\(grant.services.count == 1 ? "" : "s") allowed")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Forget", role: .destructive) { model.bridge.forgetDevice(grant.id) }
                            .buttonStyle(.borderless)
                    }
                }
            } header: {
                Text("Saved Bluetooth devices")
            } footer: {
                Text("Forgetting a device makes the page ask for it again with requestDevice().")
            }
            Section {
                Button(cleared ? "Cleared" : "Clear this site's data and reload", role: .destructive) {
                    Task { await clearSiteData() }
                }
                .disabled(cleared || url?.host == nil)
            } footer: {
                Text("Cookies, storage and cache for \(url?.host ?? "this site") in Dev only. Browse and Ride keep theirs.")
            }
            Section("Web Inspector") {
                Text("Connect the iPhone to a Mac, then in Safari choose Develop › this iPhone › this page.")
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: model.address) {
            userAgent = (try? await model.webView.evaluateJavaScript("navigator.userAgent") as? String) ?? ""
            cleared = false
        }
    }

    private func clearSiteData() async {
        guard let host = url?.host else { return }
        let store = model.webView.configuration.websiteDataStore
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        let records = await store.dataRecords(ofTypes: types)
        let matching = records.filter { host == $0.displayName || host.hasSuffix("." + $0.displayName) }
        await store.removeData(ofTypes: types, for: matching)
        cleared = true
        model.webView.reload()
    }
}
