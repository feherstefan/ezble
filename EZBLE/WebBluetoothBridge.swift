import Foundation
import UIKit
import CoreBluetooth
import WebKit
import Observation

/// The device list shown when a page calls `navigator.bluetooth.requestDevice()`.
@MainActor @Observable
final class DeviceChooser: Identifiable {
    enum Kind { case trainer, heart, other }

    struct Entry: Identifiable {
        let id: String
        var name: String?
        var rssi: Int?
        var kind: Kind
        /// This site picked it before (PP-02 "Last used").
        var lastUsed: Bool
        var displayName: String { name ?? "Unknown device" }
    }

    struct Filter {
        var services: [String] = []
        var name: String?
        var namePrefix: String?

        func matches(name deviceName: String?, services advertised: Set<String>) -> Bool {
            if let name, name != deviceName { return false }
            if let namePrefix, !(deviceName?.hasPrefix(namePrefix) ?? false) { return false }
            return services.allSatisfy(advertised.contains)
        }
    }

    static let trainerServices: Set<String> = [
        BLEUUID.canonical("1826"), BLEUUID.canonical("1818"), "6e40fec1-b5a3-f393-e0a9-e50e24dcca9e",
    ]
    static let heartRateService = BLEUUID.canonical("180d")

    static func kind(of services: Set<String>) -> Kind {
        if !services.isDisjoint(with: trainerServices) { return .trainer }
        if services.contains(heartRateService) { return .heart }
        return .other
    }

    let id = UUID()
    let site: String
    let acceptAllDevices: Bool
    let filters: [Filter]
    /// Peripherals this site already has a grant for.
    let known: Set<String>
    private(set) var entries: [Entry] = []

    init(site: String, acceptAllDevices: Bool, filters: [Filter], known: Set<String>) {
        self.site = site
        self.acceptAllDevices = acceptAllDevices
        self.filters = filters
        self.known = known
    }

    func contains(_ id: String) -> Bool { entries.contains { $0.id == id } }

    /// Filters are OR'd; within one filter every condition must hold (BLE-03).
    func matches(name: String?, services: Set<String>) -> Bool {
        acceptAllDevices || filters.contains { $0.matches(name: name, services: services) }
    }

    /// New rows go in by signal strength (devices used before first), but rows never move once
    /// shown, so nothing jumps under a finger (PP-02). Existing rows update only on visible changes.
    func update(id: String, name: String?, rssi: Int?, services: Set<String>) {
        if let index = entries.firstIndex(where: { $0.id == id }) {
            let old = entries[index]
            if let rssi, old.rssi.map({ abs($0 - rssi) >= 3 }) ?? true { entries[index].rssi = rssi }
            if let name, name != old.name { entries[index].name = name }
            if old.kind == .other, case let kind = Self.kind(of: services), kind != .other { entries[index].kind = kind }
            return
        }
        let entry = Entry(id: id, name: name, rssi: rssi, kind: Self.kind(of: services), lastUsed: known.contains(id))
        // Live (already connected to the iPhone) first, then devices this site used before, then by signal.
        func rank(_ e: Entry) -> Int { e.rssi == nil ? 0 : e.lastUsed ? 1 : 2 }
        let position = entries.firstIndex { other in
            if rank(entry) != rank(other) { return rank(entry) < rank(other) }
            return (entry.rssi ?? -127) > (other.rssi ?? -127)
        } ?? entries.endIndex
        entries.insert(entry, at: position)
    }
}

/// A device one site was allowed to use, and which services it may reach.
/// Ids are opaque and per site, as in Chrome, so one site can't address another's devices.
struct DeviceGrant: Codable {
    let id: String
    let origin: String
    var peripheral: UUID
    var name: String?
    var services: Set<String>
    var fingerprint: Fingerprint?
    var lastUsed: Date?
    /// False for a device picked under Browse's "Allow once": it lasts only for that visit
    /// (security audit H2). Missing in grants saved before this existed, which were all kept.
    var persistent: Bool?
    var isPersistent: Bool { persistent ?? true }
}

/// The app's saved grants, shared by every web view's bridge.
@MainActor
final class GrantRegistry {
    static let shared = GrantRegistry()
    var grants: [String: DeviceGrant] = GrantStore.load() {
        didSet { GrantStore.save(grants) }
    }
}

/// Saved grants, so `device.id` stays the same across launches and `getDevices()` can reconnect
/// without the chooser (BLE-06, PP-03). suffer.online also keys its list of trainers that never
/// answer a read by this id.
enum GrantStore {
    private static let key = "ezble.deviceGrants.v1"

    static func load() -> [String: DeviceGrant] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([DeviceGrant].self, from: data) else { return [:] }
        // "Allow once" devices never outlive the visit, even if the app was closed during it.
        return Dictionary(uniqueKeysWithValues: list.filter(\.isPersistent).map { ($0.id, $0) })
    }

    static func save(_ grants: [String: DeviceGrant]) {
        guard let data = try? JSONEncoder().encode(Array(grants.values)) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}

