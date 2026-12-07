import SwiftUI
import WebKit
import Observation

/// EZ BLE's three modes, picked from the ⋯ menu.
/// - Browse: everyday browsing; a site asks before it uses Bluetooth.
/// - Dev: the browser for people building BLE devices and Web Bluetooth apps, with the Scanner.
/// - Ride: suffer.online full screen.
/// Each mode keeps its own website data and its own saved Bluetooth devices.
enum Space: String, CaseIterable, Identifiable, Codable {
    case browse, dev, ride
    var id: Self { self }

    var title: String {
        switch self {
        case .browse: "Browse"
        case .dev: "Dev"
        case .ride: "Ride"
        }
    }

    var symbol: String {
        switch self {
        case .browse: "globe"
        case .dev: "wrench.and.screwdriver"
        case .ride: "bicycle"
        }
    }

    var blurb: String {
        switch self {
        case .browse: "A browser with Web Bluetooth. Sites ask before they use your Bluetooth devices."
        case .dev: "The browser plus Bluetooth tools for building devices and Web Bluetooth apps."
        case .ride: "suffer.online full screen, for indoor rides with your trainer."
        }
    }

    /// Ride keeps the default store, so suffer.online logins from before the modes existed stay.
    /// Browse and Dev get their own persistent stores (iOS 17), so testing never touches browsing.
    @MainActor var dataStore: WKWebsiteDataStore {
        switch self {
        case .ride: .default()
        case .browse: WKWebsiteDataStore(forIdentifier: UUID(uuidString: "E2B1E0C1-1CC0-4B1E-9A5E-0000000000B1")!)
        case .dev: WKWebsiteDataStore(forIdentifier: UUID(uuidString: "E2B1E0C1-1CC0-4B1E-9A5E-0000000000D1")!)
        }
    }

    /// Saved devices are kept per mode as well as per site. Ride's keep the bare origin, which is how
    /// every grant was saved before the modes existed, so riders' trainers carry over untouched.
    func scope(_ origin: String) -> String {
        self == .ride ? origin : "\(rawValue)|\(origin)"
    }
}

/// Which mode is on screen, and the web views behind each mode. A mode's web view is created the first
/// time it's shown (never at launch: see EZBLEApp) and released when you switch away, so its page
/// reloads on return. Ride is kept while a workout runs.
@MainActor @Observable
final class ModeController {
    static let defaultModeKey = "defaultMode"
    /// Pre-modes setting: true (or absent) meant "open suffer.online at launch".
    static let legacyLaunchKey = "openAppModeAtLaunch"

    /// nil until the first-launch chooser is answered.
    private(set) var current: Space?
    private(set) var browse: BrowserModel?
    private(set) var dev: BrowserModel?
    private(set) var ride: AppModeModel?

    init() {
        current = Self.launchMode()
    }

    /// `-startMode browse|dev|ride` (tests), else the saved default, else what this install did before
    /// the modes existed. A brand-new install gets nil: the chooser.
    static func launchMode() -> Space? {
        let defaults = UserDefaults.standard
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-firstLaunch") { return nil } // UI tests: the chooser
        #endif
        if let forced = defaults.string(forKey: "startMode").flatMap(Space.init(rawValue:)) { return forced }
        if let saved = defaults.string(forKey: defaultModeKey).flatMap(Space.init(rawValue:)) { return saved }
        let existingInstall = defaults.object(forKey: legacyLaunchKey) != nil
            || defaults.object(forKey: "lastURL") != nil
            || defaults.data(forKey: "ezble.deviceGrants.v1") != nil
        guard existingInstall else { return nil }
        let rideAtLaunch = defaults.object(forKey: legacyLaunchKey) == nil || defaults.bool(forKey: legacyLaunchKey)
        let mode: Space = rideAtLaunch ? .ride : .browse
        defaults.set(mode.rawValue, forKey: defaultModeKey)
        return mode
    }

