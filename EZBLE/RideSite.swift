import SwiftUI
import Observation

/// The website Ride opens full screen, picked by the rider. Choosing it is also the consent for that
/// site (and its subdomains) to use Bluetooth in Ride without asking; pages elsewhere get none.
struct RideSite: Equatable {
    let home: URL

    /// The site EZ BLE was built alongside: suggested, never preselected.
    static let suffer = RideSite(home: AppMode.sufferHome)

    var isSuffer: Bool { self == .suffer }

    /// "suffer.online", with the port only when it isn't the usual one.
    var name: String { Self.bareHost(home) + (home.port.map { ":\($0)" } ?? "") }

    private init(home: URL) { self.home = home }

    /// A typed or saved address. https only, as the bridge refuses Bluetooth to anything else;
    /// plain http is kept for a server on this device (localhost), which the bridge allows.
    init?(_ text: String) {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, !input.contains(where: \.isWhitespace),
              var parts = URLComponents(string: input.contains("://") ? input : "https://" + input),
              let scheme = parts.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = parts.host?.lowercased(), !host.isEmpty else { return nil }
        let local = Self.isLocal(host)
        guard local || (host.contains(".") && !host.hasPrefix(".") && !host.hasSuffix(".")) else { return nil }
        parts.scheme = local ? scheme : "https"
        parts.host = host
        parts.user = nil
        parts.password = nil
        parts.fragment = parts.fragment?.isEmpty == true ? nil : parts.fragment
        if parts.port == (parts.scheme == "https" ? 443 : 80) { parts.port = nil }
        if parts.path.isEmpty { parts.path = "/" }
        guard let url = parts.url else { return nil }
        // suffer.online always starts at its root, never at a saved OAuth return URL (WEB-01, WEB-09).
        home = AppMode.isSuffer(url) ? AppMode.sufferHome : url
    }

    /// Whether a page belongs to this site: the same host with or without "www.", or a subdomain of it.
    func contains(_ url: URL) -> Bool {
        if isSuffer { return AppMode.isSuffer(url) }
        guard url.scheme?.lowercased() == home.scheme, Self.port(url) == Self.port(home) else { return false }
        let host = Self.bareHost(url), own = Self.bareHost(home)
        return !host.isEmpty && (host == own || host.hasSuffix("." + own))
    }

    private static func isLocal(_ host: String) -> Bool { host == "localhost" || host == "127.0.0.1" }

    private static func port(_ url: URL) -> Int { url.port ?? (url.scheme?.lowercased() == "http" ? 80 : 443) }

    private static func bareHost(_ url: URL) -> String {
        let host = url.host?.lowercased() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// The rider's pick, kept across launches. nil until Ride is opened for the first time.
@MainActor @Observable
final class RideSiteStore {
    static let shared = RideSiteStore()
    static let key = "rideSite"
    private static let checkedKey = "rideSiteChecked"

    var site: RideSite? {
        didSet {
            guard !Self.testing else { return } // a UI test's pick never changes the phone's real one
            UserDefaults.standard.set(site?.home.absoluteString, forKey: Self.key)
        }
    }

    /// UI tests: `-rideSite <url>` opens Ride there; `-noRideSite` and `-firstLaunch` start without a site.
    private static var testing: Bool {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        return ["-rideSite", "-noRideSite", "-firstLaunch"].contains(where: arguments.contains)
        #else
        return false
        #endif
    }

    private init() {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-noRideSite") || arguments.contains("-firstLaunch") { return }
        #endif
        site = UserDefaults.standard.string(forKey: Self.key).flatMap { RideSite($0) }
    }

    /// Once, on the first start with this setting: someone who already rides suffer.online here (Ride is
    /// their default mode, or they paired a device on it) keeps it and isn't asked.
    func keepExistingRider() {
        let defaults = UserDefaults.standard
        guard !Self.testing, !defaults.bool(forKey: Self.checkedKey) else { return }
        defaults.set(true, forKey: Self.checkedKey)
        guard site == nil else { return }
        let ridesByDefault = defaults.string(forKey: ModeController.defaultModeKey) == Space.ride.rawValue
        let paired = GrantRegistry.shared.grants.values.contains { grant in
            URL(string: grant.origin).map(AppMode.isSuffer) ?? false
        }
        if ridesByDefault || paired { site = .suffer }
    }
}

// MARK: - Views

/// Type a website for Ride, or take the suggestion. Used on Ride's first screen and in Settings.
struct RideSiteForm: View {
    let current: RideSite?
    let onPick: (RideSite) -> Void

    @State private var text = ""
    /// The address that was refused: its message goes away as soon as the text differs.
    @State private var rejected: String?
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Website address").font(.lapBoard(.subheadline))
                TextField("example.com", text: $text)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 50)
                    .background(Track.lane)
                    .overlay(alignment: .bottom) { Rectangle().fill(Track.measure).frame(height: Track.faintLineWeight) }
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .focused($focused)
                    .onSubmit(submit)
                    .accessibilityLabel("Website address")
                if rejected == text {
                    Label("Enter a website address, like example.com.", systemImage: "exclamationmark.triangle.fill")
                        .symbolRenderingMode(.multicolor)
                        .font(.footnote)
                }
                Button(action: submit) {
                    Text("Use this website")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.borderedProminent)
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)

                Text("Suggestion").font(.lapBoard(.subheadline)).padding(.top, 16)
                Button { onPick(.suffer) } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "bicycle")
                            .font(.title2.weight(.semibold))
                            .frame(width: 32)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(RideSite.suffer.name).font(.body.weight(.semibold))
                            Text("Indoor-cycling workouts with a smart trainer.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: current == .suffer ? "checkmark" : "chevron.forward")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(16)
                    .background(Track.lane)
                    .overlay(alignment: .bottom) { Rectangle().fill(Track.measure).frame(height: Track.faintLineWeight) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Text("In Ride, this website can look for Bluetooth devices without asking first. You still pick each device.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Track.ground.ignoresSafeArea())
        .onAppear {
            if text.isEmpty, let current, !current.isSuffer { text = current.home.absoluteString }
        }
    }

    private func submit() {
        guard let site = RideSite(text) else {
            rejected = text
            focused = true // return closed the keyboard; the address still needs fixing
            return
        }
        focused = false
        onPick(site)
    }
}

/// Ride without a website yet (or changing one that can't be reached).
struct RideSiteChooserView: View {
    let current: RideSite?
    let onPick: (RideSite) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Ride").font(.lapBoard(.largeTitle))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Cancel", action: onCancel)
                        .font(.body.weight(.semibold))
                        .frame(minHeight: 44)
                }
                Text("Which website do you want to ride with?")
                    .font(.title3.weight(.semibold))
                Text("It opens full screen. You can change it in Settings.")
                    .font(.footnote)
            }
            .foregroundStyle(Track.bandInk)
            .tint(Track.bandInk)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 20)
            .background(Track.cote.ignoresSafeArea(edges: [.top, .horizontal]))

            RideSiteForm(current: current, onPick: onPick)
        }
        .background(Track.ground.ignoresSafeArea())
    }
}