/// Web Bluetooth for the in-app browser. Talks to the page through `WebBluetoothPolyfill`
/// and to Bluetooth through `BluetoothCore`, which runs on its own queue.
@MainActor @Observable
final class WebBluetoothBridge: NSObject {
    static let handlerName = "ezble"
    /// Bumped whenever the page-facing protocol changes (APP-10).
    static let protocolVersion = "0.3"
    static var appVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }
    /// Appended to WKWebView's default user agent; suffer.online detects the app by it (PP-05).
    static var userAgentToken: String { "EZBLE/\(appVersion)" }

    /// The mode this page runs in: it scopes saved devices, and Browse asks before Bluetooth is used.
    let space: Space
    /// Non-nil while the page is waiting for the user to pick a device.
    private(set) var chooser: DeviceChooser?
    /// Browse only: non-nil while the page waits for the rider to allow Bluetooth for its site.
    private(set) var permissionRequest: PermissionRequest?
    /// Screen wake locks the page holds (FS-05). suffer.online holds one while a workout runs (FS-03).
    private(set) var wakeLocks = 0
    /// The page pads itself with env(safe-area-inset-*) and asked to go edge to edge (FS-04).
    private(set) var edgeToEdge = false

    /// Ride only: the website that may use Bluetooth. Pages elsewhere (a sign-in page) get none.
    @ObservationIgnored var rideSite: RideSite?
    @ObservationIgnored weak var webView: WKWebView?
    /// Dev mode: every call, notification and native event is recorded for the tools drawer.
    @ObservationIgnored var devTools: DevTools?
    /// "device|characteristic id" → UUID, learned from getCharacteristics, so the inspector can name them.
    @ObservationIgnored private var characteristicUUIDs: [String: String] = [:]
    /// Presents the share sheet for navigator.share(); true if the rider completed it (WEB-08).
    @ObservationIgnored var shareHandler: ((ShareRequest) async -> Bool)?
    @ObservationIgnored private let core = BluetoothCore.shared
    @ObservationIgnored private var grants: [String: DeviceGrant] {
        get { GrantRegistry.shared.grants }
        set { GrantRegistry.shared.grants = newValue }
    }
    @ObservationIgnored private var pageOrigin: String?
    @ObservationIgnored private var pageReady = false
    @ObservationIgnored private var pagePeripherals: Set<UUID> = []
    /// watchAdvertisements(): scan token per device id, and when each last sent an event.
    @ObservationIgnored private var watchers: [String: UUID] = [:]
    @ObservationIgnored private var lastAdvertisementEvent: [String: Date] = [:]
    @ObservationIgnored private var chooserAdvertisements: [UUID: Advertisement] = [:]
    @ObservationIgnored private var pending: [[String: Any]] = []
    /// While the app is in the background the page's JavaScript is paused: hold events back and keep
    /// only the latest value per characteristic (RUN-05, PERF-02). Key "device|characteristic" → index in `pending`.
    @ObservationIgnored private var suspended = false
    @ObservationIgnored private var latestValueIndex: [String: Int] = [:]
    /// When a wake lock was last held, to tell whether a workout was running when the app left (RUN-05).
    @ObservationIgnored private var lastWakeLockAt: Date?
    @ObservationIgnored private var flushScheduled = false
    @ObservationIgnored private var lastFlush = Date.distantPast
    @ObservationIgnored private var logBacklog: [[String: Any]] = []
    @ObservationIgnored private var chooserContinuation: CheckedContinuation<UUID, Error>?
    @ObservationIgnored private var permissionContinuation: CheckedContinuation<PermissionRequest.Answer, Never>?
    /// Sites given "Allow once": until this page is left or reloaded.
    @ObservationIgnored private var allowedOnce: Set<String> = []
    /// EZBLE.virtual.enable() from the page: lasts until it navigates, never saved (security audit L1).
    @ObservationIgnored private var pageVirtualOnly: Bool?
    /// L2: one share sheet at a time, and no burst of Settings switches.
    @ObservationIgnored private var sharing = false
    @ObservationIgnored private var lastOpenSettings = Date.distantPast
    static let maxShareBytes = 100_000_000 // base64 characters across all files
    @ObservationIgnored private var cancelledPrompt = false
    @ObservationIgnored private let started = Date()

    static let flushInterval: TimeInterval = 0.016
    static let backlogLimit = 500
    static let advertisementEventInterval: TimeInterval = 1

    init(space: Space) {
        self.space = space
        super.init()
        if space == .dev { VirtualAdapter.shared.register(self) }
        _ = core.addListener { [weak self] event in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.receive(event) }
            }
        }
    }

    // MARK: Chooser

    func pick(_ id: String) {
        guard let uuid = UUID(uuidString: id) else { return }
        chooserContinuation?.resume(returning: uuid)
        chooserContinuation = nil
    }

    #if DEBUG
    func setDemoChooser(_ demo: DeviceChooser?) { chooser = demo }
    #endif

    func cancelChooser() {
        chooserContinuation?.resume(throwing: WebBluetoothError.notFound("User cancelled the requestDevice() chooser."))
        chooserContinuation = nil
    }

    private func chooseDevice(_ options: [String: Any], origin: String) async throws -> (UUID, String?, Set<String>, Fingerprint?) {
        guard chooser == nil else { throw WebBluetoothError.invalidState("A device chooser is already open.") }
        let acceptAll = (options["acceptAllDevices"] as? Bool) ?? false
        let filters = (options["filters"] as? [[String: Any]] ?? []).map { filter in
            DeviceChooser.Filter(
                services: (filter["services"] as? [String] ?? []).map { BLEUUID.canonical($0) },
                name: filter["name"] as? String,
                namePrefix: filter["namePrefix"] as? String
            )
        }
        let optional = Set((options["optionalServices"] as? [String] ?? []).map { BLEUUID.canonical($0) })
        guard acceptAll || !filters.isEmpty else {
            throw WebBluetoothError.type("Either 'filters' should be present or 'acceptAllDevices' should be true.")
        }
        // BLE-03: a device gets exactly its filters' services plus optionalServices.
        let filterServices = Set(filters.flatMap(\.services))
        let allowed = acceptAll ? optional : optional.union(filterServices)

        let known = Set(grants.values.filter { $0.origin == origin }.map { $0.peripheral.uuidString })
        let chooser = DeviceChooser(site: webView?.url?.host ?? "This page", acceptAllDevices: acceptAll,
                                    filters: filters, known: known)
        self.chooser = chooser
        chooserAdvertisements = [:]
        var token: UUID?
        defer {
            if let token { core.removeScanner(token) }
            self.chooser = nil
            chooserContinuation = nil
        }

        for device in await core.connectedPeripherals(services: filterServices.map { CBUUID(string: $0) }) {
            chooser.update(id: device.peripheral.uuidString, name: device.name, rssi: nil, services: filterServices)
        }
        token = core.addScanner { [weak self] advertisement in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.chooserSaw(advertisement) }
            }
        }

        let picked = try await withCheckedThrowingContinuation { chooserContinuation = $0 }
        let name = chooser.entries.first { $0.id == picked.uuidString }?.name
        return (picked, name, allowed, chooserAdvertisements[picked].map(Fingerprint.init))
    }

    private func chooserSaw(_ advertisement: Advertisement) {
        guard let chooser else { return }
        let id = advertisement.peripheral.uuidString
        // Names often arrive in a later scan response, so unlisted devices are checked every time.
        guard chooser.contains(id) || chooser.matches(name: advertisement.name, services: advertisement.services) else { return }
        if advertisement.name != nil || chooserAdvertisements[advertisement.peripheral] == nil {
            chooserAdvertisements[advertisement.peripheral] = advertisement
        }
        chooser.update(id: id, name: advertisement.name, rssi: advertisement.rssi, services: advertisement.services)
    }

    // MARK: Virtual devices (Dev)

    private struct Routed { let result: Any? }

    /// The drawer's saved switch, unless this page called EZBLE.virtual.enable() on this visit (L1).
    private var virtualOnly: Bool { space == .dev && (pageVirtualOnly ?? VirtualAdapter.shared.virtualOnly) }

    /// Dev's fake adapter. Virtual-only mode: the chooser and getDevices() list only virtual devices,
    /// and real ones are out of reach. A granted virtual device is always served by the adapter.
    private func handleVirtual(_ command: String, _ body: [String: Any], origin: String) async throws -> Routed? {
        let adapter = VirtualAdapter.shared
        switch command {
        case "availability":
            return virtualOnly ? Routed(result: true) : nil
        case "getDevices":
            let list = grants.values
                .filter { $0.origin == origin && adapter.owns($0.peripheral) == virtualOnly }
                .sorted { ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) }
                .map(Self.describe)
            return Routed(result: list)
        case "requestDevice":
            guard virtualOnly else { return nil }
            let (peripheral, name, services) = try await chooseVirtualDevice(body["options"] as? [String: Any] ?? [:], origin: origin)
            return Routed(result: Self.describe(grant(origin: origin, peripheral: peripheral, name: name, services: services, fingerprint: nil, persistent: true)))
        default:
            break
        }
        guard let device = body["device"] as? String, var granted = grants[device], granted.origin == origin else { return nil }
        guard adapter.owns(granted.peripheral) else {
            if virtualOnly { throw WebBluetoothError.network("Real Bluetooth is off: Dev is set to virtual devices only.") }
            return nil
        }
        let id = granted.peripheral
        switch command {
        case "connect":
            try await adapter.connect(id, enabled: virtualOnly)
            granted.lastUsed = Date()
            grants[granted.id] = granted
            return Routed(result: nil)
        case "disconnect":
            adapter.disconnect(id)
            return Routed(result: nil)
        case "forget":
            adapter.disconnect(id)
            grants[granted.id] = nil
            return Routed(result: nil)
        case "watchAdvertisements", "unwatchAdvertisements":
            return Routed(result: nil)
        case "getServices":
            let uuid = (body["uuid"] as? String).map { BLEUUID.canonical($0) }
            if let uuid, !granted.services.contains(uuid) {
                throw WebBluetoothError.security("Origin is not allowed to access the service. Tip: Add the service UUID to 'optionalServices' in requestDevice() options.")
            }
            return Routed(result: try adapter.services(id, allowed: granted.services, only: uuid))
        case "getCharacteristics":
            guard let service = body["service"] as? String else { throw WebBluetoothError.type("Missing service.") }
            try await requireGranted(granted, service: service)
            return Routed(result: try adapter.characteristics(id, service: service, only: (body["uuid"] as? String).map { BLEUUID.canonical($0) }))
        case "read":
            guard let characteristic = body["characteristic"] as? String else { throw WebBluetoothError.type("Missing characteristic.") }
            try await requireGranted(granted, characteristic: characteristic)
            return Routed(result: try await adapter.read(id, characteristic: characteristic).base64EncodedString())
        case "write":
            guard let characteristic = body["characteristic"] as? String,
                  let base64 = body["value"] as? String, let data = Data(base64Encoded: base64) else { throw WebBluetoothError.type("Invalid value.") }
            try await requireGranted(granted, characteristic: characteristic)
            try await adapter.write(id, characteristic: characteristic, data: data)
            return Routed(result: nil)
        case "notify":
            guard let characteristic = body["characteristic"] as? String else { throw WebBluetoothError.type("Missing characteristic.") }
            try await requireGranted(granted, characteristic: characteristic)
            try await adapter.setNotify(id, characteristic: characteristic, enabled: (body["enable"] as? Bool) ?? true)
            return Routed(result: nil)
        default:
            return nil
        }
    }

    private func chooseVirtualDevice(_ options: [String: Any], origin: String) async throws -> (UUID, String?, Set<String>) {
        guard chooser == nil else { throw WebBluetoothError.invalidState("A device chooser is already open.") }
        let acceptAll = (options["acceptAllDevices"] as? Bool) ?? false
        let filters = (options["filters"] as? [[String: Any]] ?? []).map { filter in
            DeviceChooser.Filter(
                services: (filter["services"] as? [String] ?? []).map { BLEUUID.canonical($0) },
                name: filter["name"] as? String,
                namePrefix: filter["namePrefix"] as? String
            )
        }
        guard acceptAll || !filters.isEmpty else {
            throw WebBluetoothError.type("Either 'filters' should be present or 'acceptAllDevices' should be true.")
        }
        let optional = Set((options["optionalServices"] as? [String] ?? []).map { BLEUUID.canonical($0) })
        let allowed = acceptAll ? optional : optional.union(filters.flatMap(\.services))
        let known = Set(grants.values.filter { $0.origin == origin }.map { $0.peripheral.uuidString })
        let chooser = DeviceChooser(site: webView?.url?.host ?? "This page", acceptAllDevices: acceptAll, filters: filters, known: known)
        for device in VirtualAdapter.shared.devices {
            let services = Set(device.spec.services.map { BLEUUID.canonical($0.uuid) })
            if acceptAll || chooser.matches(name: device.spec.name, services: services) {
                chooser.update(id: device.id.uuidString, name: device.spec.name, rssi: -45, services: services)
            }
        }
        self.chooser = chooser
        defer {
            self.chooser = nil
            chooserContinuation = nil
        }
        let picked = try await withCheckedThrowingContinuation { chooserContinuation = $0 }
        let name = VirtualAdapter.shared.device(picked)?.spec.name
        return (picked, name, allowed)
    }

    /// A virtual device notified: delivered like a real notification.
    func virtualValue(_ peripheral: UUID, _ characteristic: String, _ data: Data) {
        for grant in grants.values where grant.peripheral == peripheral && grant.origin == pageOrigin {
            enqueue(["type": "value", "device": grant.id, "characteristic": characteristic, "value": data.base64EncodedString()])
            devTools?.add(.bluetooth, tag: "notify", title: label(grant.id, characteristic) + " (virtual)", detail: DevTools.hex(data))
        }
    }

    func virtualDisconnected(_ peripheral: UUID) {
        for grant in grants.values where grant.peripheral == peripheral && grant.origin == pageOrigin {
            enqueue(["type": "disconnected", "device": grant.id])
            devTools?.add(.bluetooth, .warning, tag: "event", title: "\(grant.name ?? "Device") disconnected (virtual)")
        }
    }

    // MARK: Inspector (Dev tools)

    /// "fenix 7 · 2a37" for a device id and characteristic id.
    private func label(_ device: String?, _ characteristic: String?) -> String {
        let name = device.flatMap { grants[$0]?.name } ?? device.map { _ in "Device" } ?? ""
        guard let device, let characteristic else { return name }
        let uuid = characteristicUUIDs["\(device)|\(characteristic)"].map { BLEUUID.short(CBUUID(string: $0)) } ?? characteristic
        return "\(name) · \(uuid)"
    }

    private func record(_ command: String, _ body: [String: Any], result: Any?, error: String?, started: Date) {
        guard let devTools else { return }
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        let device = body["device"] as? String
        if command == "getCharacteristics", let device, let list = result as? [[String: Any]] {
            for item in list {
                if let id = item["id"] as? String, let uuid = item["uuid"] as? String { characteristicUUIDs["\(device)|\(id)"] = uuid }
            }
        }
        var title = command
        var detail = ""
        switch command {
        case "requestDevice":
            let options = body["options"] as? [String: Any] ?? [:]
            detail = (options["acceptAllDevices"] as? Bool == true) ? "acceptAllDevices" : DevTools.describe(options["filters"])
            if let picked = (result as? [String: Any])?["name"] as? String { title += " → \(picked)" }
        case "read", "write", "notify":
            title += " " + label(device, body["characteristic"] as? String)
            if command == "write", let value = (body["value"] as? String).flatMap({ Data(base64Encoded: $0) }) {
                detail = DevTools.hex(value) + ((body["withResponse"] as? Bool) == false ? " · without response" : "")
            } else if command == "read", let value = (result as? String).flatMap({ Data(base64Encoded: $0) }) {
                detail = DevTools.hex(value)
            } else if command == "notify" {
                detail = (body["enable"] as? Bool) == false ? "stop" : "start"
            }
        case "getServices", "getCharacteristics":
            title += " " + label(device, nil)
            if let uuid = body["uuid"] as? String { detail = uuid }
            if let list = result as? [Any] { detail += (detail.isEmpty ? "" : " · ") + "\(list.count) found" }
        default:
            if device != nil { title += " " + label(device, nil) }
        }
        if let error { detail = detail.isEmpty ? error : "\(detail) · \(error)" }
        let virtual = device.flatMap { grants[$0] }.map { VirtualAdapter.shared.owns($0.peripheral) } ?? (command == "requestDevice" && virtualOnly)
        devTools.add(.bluetooth, error == nil ? .info : .error, tag: virtual ? "call · virtual" : "call", title: title, detail: detail, ms: ms)
    }

    // MARK: Site permission (Browse)

    /// The page went away while its prompt was open: nothing is saved, the request fails.
    private func cancelPermission() {
        permissionRequest = nil
        let continuation = permissionContinuation
        permissionContinuation = nil
        cancelledPrompt = true
        continuation?.resume(returning: .deny)
    }

    func answerPermission(_ answer: PermissionRequest.Answer) {
        permissionContinuation?.resume(returning: answer)
        permissionContinuation = nil
    }

    /// M1: a service or characteristic id must belong to a service this site was granted. Ids are
    /// predictable and shared per device, so without this a page could reach services it never asked for.
    private func requireGranted(_ granted: DeviceGrant, service: String? = nil, characteristic: String? = nil) async throws {
        let uuid: String?
        if VirtualAdapter.shared.owns(granted.peripheral) {
            uuid = VirtualAdapter.shared.serviceUUID(granted.peripheral, service: service, characteristic: characteristic)
        } else {
            uuid = await core.serviceUUID(granted.peripheral, service: service, characteristic: characteristic)
        }
        guard let uuid else {
            throw WebBluetoothError.invalidState(characteristic != nil
                ? "Characteristic is no longer valid. Remember to retrieve the characteristic again after reconnecting."
                : "Service is no longer valid. Remember to retrieve the service again after reconnecting.")
        }
        guard granted.services.contains(uuid) else {
            throw WebBluetoothError.security("Origin is not allowed to access the service. Tip: Add the service UUID to 'optionalServices' in requestDevice() options.")
        }
    }

    /// Browse: the site is allowed right now. Dev and Ride never ask.
    private func isAllowedNow(_ site: String) -> Bool {
        space != .browse || allowedOnce.contains(site) || SitePermissions.shared.decision(for: site) == .allow
    }

    /// Browse asks the first time a site wants a device; Dev and Ride never ask.
    private func ensurePermission(_ site: String) async throws {
        guard space == .browse, !allowedOnce.contains(site) else { return }
        switch SitePermissions.shared.decision(for: site) {
        case .allow: return
        case .deny: throw Self.denied
        case nil: break
        }
        guard permissionRequest == nil else { throw WebBluetoothError.invalidState("A Bluetooth permission prompt is already open.") }
        let request = PermissionRequest(origin: site)
        permissionRequest = request
        cancelledPrompt = false
        let answer = await withCheckedContinuation { permissionContinuation = $0 }
        permissionRequest = nil
        if cancelledPrompt { throw WebBluetoothError.notFound("The page changed before Bluetooth was allowed.") }
        core.log("site.permission", ["site": request.host, "answer": "\(answer)"])
        switch answer {
        case .allow: SitePermissions.shared.set(.allow, for: site)
        case .allowOnce: allowedOnce.insert(site)
        case .deny:
            SitePermissions.shared.set(.deny, for: site)
            throw Self.denied
        }
    }

    private static let denied = WebBluetoothError.notAllowed("Bluetooth isn't allowed for this site. Change it in EZ BLE Settings.")

    // MARK: Saved devices (Dev tools)

    /// The devices the current page's site may use in this mode.
    func savedDevices() -> [DeviceGrant] {
        guard let site = webView?.url.flatMap({ $0.host != nil ? $0 : nil }),
              let scheme = site.scheme, let host = site.host else { return [] }
        let port = site.port.map { ":\($0)" } ?? ""
        let origin = space.scope("\(scheme)://\(host)\(port)")
        return grants.values.filter { $0.origin == origin }.sorted { ($0.name ?? "") < ($1.name ?? "") }
    }

    /// Like the page's own device.forget(): the page must ask for it again.
    func forgetDevice(_ id: String) {
        guard let granted = grants[id] else { return }
        unwatch(id)
        if pagePeripherals.remove(granted.peripheral) != nil { core.disconnect(granted.peripheral) }
        grants[id] = nil
        devTools?.add(.bluetooth, .warning, tag: "forget", title: granted.name ?? "Unnamed device", detail: "from the Dev tools")
    }

    // MARK: Grants

    private func grant(origin: String, peripheral: UUID, name: String?, services: Set<String>,
                       fingerprint: Fingerprint?, persistent: Bool) -> DeviceGrant {
        if var existing = grants.values.first(where: { $0.origin == origin && $0.peripheral == peripheral }) {
            existing.services.formUnion(services)
            if persistent { existing.persistent = true }
            if let name { existing.name = name }
            if let fingerprint { existing.fingerprint = fingerprint }
            existing.lastUsed = Date()
            grants[existing.id] = existing
            return existing
        }
        let new = DeviceGrant(id: Self.newDeviceID(), origin: origin, peripheral: peripheral, name: name,
                              services: services, fingerprint: fingerprint, lastUsed: Date(),
                              persistent: persistent)
        grants[new.id] = new
        return new
    }

    private func grant(_ body: [String: Any], origin: String) throws -> DeviceGrant {
        guard let id = body["device"] as? String, let grant = grants[id], grant.origin == origin else {
            throw WebBluetoothError.notFound("Unknown device. Call requestDevice() again.")
        }
        return grant
    }

    /// 128 random bits, base64url: an opaque id unrelated to the CoreBluetooth identifier (BLE-06).
    private static func newDeviceID() -> String {
        let bytes = (0..<16).map { _ in UInt8.random(in: .min ... .max) }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func describe(_ grant: DeviceGrant) -> [String: Any] {
        var result: [String: Any] = ["id": grant.id]
        if let name = grant.name, !name.isEmpty { result["name"] = name }
        return result
    }

    // MARK: Advertisement watching (BLE-16)

    private func watch(_ grant: DeviceGrant) {
        guard watchers[grant.id] == nil else { return }
        let id = grant.id
        let peripheral = grant.peripheral
        let fingerprint = grant.fingerprint
        // Filter on the core queue so only this device's advertisements hop to the main thread.
        // M2: another identifier with the same fingerprint is only followed once the saved one has gone
        // quiet (iOS rotated it); while the real device is still heard, a copycat is ignored.
        let core = self.core
        watchers[id] = core.addScanner { [weak self] advertisement in
            guard advertisement.peripheral == peripheral
                    || (fingerprint?.matches(advertisement) == true && !core.isPresent(peripheral)) else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.watchSaw(id, advertisement) }
            }
        }
    }

    private func unwatch(_ id: String) {
        if let token = watchers.removeValue(forKey: id) { core.removeScanner(token) }
        lastAdvertisementEvent[id] = nil
    }

    private func watchSaw(_ id: String, _ advertisement: Advertisement) {
        guard watchers[id] != nil, var grant = grants[id], grant.origin == pageOrigin else { return }
        if advertisement.peripheral != grant.peripheral {
            // Same fingerprint, new identifier: iOS rotated it (PP-03).
            core.log("identifier.changed", ["device": grant.name ?? "", "to": advertisement.peripheral.uuidString])
            grant.peripheral = advertisement.peripheral
            grants[id] = grant
        }
        if let last = lastAdvertisementEvent[id], Date().timeIntervalSince(last) < Self.advertisementEventInterval { return }
        lastAdvertisementEvent[id] = Date()
        var event: [String: Any] = ["type": "advertisement", "device": id, "uuids": advertisement.services.sorted()]
        if let name = advertisement.name { event["name"] = name }
        if let rssi = advertisement.rssi { event["rssi"] = rssi }
        if let txPower = advertisement.txPower { event["txPower"] = txPower }
        if let data = advertisement.manufacturerData, let company = advertisement.companyID {
            event["manufacturerData"] = [String(company): data.dropFirst(2).base64EncodedString()]
        }
        enqueue(event)
    }

    // MARK: Page lifecycle

    /// The page is being replaced: its JavaScript objects are gone, so close the links it opened (BLE-20).
    func pageWillChange() {
        cancelChooser()
        if permissionContinuation != nil { cancelPermission() }
        allowedOnce.removeAll()
        if pageVirtualOnly == true, !VirtualAdapter.shared.virtualOnly { VirtualAdapter.shared.dropAll() }
        pageVirtualOnly = nil
        grants = grants.filter { $0.value.isPersistent } // H2: "Allow once" ends with the visit
        pageReady = false
        wakeLocks = 0
        edgeToEdge = false
        pending.removeAll()
        latestValueIndex = [:]
        for id in Array(watchers.keys) { unwatch(id) }
        for peripheral in pagePeripherals { core.disconnect(peripheral) }
        pagePeripherals.removeAll()
    }

    // MARK: Events to the page

    private func receive(_ event: CoreEvent) {
        switch event {
        case .value(let peripheral, let characteristic, let data):
            for grant in grants.values where grant.peripheral == peripheral && grant.origin == pageOrigin {
                enqueue(["type": "value", "device": grant.id, "characteristic": characteristic, "value": data.base64EncodedString()])
                devTools?.add(.bluetooth, tag: "notify", title: label(grant.id, characteristic), detail: DevTools.hex(data))
            }
        case .disconnected(let peripheral):
            pagePeripherals.remove(peripheral)
            for grant in grants.values where grant.peripheral == peripheral && grant.origin == pageOrigin {
                enqueue(["type": "disconnected", "device": grant.id])
                devTools?.add(.bluetooth, .warning, tag: "event", title: "\(grant.name ?? "Device") disconnected")
            }
        case .availability(let available):
            if pageReady { enqueue(["type": "availability", "value": available]) }
        case .log(let name, let fields):
            if let devTools, name != "memory" {
                let detail = fields.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
                devTools.add(.bluetooth, fields["error"] == nil ? .info : .error, tag: "native", title: name, detail: detail,
                             ms: fields["ms"] as? Int)
            }
            var entry = fields
            entry["ev"] = "ezble.\(name)"
            entry["t"] = Int(Date().timeIntervalSince(started) * 1000)
            if pageReady {
                enqueue(["type": "log", "entry": entry])
            } else {
                logBacklog.append(entry)
                if logBacklog.count > Self.backlogLimit { logBacklog.removeFirst(logBacklog.count - Self.backlogLimit) }
            }
        }
    }

    // MARK: Background (RUN-05)

    /// A workout is running, or was a moment ago (the page releases its wake lock as it's hidden).
    var workoutRecentlyActive: Bool {
        wakeLocks > 0 || (lastWakeLockAt.map { Date().timeIntervalSince($0) < 10 } ?? false)
    }

    func setSuspended(_ suspended: Bool) {
        guard suspended != self.suspended else { return }
        self.suspended = suspended
        if !suspended {
            Self.log("resume: delivering \(pending.count) held events")
            flush()
        }
    }

    /// Frees this page's devices so another app can use them; the page reconnects them on return
    /// through its own logic and getDevices() (PP-03).
    func releaseDevices() {
        guard !pagePeripherals.isEmpty else { return }
        core.log("background.release", ["devices": pagePeripherals.count])
        for peripheral in pagePeripherals { core.disconnect(peripheral) }
    }

    /// PERF-02: at most one JavaScript call every ~16 ms. Each event is still dispatched
    /// separately and in order on the page side (BLE-11).
    private func enqueue(_ event: [String: Any]) {
        if suspended {
            if event["type"] as? String == "value", let device = event["device"], let characteristic = event["characteristic"] {
                let key = "\(device)|\(characteristic)"
                if let index = latestValueIndex[key] {
                    pending[index] = event
                    return
                }
                latestValueIndex[key] = pending.count
            }
            pending.append(event)
            return // flushed on resume
        }
        pending.append(event)
        guard !flushScheduled else { return }
        flushScheduled = true
        let wait = max(0, Self.flushInterval - Date().timeIntervalSince(lastFlush))
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            MainActor.assumeIsolated { self?.flush() }
        }
    }

    private func flush() {
        flushScheduled = false
        guard !suspended else { return }
        lastFlush = Date()
        latestValueIndex = [:]
        guard !pending.isEmpty else { return }
        let batch = pending
        pending.removeAll()
        webView?.callAsyncJavaScript("if (window.__ezble) window.__ezble.events(list);",
                                     arguments: ["list": batch], in: nil, in: .page, completionHandler: nil)
    }

    // MARK: Commands from the page

    /// `origin` is scoped to this bridge's mode (saved devices); `site` is the page's own origin.
    private func handle(_ command: String, _ body: [String: Any], origin: String, site: String) async throws -> Any? {
        if space == .dev, let routed = try await handleVirtual(command, body, origin: origin) { return routed.result }
        // H2: in Browse every command but these needs the site allowed now ("Allow", or "Allow once"
        // on this visit). A saved device alone is not enough: "Allow once" and Reset must end access.
        if command != "availability" && command != "getDevices" && command != "requestDevice" && !isAllowedNow(site) {
            throw Self.denied
        }
        switch command {
        case "availability":
            return await core.availability()

        case "getDevices":
            // BLE-06: from memory, never touching Bluetooth, so it's instant and prompts nothing.
            if !isAllowedNow(site) { return [] as [[String: Any]] }
            return grants.values
                .filter { $0.origin == origin }
                .sorted { ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) }
                .map(Self.describe)

        case "requestDevice":
            try await ensurePermission(site)
            try await core.ensurePoweredOn()
            let (peripheral, name, services, fingerprint) = try await chooseDevice(body["options"] as? [String: Any] ?? [:], origin: origin)
            if peripheral == VirtualRemote.id { await VirtualRemote.shared.openPairing() } // H1: the rider chose the Click
            let persistent = space != .browse || SitePermissions.shared.decision(for: site) == .allow
            return Self.describe(grant(origin: origin, peripheral: peripheral, name: name, services: services,
                                       fingerprint: fingerprint, persistent: persistent))

        case "connect":
            var granted = try grant(body, origin: origin)
            try await core.ensurePoweredOn()
            guard let target = await core.resolve(granted.peripheral, fingerprint: granted.fingerprint) else {
                throw WebBluetoothError.network("Bluetooth Device is no longer in range.")
            }
            if target != granted.peripheral {
                core.log("identifier.changed", ["device": granted.name ?? "", "to": target.uuidString])
                granted.peripheral = target
            }
            try await core.connect(target)
            granted.lastUsed = Date()
            grants[granted.id] = granted
            pagePeripherals.insert(target)
            return nil

        case "disconnect":
            if let granted = try? grant(body, origin: origin) { core.disconnect(granted.peripheral) }
            return nil

        case "forget":
            // BLE-21: drops the permission; getDevices() no longer returns it.
            if let granted = try? grant(body, origin: origin) {
                unwatch(granted.id)
                if pagePeripherals.remove(granted.peripheral) != nil { core.disconnect(granted.peripheral) }
                grants[granted.id] = nil
            }
            return nil

        case "watchAdvertisements":
            let granted = try grant(body, origin: origin)
            try await core.ensurePoweredOn()
            watch(granted)
            return nil

        case "unwatchAdvertisements":
            if let id = body["device"] as? String { unwatch(id) }
            return nil

        case "getServices":
            let granted = try grant(body, origin: origin)
            let uuid = (body["uuid"] as? String).map { BLEUUID.canonical($0) }
            if let uuid, !granted.services.contains(uuid) {
                throw WebBluetoothError.security("Origin is not allowed to access the service. Tip: Add the service UUID to 'optionalServices' in requestDevice() options.")
            }
            return try await core.services(granted.peripheral, allowed: granted.services, only: uuid)

        case "getCharacteristics":
            let granted = try grant(body, origin: origin)
            guard let service = body["service"] as? String else { throw WebBluetoothError.type("Missing service.") }
            try await requireGranted(granted, service: service)
            let uuid = (body["uuid"] as? String).map { BLEUUID.canonical($0) }
            return try await core.characteristics(granted.peripheral, service: service, only: uuid)

        case "read":
            let granted = try grant(body, origin: origin)
            guard let characteristic = body["characteristic"] as? String else { throw WebBluetoothError.type("Missing characteristic.") }
            try await requireGranted(granted, characteristic: characteristic)
            return try await core.read(granted.peripheral, characteristic: characteristic).base64EncodedString()

        case "write":
            let granted = try grant(body, origin: origin)
            guard let characteristic = body["characteristic"] as? String,
                  let base64 = body["value"] as? String, let data = Data(base64Encoded: base64) else {
                throw WebBluetoothError.type("Invalid value.")
            }
            try await requireGranted(granted, characteristic: characteristic)
            try await core.write(granted.peripheral, characteristic: characteristic, data: data,
                                 withResponse: body["withResponse"] as? Bool)
            return nil

        case "notify":
            let granted = try grant(body, origin: origin)
            guard let characteristic = body["characteristic"] as? String else { throw WebBluetoothError.type("Missing characteristic.") }
            try await requireGranted(granted, characteristic: characteristic)
            try await core.setNotify(granted.peripheral, characteristic: characteristic,
                                     enabled: (body["enable"] as? Bool) ?? true)
            return nil

        default:
            throw WebBluetoothError.notSupported("\(command) is not supported.")
        }
    }

    /// Only secure top-level pages may use Bluetooth (APP-07). Returns "https://host[:port]".
    static func origin(of origin: WKSecurityOrigin) -> String? {
        let isLocal = origin.host == "localhost" || origin.host == "127.0.0.1"
        guard !origin.host.isEmpty, origin.protocol == "https" || (origin.protocol == "http" && isLocal) else { return nil }
        let defaultPort = origin.protocol == "https" ? 443 : 80
        let port = origin.port == 0 || origin.port == defaultPort ? "" : ":\(origin.port)"
        return "\(origin.protocol)://\(origin.host)\(port)"
    }

    /// Debug log. Unbuffered stderr, so it shows up live in `devicectl … launch --console`.
    /// When that console goes away, stderr is a closed pipe: SIGPIPE is ignored (see EZBLEApp) and the
    /// throwing write is used, so a dropped log connection can never crash the app.
    nonisolated static func log(_ line: String) {
        #if DEBUG
        let flat = line.replacingOccurrences(of: "\n", with: " ")
        try? FileHandle.standardError.write(contentsOf: Data("[EZBLE] \(flat)\n".utf8))
        #endif
    }
}

