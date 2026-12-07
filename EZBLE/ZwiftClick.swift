import CoreBluetooth
import Foundation

/// Zwift Click V2 support, shown to web pages as an OpenBikeControl remote.
///
/// The Click speaks Zwift's own protocol, which web apps can't use. EZ BLE talks to the pods itself
/// and offers pages a *virtual* OpenBikeControl remote ("Zwift Click V2") with a fixed identifier.
/// It appears in the device chooser when a page asks for the OpenBikeControl service, and the page
/// pairs and reconnects to it like any other device. suffer.online's Handlebar buttons work unchanged.
///
/// Protocol notes come from zwiftboard (MIT, github.com/thomaschampagne/zwiftboard), verified there on
/// Click V2 hardware:
/// - Pods advertise company ID 0x094A; the byte after it is the pod: 0x0A right, 0x0B left.
/// - Characteristics (found across all services): Async 00000002-19ca-… (notify: buttons),
///   SyncRX …0003 (write), SyncTX …0004 (indicate).
/// - After connecting: subscribe, then write "RideOn" 02 03, 00 08 00, 00 08 10.
/// - Every 3 s write "RideOn" (liveness); every 15 s an ff 04 00 ack instead. A pod's FF 03 challenge
///   is answered with ff 04 00. After 55 s without a frame from either pod, 0x18 reboots the pod before
///   its sleep watchdog strands it; it re-advertises and is reconnected. The left pod streams status
///   every few seconds, so with both pods on this never fires (rebooting an idle right pod while the
///   left one was talking made it drop every minute).
/// - Button frames: 0x23 + protobuf, field 1 is a bitmap where 0 = pressed.
///
/// Only the right pod's buttons work: the left pod streams only while a Zwift server-signed unlock is
/// valid, which needs a Zwift sign-in that EZ BLE deliberately doesn't do. The left pod is still
/// connected, because the right pod's link depends on it.
enum ZwiftClick {
    static let companyID: UInt16 = 0x094A
    static let asyncUUID = CBUUID(string: "00000002-19CA-4651-86E5-FA29DCDD09D1")
    static let syncRXUUID = CBUUID(string: "00000003-19CA-4651-86E5-FA29DCDD09D1")
    static let syncTXUUID = CBUUID(string: "00000004-19CA-4651-86E5-FA29DCDD09D1")

    static let rideOn = Data("RideOn".utf8)
    static let activation = [rideOn + Data([0x02, 0x03]), Data([0x00, 0x08, 0x00]), Data([0x00, 0x08, 0x10])]
    static let ack = Data([0xFF, 0x04, 0x00])
    static let reset = Data([0x18])

    enum Side: String { case left, right, unknown }

    /// Is this advertisement a Click pod? By company ID, or a "Zwift…" name when the advertisement
    /// carries no manufacturer data.
    static func isClick(_ advertisement: Advertisement) -> Bool {
        if advertisement.peripheral == VirtualRemote.id { return false }
        if advertisement.companyID == companyID { return true }
        return advertisement.name?.lowercased().hasPrefix("zwift click") == true
    }

    static func side(_ advertisement: Advertisement) -> Side {
        guard advertisement.companyID == companyID, let data = advertisement.manufacturerData, data.count > 2 else { return .unknown }
        switch data[data.startIndex + 2] {
        case 0x0A: return .right
        case 0x0B: return .left
        default: return .unknown
        }
    }

    // MARK: Buttons

    /// Click V2 button bits (1 = released in the frame; we invert).
    enum Button: UInt32, CaseIterable {
        case left = 0x1, up = 0x2, right = 0x4, down = 0x8
        case a = 0x10, b = 0x20, y = 0x40, z = 0x80
        case minus = 0x100, plus = 0x1000

        var name: String {
            switch self {
            case .left: "LEFT"; case .up: "UP"; case .right: "RIGHT"; case .down: "DOWN"
            case .a: "A"; case .b: "B"; case .y: "Y"; case .z: "Z"
            case .minus: "MINUS"; case .plus: "PLUS"
            }
        }

        /// OpenBikeControl button IDs this Click button sends. Y sends pause and resume together,
        /// which suffer.online reads as "toggle pause".
        var openBikeControl: [UInt8] {
            switch self {
            case .plus, .down: [OBC.easier]
            case .b, .up: [OBC.harder]
            case .a, .right: [OBC.next]
            case .z, .left: [OBC.previous]
            case .y: [OBC.pause, OBC.resume]
            case .minus: [OBC.erg]
            }
        }
    }