    var defaultMode: Space {
        get { UserDefaults.standard.string(forKey: Self.defaultModeKey).flatMap(Space.init(rawValue:)) ?? .browse }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: Self.defaultModeKey) }
    }

    /// The first-launch chooser: the pick becomes the default too (changeable in Settings).
    func choose(_ space: Space) {
        #if DEBUG
        let testing = ProcessInfo.processInfo.arguments.contains("-firstLaunch")
        #else
        let testing = false
        #endif
        if !testing { defaultMode = space } // a UI test's pick never changes the phone's real default
        show(space)
    }

    /// Switches mode. `url` opens a specific suffer.online page in Ride ("Open in Ride").
    func show(_ space: Space, url: URL? = nil) {
        if let leaving = current, leaving != space { release(leaving) }
        current = space
        switch space {
        case .browse: if browse == nil { browse = BrowserModel(space: .browse) }
        case .dev: if dev == nil { dev = BrowserModel(space: .dev) }
        case .ride:
            if ride == nil { ride = AppModeModel() }
            ride?.start(at: url)
            ride?.focus()
        }
    }

    /// Creates the current mode's web view once the scene exists.
    func activate() {
        if let current { show(current) }
    }

    var currentBridge: WebBluetoothBridge? {
        switch current {
        case .browse: browse?.bridge
        case .dev: dev?.bridge
        case .ride: ride?.bridge
        case nil: nil
        }
    }

    /// Every live bridge, for the background rules (RUN-05).
    var bridges: [WebBluetoothBridge] { [browse?.bridge, dev?.bridge, ride?.bridge].compactMap { $0 } }

    var rideWorkoutActive: Bool { ride.map { $0.bridge.wakeLocks > 0 || $0.bridge.workoutRecentlyActive } ?? false }

    /// The page goes away: its devices are disconnected and its web view freed. Ride stays during a workout.
    private func release(_ space: Space) {
        switch space {
        case .browse:
            browse?.bridge.pageWillChange()
            browse = nil
        case .dev:
            dev?.bridge.pageWillChange()
            dev = nil
        case .ride:
            guard !rideWorkoutActive else { return }
            ride?.bridge.pageWillChange()
            ride = nil
        }
    }
}

/// Browse asks before a site uses Bluetooth. "Allow" and "Don't allow" are remembered per site;
/// "Allow once" lasts until the page is left or reloaded (kept by the page's bridge).
@MainActor @Observable
final class SitePermissions {
    static let shared = SitePermissions()
    private static let key = "ezble.sitePermissions.v1"

    enum Decision: String, Codable { case allow, deny }

    private(set) var decisions: [String: Decision] = {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode([String: Decision].self, from: data) else { return [:] }
        return saved
    }() {
        didSet {
            if let data = try? JSONEncoder().encode(decisions) { UserDefaults.standard.set(data, forKey: Self.key) }
        }
    }

    func decision(for origin: String) -> Decision? { decisions[origin] }
    /// Anything but "Allow" also removes the site's saved devices (security audit H2), so Reset and
    /// "Don't allow" really end its access.
    func set(_ decision: Decision?, for origin: String) {
        decisions[origin] = decision
        guard decision != .allow else { return }
        let scoped = Space.browse.scope(origin)
        GrantRegistry.shared.grants = GrantRegistry.shared.grants.filter { $0.value.origin != scoped }
    }
}

/// What a page in Browse is waiting for: the rider's answer about Bluetooth for its site.
struct PermissionRequest: Identifiable {
    enum Answer { case allow, allowOnce, deny }
    let id = UUID()
    let origin: String
    var host: String { URL(string: origin)?.host ?? origin }
}

// MARK: - Views

/// The Mode section of every ⋯ menu: the three modes, the current one ticked, and Settings.
struct ModeMenuItems: View {
    let current: Space?
    let onSelect: (Space) -> Void
    let onSettings: () -> Void