// MARK: - WKScriptMessageHandlerWithReply

extension WebBluetoothBridge: WKScriptMessageHandlerWithReply {
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) async -> (Any?, String?) {
        // APP-07: checked on every message, not only at injection.
        guard message.webView === webView, message.frameInfo.isMainFrame,
              let site = Self.origin(of: message.frameInfo.securityOrigin) else {
            Self.log("rejected message from \(message.frameInfo.securityOrigin.protocol)://\(message.frameInfo.securityOrigin.host) (main frame: \(message.frameInfo.isMainFrame))")
            return (nil, "SecurityError: Web Bluetooth is only available to secure top-level pages.")
        }
        guard let body = message.body as? [String: Any], let command = body["cmd"] as? String else {
            return (nil, "TypeError: Malformed request.")
        }
        let origin = space.scope(site)

        // Before every command: a page elsewhere must not hold a wake lock (a "workout") or share either.
        if space == .ride, command != "log", command != "hello", !(URL(string: site).map { rideSite?.contains($0) ?? false } ?? false) {
            Self.log("rejected \(command) from \(site): not Ride's website")
            return (nil, "SecurityError: In Ride, only \(rideSite?.name ?? "the chosen website") can use Bluetooth and app features.")
        }

        switch command {
        case "log":
            Self.log("page \(body["level"] as? String ?? "log"): \(body["text"] as? String ?? "")")
            return (nil, nil)
        case "hello":
            // The page's shim is up: hand it the bridge version and everything logged before it loaded (PERF-04).
            pageOrigin = origin
            pageReady = true
            LaunchTimeline.mark("shim")
            let backlog = logBacklog
            logBacklog = []
            return (["app": Self.appVersion, "bridge": Self.protocolVersion, "logs": backlog], nil)
        case "wakeLock":
            // FS-05: the shim reports how many sentinels are still held.
            let held = max(0, body["held"] as? Int ?? 0)
            if held != wakeLocks { Self.log("wake lock: \(held) held") }
            if held > 0 || wakeLocks > 0 { lastWakeLockAt = Date() }
            wakeLocks = held
            return (nil, nil)
        case "appearance":
            edgeToEdge = body["edgeToEdge"] as? Bool ?? false
            return (nil, nil)
        case "openSettings":
            // PP-08: EZ BLE's page in iOS Settings (Bluetooth permission), for the page's "Open Settings" button.
            // L2: only while Bluetooth isn't allowed (its one purpose), and at most every 5 s.
            guard CBManager.authorization == .denied || CBManager.authorization == .restricted else {
                return (nil, "NotAllowedError: Bluetooth is already allowed for EZ BLE.")
            }
            guard Date().timeIntervalSince(lastOpenSettings) > 5,
                  let url = URL(string: UIApplication.openSettingsURLString) else { return (false, nil) }
            lastOpenSettings = Date()
            return (await UIApplication.shared.open(url), nil)
        case "virtual":
            // EZBLE.virtual: Dev's fake adapter, controlled by the page (automated tests).
            guard space == .dev else { return (nil, "NotSupportedError: Virtual devices are available in EZ BLE's Dev mode.") }
            if body["op"] as? String == "enable" {
                pageVirtualOnly = body["on"] as? Bool ?? true // this visit only; the drawer's switch stays as it is
                if !virtualOnly { VirtualAdapter.shared.dropAll() }
                devTools?.add(.bluetooth, tag: "virtual", title: "EZBLE.virtual.enable(\(pageVirtualOnly!))")
                return (nil, nil)
            }
            do {
                let result = try VirtualAdapter.shared.handle(body, origin: origin)
                devTools?.add(.bluetooth, tag: "virtual", title: "EZBLE.virtual.\(body["op"] as? String ?? "?")")
                return (result, nil)
            } catch let error as WebBluetoothError {
                return (nil, "\(error)")
            } catch {
                return (nil, "TypeError: \(error)")
            }
        case "share":
            // Handled before the request log below: file payloads can be tens of MB.
            guard let shareHandler else { return (nil, "NotAllowedError: Sharing isn't available here.") }
            // L2: one share sheet at a time, a size limit, and the temporary copies removed afterwards.
            guard !sharing else { return (nil, "InvalidStateError: A share is already in progress.") }
            let size = (body["files"] as? [[String: Any]] ?? []).reduce(0) { $0 + (($1["data"] as? String)?.utf8.count ?? 0) }
            guard size <= Self.maxShareBytes else { return (nil, "NotAllowedError: The files are too large to share.") }
            sharing = true
            defer { sharing = false }
            let request: ShareRequest
            do { request = try ShareRequest(body) } catch { return (nil, "\(error)") }
            defer { request.removeFiles() }
            Self.log("share: \(request.files.map(\.lastPathComponent)) text=\(request.text != nil) url=\(request.url?.absoluteString ?? "-")")
            return await shareHandler(request) ? (nil, nil) : (nil, "AbortError: Share canceled.")
        default:
            break
        }

        pageOrigin = origin
        let args = body.filter { $0.key != "cmd" && $0.key != "options" }.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: " ")
        Self.log("→ \(command) \(args)")
        let started = Date()
        do {
            let result = try await handle(command, body, origin: origin, site: site)
            Self.log("← \(command) ok")
            record(command, body, result: result, error: nil, started: started)
            return (result, nil)
        } catch let error as WebBluetoothError {
            Self.log("← \(command) \(error)")
            record(command, body, result: nil, error: "\(error)", started: started)
            return (nil, "\(error)")
        } catch {
            Self.log("← \(command) error: \(error.localizedDescription)")
            record(command, body, result: nil, error: "NetworkError: \(error.localizedDescription)", started: started)
            return (nil, "NetworkError: \(error.localizedDescription)")
        }
    }
}