    /// The pressed-button bitmap in a 0x23 frame, or nil for other frames.
    /// The frame comes from a Bluetooth device, so every length is checked against what's left:
    /// a hostile length (up to 2^64 − 1) must end the parse, never trap (security audit H1).
    static func pressed(_ frame: Data) -> UInt32? {
        let b = [UInt8](frame)
        guard b.first == 0x23 else { return nil }
        var i = 1
        func varint() -> UInt64? {
            var x: UInt64 = 0
            var shift: UInt64 = 0
            while i < b.count, shift < 64 {
                let c = b[i]; i += 1
                x |= UInt64(c & 0x7F) << shift
                if c < 0x80 { return x }
                shift += 7
            }
            return nil
        }
        func skip(_ n: UInt64) -> Bool {
            guard n <= UInt64(b.count - i) else { return false }
            i += Int(n)
            return true
        }
        while i < b.count {
            guard let tag = varint() else { return nil }
            switch tag & 7 {
            case 0:
                guard let value = varint() else { return nil }
                if tag >> 3 == 1 { return ~UInt32(truncatingIfNeeded: value) } // 0 = pressed
            case 1: guard skip(8) else { return nil }
            case 2: guard let length = varint(), skip(length) else { return nil }
            case 5: guard skip(4) else { return nil }
            default: return nil
            }
        }
        return nil
    }
}

/// OpenBikeControl (github.com/OpenBikeControl/openbikecontrol-protocol).
enum OBC {
    static let service = "d273f680-d548-419d-b9d1-fa0472345229"
    static let buttonState = "d273f681-d548-419d-b9d1-fa0472345229"
    static let haptic = "d273f682-d548-419d-b9d1-fa0472345229"
    static let appInfo = "d273f683-d548-419d-b9d1-fa0472345229"

    static let harder: UInt8 = 0x30, easier: UInt8 = 0x31, next: UInt8 = 0x32
    static let pause: UInt8 = 0x33, resume: UInt8 = 0x34, previous: UInt8 = 0x36, erg: UInt8 = 0x38
}