    var body: some View {
        Section("Mode") {
            ForEach(Space.allCases) { space in
                Button { onSelect(space) } label: {
                    if space == current {
                        Label(space.title, systemImage: "checkmark")
                    } else {
                        Label(space.title, systemImage: space.symbol)
                    }
                }
            }
        }
        Button("Settings", systemImage: "gearshape", action: onSettings)
    }
}

/// First launch of a new install: pick how to use EZ BLE.
struct ModeChooserView: View {
    let onPick: (Space) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("EZ BLE")
                    .font(.lapBoard(.largeTitle))
                Text("How do you want to use it?")
                    .font(.title3.weight(.semibold))
            }
            .foregroundStyle(Track.bandInk)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 28)
            .padding(.bottom, 20)
            .background(Track.cote.ignoresSafeArea(edges: .top))

            ScrollView {
                VStack(spacing: 12) {
                    ForEach(Space.allCases) { space in
                        Button { onPick(space) } label: {
                            HStack(alignment: .top, spacing: 14) {
                                Image(systemName: space.symbol)
                                    .font(.title2.weight(.semibold))
                                    .frame(width: 32)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(space.title).font(.lapBoard(.title3))
                                    Text(space.blurb)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.forward")
                                    .font(.footnote.weight(.bold))
                                    .foregroundStyle(.tertiary)
                                    .padding(.top, 6)
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Track.lane)
                            .overlay(alignment: .bottom) { Rectangle().fill(Track.measure).frame(height: Track.faintLineWeight) }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(space.blurb)
                    }
                    Text("Switch any time from the ⋯ menu. Change where EZ BLE opens in Settings.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 8)
                }
                .padding(20)
            }
        }
        .background(Track.ground.ignoresSafeArea())
    }
}

/// Settings: where EZ BLE opens, the sites allowed to use Bluetooth in Browse, Ride's options.
struct SettingsView: View {
    let modes: ModeController
    let onDone: () -> Void
    @AppStorage(RidePiP.enabledKey) private var ridePiP = true
    @State private var openIn: Space = .browse
    private var permissions: SitePermissions { .shared }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Open in", selection: $openIn) {
                        ForEach(Space.allCases) { Text($0.title).tag($0) }
                    }
                } footer: {
                    Text("The mode EZ BLE shows when it starts.")
                }

                Section {
                    let sites = permissions.decisions.sorted { $0.key < $1.key }
                    if sites.isEmpty {
                        Text("No sites yet. A site asks the first time it wants a Bluetooth device.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(sites, id: \.key) { origin, decision in
                        Picker(URL(string: origin)?.host ?? origin, selection: Binding(
                            get: { decision },
                            set: { permissions.set($0, for: origin) }
                        )) {
                            Text("Allow").tag(SitePermissions.Decision.allow)
                            Text("Don't allow").tag(SitePermissions.Decision.deny)
                        }
                        .swipeActions {
                            Button("Reset", role: .destructive) { permissions.set(nil, for: origin) }
                        }
                    }
                } header: {
                    Text("Bluetooth in Browse")
                } footer: {
                    Text("Swipe a site to reset it, so it asks again. Dev and Ride don't ask.")
                }

                Section("Ride") {
                    Toggle("Ride picture-in-picture", isOn: $ridePiP)
                }

                Section {
                    LabeledContent("Version", value: WebBluetoothBridge.appVersion)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: onDone) }
            }
        }
        .onAppear { openIn = modes.defaultMode }
        .onChange(of: openIn) { _, new in modes.defaultMode = new }
    }
}

/// A banner over Browse or Dev while the page is suffer.online: Ride is the place to ride it.
struct RideBanner: View {
    let onOpen: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "bicycle")
            Text("Riding? suffer.online works best in Ride mode.")
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Open in Ride", action: onOpen)
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .tint(Track.bandInk)
        }
        .foregroundStyle(Track.bandInk)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Track.cote)
    }
}