/// The virtual OpenBikeControl remote backed by the Click pods. BluetoothCore routes every operation on
/// `VirtualRemote.id` here. All state lives on the actor; core events arrive through one ordered stream.
actor VirtualRemote {
    static let shared = VirtualRemote()
    /// Fixed identifier, so a page's saved grant finds the remote again after a relaunch.
    static let id = UUID(uuidString: "E2B1E0C1-1CC0-4B1E-9A5E-000000000001")!
    static let name = "Zwift Click V2"
    static let serviceID = "vs0"
    static let buttonID = "vc1", hapticID = "vc2", appInfoID = "vc3"

    private final class Pod {
        let id: UUID
        var side: ZwiftClick.Side
        var syncRX: String?
        var async: String?
        var withoutResponse = true
        var ready = false
        var previous: UInt32 = 0
        var lastFrame = Date()
        var lastAck = Date.distantPast
        var resetAt: Date?
        init(id: UUID, side: ZwiftClick.Side) { self.id = id; self.side = side }
    }

    private enum Input {
        case sighted(Advertisement)
        case core(CoreEvent)
    }

    private var core: BluetoothCore { BluetoothCore.shared }
    private var pods: [UUID: Pod] = [:]
    private var connecting: Set<UUID> = []
    private var sides: [UUID: ZwiftClick.Side] = [:]
    private var wanted = false
    private(set) var pageConnected = false
    private var notifying = false
    private var held: Set<UInt32> = []
    private var lastValue = Data([0x01])
    private var scanToken: UUID?
    private var waiters: [CheckedContinuation<Void, Error>] = []
    private var keepalive: Task<Void, Never>?
    private var noPodsSince: Date?
    /// Pods the rider paired (security audit H1). Only these reconnect on their own; a new pod is
    /// adopted only while pairing is open, and only with Zwift's company ID (a name is easy to copy).
    private static let pairedKey = "ezble.click.pods.v1"
    private static let maxPods = 2
    private var paired: Set<UUID> = Set((UserDefaults.standard.stringArray(forKey: VirtualRemote.pairedKey) ?? []).compactMap(UUID.init))
    private var pairingUntil: Date?

    private let inputs: AsyncStream<Input>
    private let feed: AsyncStream<Input>.Continuation

    private init() {
        (inputs, feed) = AsyncStream.makeStream(of: Input.self)
        let feed = self.feed
        _ = BluetoothCore.shared.addListener { event in
            switch event {
            case .value, .disconnected: feed.yield(.core(event))
            default: break
            }
        }
        Task { await self.run() }
    }

    private func run() async {
        for await input in inputs {
            switch input {
            case .sighted(let advertisement): sighted(advertisement)
            case .core(let event): await handle(event)
            }
        }
    }

    // MARK: Page side (called by BluetoothCore)

    func connect() async throws {
        if pageConnected { return }
        wanted = true
        startScanning()
        startKeepalive()
        if pods.values.contains(where: \.ready) { pageConnected = true; return }
        core.log("click.connect", [:])
        try await withCheckedThrowingContinuation { continuation in
            waiters.append(continuation)
            Task {
                try? await Task.sleep(for: .seconds(10))
                self.timeoutWaiters()
            }
        }
        pageConnected = true
    }

    func disconnect() {
        core.log("click.disconnect", ["pods": pods.count])
        let hadPage = pageConnected
        wanted = false
        pageConnected = false
        notifying = false
        held = []
        keepalive?.cancel()
        keepalive = nil
        if let scanToken { core.removeScanner(scanToken) }
        scanToken = nil
        failWaiters(WebBluetoothError.network("Connection attempt was cancelled."))
        for pod in pods.values { core.disconnect(pod.id) }
        pods = [:]
        connecting = []
        if hadPage { core.emitVirtual(.disconnected(peripheral: Self.id)) }
    }

    func services(allowed: Set<String>, only uuid: String?) throws -> [[String: String]] {
        guard pageConnected else { throw WebBluetoothError.disconnected }
        guard allowed.contains(OBC.service), uuid == nil || uuid == OBC.service else {
            throw WebBluetoothError.notFound(uuid.map { "No Services matching UUID \($0) found in Device." } ?? "No Services found in device.")
        }
        return [["id": Self.serviceID, "uuid": OBC.service]]
    }

    func characteristics(service: String, only uuid: String?) throws -> [[String: Any]] {
        guard pageConnected else { throw WebBluetoothError.disconnected }
        guard service == Self.serviceID else {
            throw WebBluetoothError.invalidState("Service is no longer valid. Remember to retrieve the service again after reconnecting.")
        }
        func props(read: Bool = false, notify: Bool = false, write: Bool = false) -> [String: Bool] {
            ["broadcast": false, "read": read, "writeWithoutResponse": write, "write": write, "notify": notify,
             "indicate": false, "authenticatedSignedWrites": false, "reliableWrite": false, "writableAuxiliaries": false]
        }
        let all: [[String: Any]] = [
            ["id": Self.buttonID, "uuid": OBC.buttonState, "properties": props(read: true, notify: true)],
            ["id": Self.hapticID, "uuid": OBC.haptic, "properties": props(write: true)],
            ["id": Self.appInfoID, "uuid": OBC.appInfo, "properties": props(write: true)],
        ]
        let list = uuid.map { u in all.filter { $0["uuid"] as? String == u } } ?? all
        guard !list.isEmpty else { throw WebBluetoothError.notFound("No Characteristics matching UUID \(uuid ?? "") found in Service.") }
        return list
    }

    func read(_ characteristic: String) throws -> Data {
        guard pageConnected else { throw WebBluetoothError.disconnected }
        guard characteristic == Self.buttonID else { throw WebBluetoothError.notSupported("GATT operation not permitted.") }
        return lastValue
    }

    func write(_ characteristic: String, data: Data) throws {
        guard pageConnected else { throw WebBluetoothError.disconnected }
        switch characteristic {
        case Self.appInfoID: core.log("click.appInfo", ["bytes": data.count])
        case Self.hapticID: break // the Click V2 has no motor
        default: throw WebBluetoothError.notSupported("GATT operation not permitted.")
        }
    }

    func setNotify(_ characteristic: String, enabled: Bool) throws {
        guard pageConnected else { throw WebBluetoothError.disconnected }
        guard characteristic == Self.buttonID else { throw WebBluetoothError.notSupported("GATT operation not permitted.") }
        notifying = enabled
    }

    // MARK: Pods

    private func startScanning() {
        guard scanToken == nil else { return }
        let feed = self.feed
        scanToken = core.addScanner { advertisement in
            if ZwiftClick.isClick(advertisement) { feed.yield(.sighted(advertisement)) }
        }
    }

    private func sighted(_ advertisement: Advertisement) {
        let id = advertisement.peripheral
        let known = paired.contains(id)
        // Unpaired: only with Zwift's company ID, and only while pairing is open (first use counts).
        guard known || (advertisement.companyID == ZwiftClick.companyID && pairingOpen) else { return }
        let side = ZwiftClick.side(advertisement)
        if side != .unknown { sides[id] = side }
        guard wanted, pods[id] == nil, !connecting.contains(id),
              pods.count + connecting.count < Self.maxPods else { return }
        connecting.insert(id)
        Task { await self.connectPod(id) }
    }

    /// Open while the rider has just picked the remote in a device chooser, or before any pod was ever paired.
    private var pairingOpen: Bool {
        paired.isEmpty || (pairingUntil.map { $0 > Date() } ?? false)
    }

    /// The rider picked "Zwift Click V2" in a chooser: new pods may pair for the next minute.
    func openPairing() {
        pairingUntil = Date().addingTimeInterval(60)
        core.log("click.pairing", [:])
    }

    private func remember(_ id: UUID) {
        guard !paired.contains(id) else { return }
        paired.insert(id)
        if paired.count > 4, let old = paired.first(where: { pods[$0] == nil }) { paired.remove(old) } // a replaced pair, at most
        UserDefaults.standard.set(paired.map(\.uuidString), forKey: Self.pairedKey)
    }

    private func connectPod(_ id: UUID) async {
        defer { connecting.remove(id) }
        let side = sides[id] ?? .unknown
        do {
            try await core.connect(id)
            // The Click V2's characteristics sit under Zwift's own service (not the one the Click v1
            // used), so like zwiftboard, look through every service for them.
            var characteristics: [[String: Any]] = []
            for service in try await core.allServices(id) {
                guard let sid = service["id"] else { continue }
                characteristics += (try? await core.characteristics(id, service: sid, only: nil)) ?? []
            }
            core.log("click.pod.gatt", ["side": side.rawValue, "characteristics": characteristics.compactMap { ($0["uuid"] as? String)?.prefix(8) }.joined(separator: ",")])
            func find(_ uuid: CBUUID) -> [String: Any]? {
                characteristics.first { $0["uuid"] as? String == BLEUUID.canonical(uuid) }
            }
            guard let async = find(ZwiftClick.asyncUUID)?["id"] as? String,
                  let rx = find(ZwiftClick.syncRXUUID) else { throw WebBluetoothError.notFound("No Zwift characteristics") }
            let pod = Pod(id: id, side: side)
            pod.async = async
            pod.syncRX = rx["id"] as? String
            pod.withoutResponse = (rx["properties"] as? [String: Bool])?["writeWithoutResponse"] ?? false
            pods[id] = pod
            try await core.setNotify(id, characteristic: async, enabled: true)
            if let tx = find(ZwiftClick.syncTXUUID)?["id"] as? String {
                try? await core.setNotify(id, characteristic: tx, enabled: true)
            }
            for frame in ZwiftClick.activation {
                try await send(frame, to: pod)
                try await Task.sleep(for: .milliseconds(100))
            }
            guard wanted, pods[id] === pod else { core.disconnect(id); return }
            pod.ready = true
            remember(id)
            pod.lastFrame = Date()
            noPodsSince = nil
            core.log("click.pod.ready", ["side": side.rawValue])
            resumeWaiters()
        } catch {
            core.log("click.pod.failed", ["side": side.rawValue, "error": "\(error)"])
            pods[id] = nil
            core.disconnect(id)
        }
    }

    private func send(_ data: Data, to pod: Pod) async throws {
        guard let rx = pod.syncRX else { return }
        try await core.write(pod.id, characteristic: rx, data: data, withResponse: !pod.withoutResponse)
    }

    private func handle(_ event: CoreEvent) async {
        switch event {
        case .value(let peripheral, let characteristic, let data):
            guard let pod = pods[peripheral], characteristic == pod.async, !data.isEmpty else { return }
            pod.lastFrame = Date()
            #if DEBUG
            if data.first != 0x23 { core.log("click.frame", ["side": pod.side.rawValue, "hex": data.hexString]) }
            #endif
            if data.count > 1, data[data.startIndex] == 0xFF, data[data.startIndex + 1] == 0x03 {
                pod.lastAck = Date()
                try? await send(ZwiftClick.ack, to: pod)
            } else if let pressed = ZwiftClick.pressed(data) {
                buttons(pressed, from: pod)
            }
        case .disconnected(let peripheral):
            guard let pod = pods.removeValue(forKey: peripheral) else { return }
            core.log("click.pod.lost", ["side": pod.side.rawValue])
            if !pods.values.contains(where: \.ready) {
                noPodsSince = noPodsSince ?? Date()
                release(all: true)
            }
        default:
            break
        }
    }

    /// Edge-triggered: the right pod's presses arrive on both pods' streams, so a button already held
    /// is not pressed again, and only the first release counts.
    private func buttons(_ pressed: UInt32, from pod: Pod) {
        let changed = pressed ^ pod.previous
        pod.previous = pressed
        var frame: [UInt8] = [0x01]
        for button in ZwiftClick.Button.allCases where changed & button.rawValue != 0 {
            let down = pressed & button.rawValue != 0
            if down {
                guard held.insert(button.rawValue).inserted else { continue }
            } else {
                guard held.remove(button.rawValue) != nil else { continue }
            }
            core.log("click.button", ["button": button.name, "pressed": down, "side": pod.side.rawValue])
            for id in button.openBikeControl { frame += [id, down ? 0x01 : 0x00] }
        }
        notify(frame)
    }

    private func release(all: Bool) {
        guard !held.isEmpty else { return }
        var frame: [UInt8] = [0x01]
        for raw in held { ZwiftClick.Button(rawValue: raw)?.openBikeControl.forEach { frame += [$0, 0x00] } }
        held = []
        notify(frame)
    }

    private func notify(_ frame: [UInt8]) {
        guard frame.count > 1 else { return }
        lastValue = Data(frame)
        guard pageConnected, notifying else { return }
        core.emitVirtual(.value(peripheral: Self.id, characteristic: Self.buttonID, data: lastValue))
    }

    /// Every 3 s per pod: "RideOn", or the ff 04 00 ack every 15 s, or the scheduled 0x18 reboot after
    /// 55 s of silence. A pod still silent 15 s after its reboot is dropped and found again by the scan.
    /// With no pod for 60 s, the page is told the remote disconnected.
    private func startKeepalive() {
        guard keepalive == nil else { return }
        keepalive = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                await self.tick()
            }
        }
    }

    private func tick() async {
        let now = Date()
        // The pods are a pair: the left one streams status every few seconds and carries the right
        // one's link, while an idle right pod sends nothing. So silence is judged for the pair, and a
        // pod is rebooted only when neither has spoken for 55 s (a lone right pod).
        let pairLastFrame = pods.values.filter(\.ready).map(\.lastFrame).max() ?? now
        for pod in pods.values where pod.ready {
            do {
                if let resetAt = pod.resetAt {
                    if pod.lastFrame < resetAt, now.timeIntervalSince(resetAt) > 15 {
                        core.log("click.pod.recycle", ["side": pod.side.rawValue])
                        core.disconnect(pod.id)
                        continue
                    }
                } else if now.timeIntervalSince(pairLastFrame) > 55 {
                    core.log("click.pod.reboot", ["side": pod.side.rawValue])
                    pod.resetAt = now
                    try await send(ZwiftClick.reset, to: pod)
                    continue
                }
                if now.timeIntervalSince(pod.lastAck) >= 15 {
                    pod.lastAck = now
                    try await send(ZwiftClick.ack, to: pod)
                } else {
                    try await send(ZwiftClick.rideOn, to: pod)
                }
            } catch {
                core.disconnect(pod.id)
            }
        }
        if pageConnected, let since = noPodsSince, now.timeIntervalSince(since) > 60 {
            core.log("click.gone", [:])
            disconnect()
        }
    }

    private func resumeWaiters() {
        let list = waiters
        waiters = []
        list.forEach { $0.resume() }
    }

    private func failWaiters(_ error: Error) {
        let list = waiters
        waiters = []
        list.forEach { $0.resume(throwing: error) }
    }

    private func timeoutWaiters() {
        guard !waiters.isEmpty, !pageConnected else { return }
        core.log("click.connect.timeout", [:])
        failWaiters(WebBluetoothError.network("Zwift Click not found. Switch both controllers on and press a button to wake them."))
        disconnect()
    }
}
