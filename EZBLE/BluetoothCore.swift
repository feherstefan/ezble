import Foundation
import CoreBluetooth

/// An error in Web Bluetooth terms. The page turns "NotFoundError: message" into a DOMException (BLE-05).
struct WebBluetoothError: Error, CustomStringConvertible {
    let name: String
    let message: String

    var description: String { "\(name): \(message)" }

    static func notFound(_ m: String) -> Self { .init(name: "NotFoundError", message: m) }
    static func network(_ m: String) -> Self { .init(name: "NetworkError", message: m) }
    static func notSupported(_ m: String) -> Self { .init(name: "NotSupportedError", message: m) }
    static func invalidState(_ m: String) -> Self { .init(name: "InvalidStateError", message: m) }
    static func security(_ m: String) -> Self { .init(name: "SecurityError", message: m) }
    static func notAllowed(_ m: String) -> Self { .init(name: "NotAllowedError", message: m) }
    static func timeout(_ m: String) -> Self { .init(name: "TimeoutError", message: m) }
    static func type(_ m: String) -> Self { .init(name: "TypeError", message: m) }
    static func quota(_ m: String) -> Self { .init(name: "QuotaExceededError", message: m) }

    static let disconnected = network("GATT Server is disconnected. Cannot perform GATT operations. (Re)connect first with `device.gatt.connect`.")

    /// Maps a CoreBluetooth error, keeping its code in the message.
    static func from(_ error: Error, _ operation: String) -> Self {
        if let own = error as? WebBluetoothError { return own }
        let ns = error as NSError
        let detail = "\(ns.localizedDescription) (\(ns.domain == CBATTErrorDomain ? "CBATTError" : ns.domain == CBErrorDomain ? "CBError" : ns.domain) \(ns.code))"
        if ns.domain == CBATTErrorDomain, let code = CBATTError.Code(rawValue: ns.code) {
            switch code {
            case .readNotPermitted, .writeNotPermitted, .requestNotSupported:
                return notSupported("GATT operation not permitted. \(detail)")
            case .insufficientAuthentication, .insufficientAuthorization, .insufficientEncryption, .insufficientEncryptionKeySize:
                return security("GATT operation not authorized. \(detail)")
            case .invalidAttributeValueLength:
                return .init(name: "InvalidModificationError", message: "GATT value has the wrong length. \(detail)")
            default:
                break
            }
        }
        return network("\(operation) failed: \(detail)")
    }
}

enum BLEUUID {
    static let baseSuffix = "-0000-1000-8000-00805f9b34fb"

    /// Full lowercase 128-bit form, as Web Bluetooth reports it.
    static func canonical(_ uuid: CBUUID) -> String { canonical(uuid.uuidString) }

    static func canonical(_ text: String) -> String {
        let lower = text.lowercased()
        switch lower.count {
        case 4: return "0000" + lower + baseSuffix
        case 8: return lower + baseSuffix
        default: return lower
        }
    }

    static func short(_ uuid: CBUUID) -> String { uuid.uuidString.count == 4 ? uuid.uuidString.lowercased() : String(uuid.uuidString.prefix(8)).lowercased() }
}

struct Advertisement {
    let peripheral: UUID
    let name: String?
    let services: Set<String>
    let rssi: Int?
    var txPower: Int? = nil
    var manufacturerData: Data? = nil
    /// Native Scanner extras: whether the advertisement accepts connections, and service data by UUID.
    var connectable: Bool? = nil
    var serviceData: [String: Data] = [:]

    /// Bluetooth SIG company ID: the first two bytes of manufacturer data, little-endian.
    var companyID: UInt16? {
        guard let data = manufacturerData, data.count >= 2 else { return nil }
        return UInt16(data[data.startIndex]) | UInt16(data[data.startIndex + 1]) << 8
    }
}

/// What a saved device looked like when it was picked. CoreBluetooth identifiers of unpaired
/// peripherals can change after a reboot or iOS update (PP-03), so this finds it again.
struct Fingerprint: Codable, Equatable {
    var name: String?
    var services: [String]
    var company: UInt16?

    init(_ advertisement: Advertisement) {
        name = advertisement.name
        services = advertisement.services.sorted()
        company = advertisement.companyID
    }

    /// Names usually carry a serial suffix (VANRYSEL-HT-f695, KICKR CORE 1A2B), so an exact name match
    /// plus the same maker is a strong signal. No name, no match. A saved maker must be advertised, and
    /// when both list services they must share one (security audit M2: a copied name alone isn't enough).
    /// Names can still be copied, so callers only move to a new identifier when the old one has gone quiet.
    func matches(_ advertisement: Advertisement) -> Bool {
        guard let name, !name.isEmpty, advertisement.name == name else { return false }
        if let company, advertisement.companyID != company { return false }
        if !services.isEmpty, !advertisement.services.isEmpty, advertisement.services.isDisjoint(with: services) { return false }
        return true
    }
}

enum CoreEvent {
    case value(peripheral: UUID, characteristic: String, data: Data)
    case disconnected(peripheral: UUID)
    case availability(Bool)
    case log(String, [String: Any])
}

/// One GATT request waiting for its CoreBluetooth callback.
final class GattOp {
    enum Kind {
        case discoverServices([CBUUID])
        case discoverCharacteristics(CBService)
        case read(CBCharacteristic)
        case write(CBCharacteristic, Data)
        case notify(CBCharacteristic, Bool)
        case discoverDescriptors(CBCharacteristic)
        case readDescriptor(CBDescriptor)
        case readRSSI
    }

    let kind: Kind
    let completion: (Result<Data?, Error>) -> Void
    var started = Date()
    var timers: [DispatchWorkItem] = []

    init(_ kind: Kind, completion: @escaping (Result<Data?, Error>) -> Void) {
        self.kind = kind
        self.completion = completion
    }

    /// BLE-09: discovery 5 s. BLE-10: notifications 3 s. BLE-13: everything else 10 s.
    var limit: TimeInterval {
        switch kind {
        case .discoverServices, .discoverCharacteristics, .discoverDescriptors: return 5
        case .readDescriptor, .readRSSI: return 5
        case .notify: return 3
        case .read, .write: return 10
        }
    }

    var label: String {
        switch kind {
        case .discoverServices: return "discover services"
        case .discoverCharacteristics(let s): return "discover characteristics \(BLEUUID.short(s.uuid))"
        case .read(let c): return "read \(BLEUUID.short(c.uuid))"
        case .write(let c, let d): return "write \(BLEUUID.short(c.uuid)) [\(d.hexString)]"
        case .notify(let c, let on): return "\(on ? "start" : "stop") notifications \(BLEUUID.short(c.uuid))"
        case .discoverDescriptors(let c): return "discover descriptors \(BLEUUID.short(c.uuid))"
        case .readDescriptor(let d): return "read descriptor \(BLEUUID.short(d.uuid))"
        case .readRSSI: return "read RSSI"
        }
    }
}

/// Everything about one peripheral, touched only on the core queue.
final class PeripheralLink {
    let peripheral: CBPeripheral
    /// True between didConnect and the matching disconnect.
    var established = false
    var connectWaiters: [(Result<Void, Error>) -> Void] = []
    var connectDeadline: DispatchWorkItem?
    var connectStarted = Date()
    var discoveredServiceUUIDs: Set<CBUUID> = []
    var discoveredCharacteristics: Set<ObjectIdentifier> = []
    /// BLE-13: reads, writes with response and CCCD changes run one at a time, in call order.
    var ops: [GattOp] = []
    var current: GattOp?
    /// BLE-12: writes without response wait here for `canSendWriteWithoutResponse`.
    var unacknowledgedWrites: [(CBCharacteristic, Data, (Result<Void, Error>) -> Void)] = []

    private var objects: [String: AnyObject] = [:]
    private var ids: [ObjectIdentifier: String] = [:]
    private var counter = 0

    init(_ peripheral: CBPeripheral) { self.peripheral = peripheral }

    var name: String { peripheral.name ?? String(peripheral.identifier.uuidString.prefix(8)) }

    /// Page-facing ids for services and characteristics. Never reused, so objects from an
    /// old connection fail cleanly instead of reaching the new one (BLE-10).
    func id(for object: AnyObject, prefix: String) -> String {
        if let existing = ids[ObjectIdentifier(object)] { return existing }
        counter += 1
        let new = "\(prefix)\(counter)"
        ids[ObjectIdentifier(object)] = new
        objects[new] = object
        return new
    }

    func service(_ id: String) -> CBService? { objects[id] as? CBService }
    func characteristic(_ id: String) -> CBCharacteristic? { objects[id] as? CBCharacteristic }
    func descriptor(_ id: String) -> CBDescriptor? { objects[id] as? CBDescriptor }
    var lastRSSI: Int?

    func resetGatt() {
        discoveredServiceUUIDs = []
        discoveredCharacteristics = []
        objects = [:]
        ids = [:]
    }
}

/// CoreBluetooth on its own serial queue (PERF-02). All state is confined to `queue`;
/// the async methods hop onto it and back.
final class BluetoothCore: NSObject, @unchecked Sendable {
    /// One core for the whole app: every web view's bridge shares it, so there is one
    /// CBCentralManager, one scan and one link per peripheral.
    static let shared = BluetoothCore()

    let queue = DispatchQueue(label: "online.ezble.bluetooth", qos: .userInitiated)

    /// Event listeners (one per bridge). Called on `queue`.
    private var listeners: [UUID: (CoreEvent) -> Void] = [:]

    func addListener(_ listener: @escaping (CoreEvent) -> Void) -> UUID {
        let token = UUID()
        queue.async { self.listeners[token] = listener }
        return token
    }

    private func emit(_ event: CoreEvent) {
        if case .log(let name, let fields) = event { WebBluetoothBridge.log("\(name) \(fields)") }
        for listener in listeners.values { listener(event) }
    }

    private var central: CBCentralManager?
    private var stateWaiters: [() -> Void] = []
    private var known: [UUID: CBPeripheral] = [:]
    private var links: [UUID: PeripheralLink] = [:]
    private var lastSeen: [UUID: Date] = [:]
    private var systemConnected: Set<UUID> = []
    /// BLE-16: one CoreBluetooth scan shared by the device list, advertisement watchers and lookups.
    private var scanners: [UUID: (Advertisement) -> Void] = [:]
    private var scanning = false

    // MARK: Plumbing

    private func onQueue<T>(_ body: @escaping (@escaping (Result<T, Error>) -> Void) -> Void) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { body { continuation.resume(with: $0) } }
        }
    }

    /// Events from the virtual Zwift Click remote (ZwiftClick.swift), delivered like real ones.
    func emitVirtual(_ event: CoreEvent) { queue.async { self.emit(event) } }

    /// Safe from any thread: hops onto the core queue.
    func log(_ event: String, _ fields: [String: Any] = [:]) { queue.async { self.emit(.log(event, fields)) } }

    /// Created lazily so the Bluetooth permission prompt appears only when a page asks for a device (PP-01).
    private func ensureCentral() -> CBCentralManager {
        if let central { return central }
        let made = CBCentralManager(delegate: self, queue: queue, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        central = made
        log("manager.created", ["authorization": Self.name(CBManager.authorization)])
        return made
    }

    private func whenStateKnown(_ action: @escaping () -> Void) {
        let central = ensureCentral()
        if central.state == .unknown || central.state == .resetting {
            stateWaiters.append(action)
        } else {
            action()
        }
    }

    private func peripheral(_ id: UUID) -> CBPeripheral? {
        if let known = known[id] { return known }
        if let found = central?.retrievePeripherals(withIdentifiers: [id]).first {
            known[id] = found
            return found
        }
        return nil
    }

    private func link(for peripheral: CBPeripheral) -> PeripheralLink {
        if let existing = links[peripheral.identifier] { return existing }
        let new = PeripheralLink(peripheral)
        peripheral.delegate = self
        links[peripheral.identifier] = new
        return new
    }

    private func establishedLink<T>(_ id: UUID, _ done: (Result<T, Error>) -> Void) -> PeripheralLink? {
        guard let link = links[id], link.established else {
            done(.failure(WebBluetoothError.disconnected))
            return nil
        }
        return link
    }

    private func characteristic<T>(_ link: PeripheralLink, _ id: String, _ done: (Result<T, Error>) -> Void) -> CBCharacteristic? {
        guard let characteristic = link.characteristic(id) else {
            done(.failure(WebBluetoothError.invalidState("Characteristic is no longer valid. Remember to retrieve the characteristic again after reconnecting.")))
            return nil
        }
        return characteristic
    }

    // MARK: Adapter state

    /// getAvailability(): answers without the permission prompt when permission hasn't been asked yet.
    func availability() async -> Bool {
        switch CBManager.authorization {
        case .notDetermined: return true
        case .denied, .restricted: return false
        default: break
        }
        let result: Bool? = try? await onQueue { done in
            self.whenStateKnown { done(.success(self.central?.state == .poweredOn)) }
        }
        return result ?? false
    }

    func ensurePoweredOn() async throws {
        let _: Void = try await onQueue { done in
            self.whenStateKnown {
                if self.central?.state == .poweredOn {
                    done(.success(()))
                } else {
                    done(.failure(WebBluetoothError.notFound("Bluetooth adapter not available.")))
                }
            }
        }
    }

    // MARK: Scanning

    /// Adds a consumer of the shared scan. The handler runs on the core queue for every advertisement,
    /// so it should filter before hopping elsewhere. Returns a token for `removeScanner`.
    func addScanner(_ handler: @escaping (Advertisement) -> Void) -> UUID {
        let token = UUID()
        queue.async {
            _ = self.ensureCentral()
            self.scanners[token] = handler
            self.updateScan()
        }
        return token
    }

    func removeScanner(_ token: UUID) {
        queue.async {
            guard self.scanners.removeValue(forKey: token) != nil else { return }
            self.updateScan()
        }
    }

    /// Scans only while someone listens (PERF-05). Duplicates are on so RSSI updates and a trainer
    /// waking up are seen; consumers throttle what they pass on.
    private func updateScan() {
        guard let central else { return }
        let wanted = !scanners.isEmpty && central.state == .poweredOn
        if wanted && !scanning {
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
            scanning = true
            log("scan.start", ["consumers": scanners.count])
        } else if !wanted && scanning {
            if central.state == .poweredOn { central.stopScan() }
            scanning = false
            log("scan.stop")
        }
    }

    /// Heard in the last `seconds`, or connected. Call on the core queue (scanner handlers run there).
    func isPresent(_ id: UUID, within seconds: TimeInterval = 30) -> Bool {
        dispatchPrecondition(condition: .onQueue(queue))
        if links[id]?.established == true || systemConnected.contains(id) { return true }
        return lastSeen[id].map { Date().timeIntervalSince($0) < seconds } ?? false
    }

    /// PP-03: finds the peripheral for a saved device. Uses the saved identifier when the device was heard
    /// recently or is connected to the iPhone; otherwise scans up to 3 s for that identifier or, failing that,
    /// a single device with the same fingerprint. Two equal matches are never resolved by guessing.
    func resolve(_ id: UUID, fingerprint: Fingerprint?) async -> UUID? {
        if id == VirtualRemote.id { return id } // connect looks for the Click itself
        return await withCheckedContinuation { continuation in
            queue.async {
                self.whenStateKnown {
                    guard let central = self.central, central.state == .poweredOn else {
                        continuation.resume(returning: nil)
                        return
                    }
                    let fresh = self.lastSeen[id].map { Date().timeIntervalSince($0) < 10 } ?? false
                    if fresh || self.systemConnected.contains(id) || self.links[id]?.established == true {
                        continuation.resume(returning: id)
                        return
                    }
                    if let fingerprint, !fingerprint.services.isEmpty {
                        let connected = central.retrieveConnectedPeripherals(withServices: fingerprint.services.map { CBUUID(string: $0) })
                        for peripheral in connected { self.known[peripheral.identifier] = peripheral }
                        if connected.contains(where: { $0.identifier == id }) {
                            self.systemConnected.insert(id)
                            continuation.resume(returning: id)
                            return
                        }
                        let named = connected.filter { $0.name != nil && $0.name == fingerprint.name }
                        if named.count == 1 {
                            self.systemConnected.insert(named[0].identifier)
                            self.log("resolve.connected", ["name": fingerprint.name ?? ""])
                            continuation.resume(returning: named[0].identifier)
                            return
                        }
                    }
                    self.scanFor(id, fingerprint: fingerprint) { continuation.resume(returning: $0) }
                }
            }
        }
    }

    private func scanFor(_ id: UUID, fingerprint: Fingerprint?, done: @escaping (UUID?) -> Void) {
        let token = UUID()
        var matches: Set<UUID> = []
        var finished = false
        let finish: (UUID?) -> Void = { result in
            guard !finished else { return }
            finished = true
            self.scanners[token] = nil
            self.updateScan()
            done(result)
        }
        scanners[token] = { advertisement in
            if advertisement.peripheral == id {
                finish(id)
            } else if fingerprint?.matches(advertisement) == true {
                matches.insert(advertisement.peripheral)
            }
        }
        updateScan()
        queue.asyncAfter(deadline: .now() + 3) {
            if matches.count == 1, let match = matches.first {
                self.log("resolve.fingerprint", ["name": fingerprint?.name ?? "", "from": id.uuidString, "to": match.uuidString])
                finish(match)
            } else {
                if matches.count > 1 { self.log("resolve.ambiguous", ["name": fingerprint?.name ?? "", "matches": matches.count]) }
                // Not heard: still try the saved identifier, the connect deadline handles the rest.
                finish(self.peripheral(id) != nil ? id : nil)
            }
        }
    }

    /// Devices already connected to this iPhone by iOS or another app. They don't advertise (PP-06).
    func connectedPeripherals(services: [CBUUID]) async -> [Advertisement] {
        let result: [Advertisement]? = try? await onQueue { done in
            guard let central = self.central, central.state == .poweredOn, !services.isEmpty else {
                done(.success([]))
                return
            }
            let found = central.retrieveConnectedPeripherals(withServices: services)
            for peripheral in found {
                self.known[peripheral.identifier] = peripheral
                self.systemConnected.insert(peripheral.identifier)
            }
            done(.success(found.map { Advertisement(peripheral: $0.identifier, name: $0.name, services: [], rssi: nil) }))
        }
        return result ?? []
    }

    // MARK: Connections

    /// BLE-08: CoreBluetooth waits forever, so connect gets a deadline: 8 s for a device heard
    /// in the last 3 s or already connected to the iPhone, 5 s otherwise.
    func connect(_ id: UUID) async throws {
        try await ensurePoweredOn()
        if id == VirtualRemote.id { return try await VirtualRemote.shared.connect() }
        let _: Void = try await onQueue { done in
            guard let central = self.central, let peripheral = self.peripheral(id) else {
                done(.failure(WebBluetoothError.network("Bluetooth Device is no longer in range.")))
                return
            }
            let link = self.link(for: peripheral)
            if link.established && peripheral.state == .connected {
                done(.success(()))
                return
            }
            link.connectWaiters.append(done)
            guard link.connectWaiters.count == 1 else { return } // already connecting

            let recentlySeen = self.lastSeen[id].map { Date().timeIntervalSince($0) < 3 } ?? false
            let limit: TimeInterval = recentlySeen || self.systemConnected.contains(id) ? 8 : 5
            link.connectStarted = Date()
            self.log("connect", ["device": link.name, "limit_s": limit, "recentlySeen": recentlySeen])
            central.connect(peripheral)

            let deadline = DispatchWorkItem { [weak link] in
                guard let link, !link.connectWaiters.isEmpty else { return }
                self.central?.cancelPeripheralConnection(link.peripheral)
                self.log("connect.timeout", ["device": link.name, "limit_s": limit])
                self.finishConnect(link, .failure(WebBluetoothError.network("Connection attempt failed: no answer within \(Int(limit)) s.")))
            }
            link.connectDeadline = deadline
            self.queue.asyncAfter(deadline: .now() + limit, execute: deadline)
        }
    }

    private func finishConnect(_ link: PeripheralLink, _ result: Result<Void, Error>) {
        link.connectDeadline?.cancel()
        link.connectDeadline = nil
        let waiting = link.connectWaiters
        link.connectWaiters = []
        waiting.forEach { $0(result) }
    }

    func disconnect(_ id: UUID) {
        if id == VirtualRemote.id { Task { await VirtualRemote.shared.disconnect() }; return }
        queue.async {
            guard let link = self.links[id] else { return }
            self.log("disconnect.request", ["device": link.name])
            if !link.connectWaiters.isEmpty {
                self.finishConnect(link, .failure(WebBluetoothError.network("Connection attempt was cancelled.")))
            }
            if link.peripheral.state != .disconnected {
                self.central?.cancelPeripheralConnection(link.peripheral)
            }
        }
    }

    /// Fails everything pending on a link that just went away. Fires `disconnected` only for a link
    /// that had been established, never for a failed attempt (BLE-07).
    private func dropLink(_ link: PeripheralLink) {
        let wasEstablished = link.established
        link.established = false
        if !link.connectWaiters.isEmpty {
            finishConnect(link, .failure(WebBluetoothError.network("Connection attempt failed.")))
        }
        let error = WebBluetoothError.disconnected
        if let op = link.current {
            op.timers.forEach { $0.cancel() }
            link.current = nil
            op.completion(.failure(error))
        }
        let queued = link.ops
        link.ops = []
        queued.forEach { $0.completion(.failure(error)) }
        let writes = link.unacknowledgedWrites
        link.unacknowledgedWrites = []
        writes.forEach { $0.2(.failure(error)) }
        link.resetGatt()
        if wasEstablished { emit(.disconnected(peripheral: link.peripheral.identifier)) }
    }

    // MARK: GATT

    /// Only the services this site may use are discovered and returned (BLE-03, BLE-09).
    func services(_ id: UUID, allowed: Set<String>, only uuid: String?) async throws -> [[String: String]] {
        if id == VirtualRemote.id { return try await VirtualRemote.shared.services(allowed: allowed, only: uuid) }
        return try await onQueue { done in
            guard let link = self.establishedLink(id, done) else { return }
            let wanted = Set(allowed.map { CBUUID(string: $0) })
            let finish = {
                var list = (link.peripheral.services ?? []).filter { allowed.contains(BLEUUID.canonical($0.uuid)) }
                if let uuid { list = list.filter { BLEUUID.canonical($0.uuid) == uuid } }
                guard !list.isEmpty else {
                    done(.failure(WebBluetoothError.notFound(uuid.map { "No Services matching UUID \($0) found in Device." } ?? "No Services found in device.")))
                    return
                }
                done(.success(list.map { ["id": link.id(for: $0, prefix: "s"), "uuid": BLEUUID.canonical($0.uuid)] }))
            }
            guard !wanted.isEmpty else {
                done(.failure(WebBluetoothError.notFound("No Services found in device.")))
                return
            }
            if wanted.isSubset(of: link.discoveredServiceUUIDs) {
                finish()
                return
            }
            self.enqueue(link, GattOp(.discoverServices(Array(wanted))) { result in
                if case .failure(let error) = result { done(.failure(error)); return }
                link.discoveredServiceUUIDs.formUnion(wanted)
                finish()
            })
        }
    }

    /// Native use only (the Zwift Click): every service, unfiltered. Pages always go through `services`,
    /// which only discovers what the site may use.
    func allServices(_ id: UUID) async throws -> [[String: String]] {
        try await onQueue { done in
            guard let link = self.establishedLink(id, done) else { return }
            self.enqueue(link, GattOp(.discoverServices([])) { result in
                if case .failure(let error) = result { done(.failure(error)); return }
                let list = link.peripheral.services ?? []
                link.discoveredServiceUUIDs.formUnion(list.map(\.uuid))
                done(.success(list.map { ["id": link.id(for: $0, prefix: "s"), "uuid": BLEUUID.canonical($0.uuid)] }))
            })
        }
    }

    /// The service UUID a page-facing service or characteristic id belongs to on this link. Ids are
    /// shared by everyone using the link (pages, the Scanner, the Click), so the bridge checks this
    /// against the site's granted services before every operation (security audit M1).
    func serviceUUID(_ id: UUID, service: String? = nil, characteristic: String? = nil) async -> String? {
        if id == VirtualRemote.id {
            let ids: Set<String> = [VirtualRemote.serviceID, VirtualRemote.buttonID, VirtualRemote.hapticID, VirtualRemote.appInfoID]
            return (service ?? characteristic).flatMap { ids.contains($0) ? OBC.service : nil }
        }
        return await withCheckedContinuation { continuation in
            queue.async {
                let link = self.links[id]
                let found = characteristic.flatMap { link?.characteristic($0)?.service } ?? service.flatMap { link?.service($0) }
                continuation.resume(returning: found.map { BLEUUID.canonical($0.uuid) })
            }
        }
    }

    func characteristics(_ id: UUID, service serviceID: String, only uuid: String?) async throws -> [[String: Any]] {
        if id == VirtualRemote.id { return try await VirtualRemote.shared.characteristics(service: serviceID, only: uuid) }
        return try await onQueue { done in
            guard let link = self.establishedLink(id, done) else { return }
            guard let service = link.service(serviceID) else {
                done(.failure(WebBluetoothError.invalidState("Service is no longer valid. Remember to retrieve the service again after reconnecting.")))
                return
            }
            let finish = {
                var list = service.characteristics ?? []
                if let uuid { list = list.filter { BLEUUID.canonical($0.uuid) == uuid } }
                guard !list.isEmpty else {
                    done(.failure(WebBluetoothError.notFound(uuid.map { "No Characteristics matching UUID \($0) found in Service." } ?? "No Characteristics found in service.")))
                    return
                }
                done(.success(list.map {
                    [
                        "id": link.id(for: $0, prefix: "c"),
                        "uuid": BLEUUID.canonical($0.uuid),
                        "properties": Self.properties($0.properties),
                    ] as [String: Any]
                }))
            }
            if link.discoveredCharacteristics.contains(ObjectIdentifier(service)) {
                finish()
                return
            }
            self.enqueue(link, GattOp(.discoverCharacteristics(service)) { result in
                if case .failure(let error) = result { done(.failure(error)); return }
                link.discoveredCharacteristics.insert(ObjectIdentifier(service))
                finish()
            })
        }
    }

    func read(_ id: UUID, characteristic characteristicID: String) async throws -> Data {
        if id == VirtualRemote.id { return try await VirtualRemote.shared.read(characteristicID) }
        return try await onQueue { done in
            guard let link = self.establishedLink(id, done),
                  let characteristic = self.characteristic(link, characteristicID, done) else { return }
            guard characteristic.properties.contains(.read) else {
                done(.failure(WebBluetoothError.notSupported("GATT operation not permitted.")))
                return
            }
            self.enqueue(link, GattOp(.read(characteristic)) { result in done(result.map { $0 ?? Data() }) })
        }
    }

    /// `withResponse` nil = legacy writeValue(): with response when the characteristic supports it.
    func write(_ id: UUID, characteristic characteristicID: String, data: Data, withResponse: Bool?) async throws {
        if id == VirtualRemote.id { return try await VirtualRemote.shared.write(characteristicID, data: data) }
        let _: Void = try await onQueue { done in
            guard let link = self.establishedLink(id, done),
                  let characteristic = self.characteristic(link, characteristicID, done) else { return }
            let props = characteristic.properties
            if characteristic.uuid == TelemetryDecoder.controlPoint, let command = TelemetryDecoder.controlPoint(data) {
                switch command {
                case .target(let watts): Task { @MainActor in LiveTelemetry.shared.setTarget(watts) }
                case .simulation, .reset: Task { @MainActor in LiveTelemetry.shared.setTarget(nil) }
                case .other: break
                }
            }
            if withResponse ?? props.contains(.write) {
                guard props.contains(.write) else {
                    done(.failure(WebBluetoothError.notSupported("GATT operation not permitted.")))
                    return
                }
                self.enqueue(link, GattOp(.write(characteristic, data)) { result in done(result.map { _ in () }) })
            } else {
                guard props.contains(.writeWithoutResponse) else {
                    done(.failure(WebBluetoothError.notSupported("GATT operation not permitted.")))
                    return
                }
                link.unacknowledgedWrites.append((characteristic, data, done))
                self.drainWrites(link)
            }
        }
    }

    func setNotify(_ id: UUID, characteristic characteristicID: String, enabled: Bool) async throws {
        if id == VirtualRemote.id { return try await VirtualRemote.shared.setNotify(characteristicID, enabled: enabled) }
        let _: Void = try await onQueue { done in
            guard let link = self.establishedLink(id, done),
                  let characteristic = self.characteristic(link, characteristicID, done) else { return }
            guard characteristic.properties.contains(.notify) || characteristic.properties.contains(.indicate) else {
                done(.failure(WebBluetoothError.notSupported("GATT operation not permitted.")))
                return
            }
            self.enqueue(link, GattOp(.notify(characteristic, enabled)) { result in done(result.map { _ in () }) })
        }
    }

    // MARK: Native Scanner (not exposed to pages)

    /// Peripherals with a live link right now, whoever opened it (a page or the Scanner).
    func establishedPeripherals() async -> Set<UUID> {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: Set(self.links.values.filter(\.established).map { $0.peripheral.identifier })) }
        }
    }

    func managerState() async -> CBManagerState {
        await withCheckedContinuation { continuation in
            queue.async { self.whenStateKnown { continuation.resume(returning: self.central?.state ?? .unknown) } }
        }
    }

    /// The largest write without response this link takes (ATT MTU − 3).
    func maximumWriteLength(_ id: UUID) async -> Int? {
        await withCheckedContinuation { continuation in
            queue.async {
                guard let link = self.links[id], link.established else { continuation.resume(returning: nil); return }
                continuation.resume(returning: link.peripheral.maximumWriteValueLength(for: .withoutResponse))
            }
        }
    }

    /// A characteristic's descriptors, with their values read (descriptors are Scanner-only;
    /// pages get NotSupportedError, see the polyfill).
    func descriptors(_ id: UUID, characteristic characteristicID: String) async throws -> [[String: Any]] {
        let list: [CBDescriptor] = try await onQueue { done in
            guard let link = self.establishedLink(id, done),
                  let characteristic = self.characteristic(link, characteristicID, done) else { return }
            self.enqueue(link, GattOp(.discoverDescriptors(characteristic)) { result in
                done(result.map { _ in characteristic.descriptors ?? [] })
            })
        }
        var result: [[String: Any]] = []
        for descriptor in list {
            let value: Any? = try? await onQueue { (done: @escaping (Result<Any?, Error>) -> Void) in
                guard let link = self.establishedLink(id, done) else { return }
                self.enqueue(link, GattOp(.readDescriptor(descriptor)) { result in done(result.map { _ in descriptor.value }) })
            }
            var entry: [String: Any] = ["uuid": BLEUUID.canonical(descriptor.uuid)]
            switch value {
            case let data as Data: entry["value"] = data
            case let text as String: entry["text"] = text
            case let number as NSNumber: entry["text"] = number.stringValue
            default: break
            }
            result.append(entry)
        }
        return result
    }

    /// Signal strength of a connected peripheral, in dBm.
    func readRSSI(_ id: UUID) async throws -> Int {
        try await onQueue { done in
            guard let link = self.establishedLink(id, done) else { return }
            self.enqueue(link, GattOp(.readRSSI) { result in
                done(result.map { _ in link.lastRSSI ?? 0 })
            })
        }
    }

    private func drainWrites(_ link: PeripheralLink) {
        while !link.unacknowledgedWrites.isEmpty && link.peripheral.canSendWriteWithoutResponse {
            let (characteristic, data, done) = link.unacknowledgedWrites.removeFirst()
            link.peripheral.writeValue(data, for: characteristic, type: .withoutResponse)
            done(.success(()))
        }
    }

    private func enqueue(_ link: PeripheralLink, _ op: GattOp) {
        link.ops.append(op)
        pump(link)
    }

    private func pump(_ link: PeripheralLink) {
        guard link.current == nil, !link.ops.isEmpty else { return }
        let op = link.ops.removeFirst()
        guard link.established else {
            op.completion(.failure(WebBluetoothError.disconnected))
            pump(link)
            return
        }
        link.current = op
        op.started = Date()
        let peripheral = link.peripheral
        switch op.kind {
        case .discoverServices(let uuids): peripheral.discoverServices(uuids.isEmpty ? nil : uuids)
        case .discoverCharacteristics(let service): peripheral.discoverCharacteristics(nil, for: service)
        case .read(let characteristic): peripheral.readValue(for: characteristic)
        case .write(let characteristic, let data): peripheral.writeValue(data, for: characteristic, type: .withResponse)
        case .notify(let characteristic, let enabled): peripheral.setNotifyValue(enabled, for: characteristic)
        case .discoverDescriptors(let characteristic): peripheral.discoverDescriptors(for: characteristic)
        case .readDescriptor(let descriptor): peripheral.readValue(for: descriptor)
        case .readRSSI: peripheral.readRSSI()
        }

        let slow = DispatchWorkItem { [weak self, weak link, weak op] in
            guard let self, let link, let op, link.current === op else { return }
            self.log("att.slow", ["device": link.name, "op": op.label, "after_ms": 3000])
        }
        let timeout = DispatchWorkItem { [weak self, weak link, weak op] in
            guard let self, let link, let op, link.current === op else { return }
            self.finish(link, op, .failure(WebBluetoothError.timeout("GATT operation timed out after \(Int(op.limit)) s (\(op.label)).")))
        }
        op.timers = [slow, timeout]
        if op.limit > 3 { queue.asyncAfter(deadline: .now() + 3, execute: slow) }
        queue.asyncAfter(deadline: .now() + op.limit, execute: timeout)
    }

    private func finish(_ link: PeripheralLink, _ op: GattOp, _ result: Result<Data?, Error>) {
        guard link.current === op else { return }
        op.timers.forEach { $0.cancel() }
        link.current = nil
        var fields: [String: Any] = ["device": link.name, "op": op.label, "ms": Int(Date().timeIntervalSince(op.started) * 1000)]
        if case .failure(let error) = result { fields["error"] = "\(error)" }
        if case .readRSSI = op.kind {} else { log("att", fields) } // the Scanner samples RSSI every second
        op.completion(result)
        pump(link)
    }

    private static func properties(_ p: CBCharacteristicProperties) -> [String: Bool] {
        [
            "broadcast": p.contains(.broadcast),
            "read": p.contains(.read),
            "writeWithoutResponse": p.contains(.writeWithoutResponse),
            "write": p.contains(.write),
            "notify": p.contains(.notify),
            "indicate": p.contains(.indicate),
            "authenticatedSignedWrites": p.contains(.authenticatedSignedWrites),
            "reliableWrite": false,
            "writableAuxiliaries": false,
        ]
    }

    static func name(_ state: CBManagerState) -> String {
        switch state {
        case .poweredOn: return "poweredOn"
        case .poweredOff: return "poweredOff"
        case .unauthorized: return "unauthorized"
        case .unsupported: return "unsupported"
        case .resetting: return "resetting"
        default: return "unknown"
        }
    }

    static func name(_ authorization: CBManagerAuthorization) -> String {
        switch authorization {
        case .allowedAlways: return "allowed"
        case .denied: return "denied"
        case .restricted: return "restricted"
        default: return "notDetermined"
        }
    }
}

// MARK: - CoreBluetooth delegates (on `queue`)

extension BluetoothCore: CBCentralManagerDelegate, CBPeripheralDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        log("manager.state", ["state": Self.name(central.state), "authorization": Self.name(CBManager.authorization)])
        if central.state != .unknown && central.state != .resetting {
            let waiting = stateWaiters
            stateWaiters = []
            waiting.forEach { $0() }
        }
        scanning = false
        if central.state == .poweredOn {
            updateScan()
        } else {
            for link in links.values { dropLink(link) }
        }
        if central.state != .unknown && central.state != .resetting {
            emit(.availability(central.state == .poweredOn))
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let id = peripheral.identifier
        known[id] = peripheral
        lastSeen[id] = Date()
        guard !scanners.isEmpty else { return }
        var uuids = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        uuids += advertisementData[CBAdvertisementDataOverflowServiceUUIDsKey] as? [CBUUID] ?? []
        let rssi = RSSI.intValue
        let advertisement = Advertisement(
            peripheral: id,
            name: advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name,
            services: Set(uuids.map { BLEUUID.canonical($0) }),
            rssi: rssi == 127 ? nil : rssi,
            txPower: (advertisementData[CBAdvertisementDataTxPowerLevelKey] as? NSNumber)?.intValue,
            manufacturerData: advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
            connectable: (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue,
            serviceData: Dictionary(uniqueKeysWithValues: ((advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data]) ?? [:])
                .map { (BLEUUID.canonical($0.key), $0.value) })
        )
        for handler in scanners.values { handler(advertisement) }
        // A Zwift Click pod also shows up as the virtual OpenBikeControl remote that EZ BLE offers pages.
        if ZwiftClick.isClick(advertisement) {
            let remote = Advertisement(peripheral: VirtualRemote.id, name: VirtualRemote.name,
                                       services: [OBC.service], rssi: advertisement.rssi)
            lastSeen[VirtualRemote.id] = Date()
            for handler in scanners.values { handler(remote) }
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard let link = links[peripheral.identifier] else { return }
        link.established = true
        link.resetGatt()
        log("connected", [
            "device": link.name,
            "ms": Int(Date().timeIntervalSince(link.connectStarted) * 1000),
            "maxWriteWithResponse": peripheral.maximumWriteValueLength(for: .withResponse),
            "maxWriteWithoutResponse": peripheral.maximumWriteValueLength(for: .withoutResponse),
        ])
        finishConnect(link, .success(()))
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard let link = links[peripheral.identifier] else { return }
        let mapped = error.map { WebBluetoothError.from($0, "Connection") } ?? .network("Connection attempt failed.")
        log("connect.failed", ["device": link.name, "error": "\(mapped)"])
        finishConnect(link, .failure(mapped))
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard let link = links[peripheral.identifier] else { return }
        var fields: [String: Any] = ["device": link.name, "wasConnected": link.established]
        if let error { fields["error"] = "\(WebBluetoothError.from(error, "Link"))" }
        log("disconnected", fields)
        dropLink(link)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let link = links[peripheral.identifier], let op = link.current, case .discoverServices = op.kind else { return }
        finish(link, op, error.map { .failure(WebBluetoothError.from($0, "Service discovery")) } ?? .success(nil))
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let link = links[peripheral.identifier], let op = link.current,
              case .discoverCharacteristics(let pending) = op.kind, pending === service else { return }
        finish(link, op, error.map { .failure(WebBluetoothError.from($0, "Characteristic discovery")) } ?? .success(nil))
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let link = links[peripheral.identifier] else { return }
        // BLE-11 / BLE-17: every notification, indication and read result reaches the page, in order.
        if error == nil, let value = characteristic.value {
            emit(.value(peripheral: peripheral.identifier, characteristic: link.id(for: characteristic, prefix: "c"), data: value))
            // Ride PiP: decode the standard sensors natively, so numbers keep moving while the page sleeps.
            if let reading = TelemetryDecoder.decode(characteristic.uuid, value) {
                Task { @MainActor in LiveTelemetry.shared.apply(reading) }
            }
        }
        if let op = link.current, case .read(let pending) = op.kind, pending === characteristic {
            finish(link, op, error.map { .failure(WebBluetoothError.from($0, "Read")) } ?? .success(characteristic.value ?? Data()))
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let link = links[peripheral.identifier], let op = link.current,
              case .write(let pending, _) = op.kind, pending === characteristic else { return }
        finish(link, op, error.map { .failure(WebBluetoothError.from($0, "Write")) } ?? .success(nil))
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard let link = links[peripheral.identifier], let op = link.current,
              case .notify(let pending, _) = op.kind, pending === characteristic else { return }
        finish(link, op, error.map { .failure(WebBluetoothError.from($0, "Notifications")) } ?? .success(nil))
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverDescriptorsFor characteristic: CBCharacteristic, error: Error?) {
        guard let link = links[peripheral.identifier], let op = link.current,
              case .discoverDescriptors(let pending) = op.kind, pending === characteristic else { return }
        finish(link, op, error.map { .failure(WebBluetoothError.from($0, "Descriptor discovery")) } ?? .success(nil))
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor descriptor: CBDescriptor, error: Error?) {
        guard let link = links[peripheral.identifier], let op = link.current,
              case .readDescriptor(let pending) = op.kind, pending === descriptor else { return }
        finish(link, op, error.map { .failure(WebBluetoothError.from($0, "Descriptor read")) } ?? .success(nil))
    }

    func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: Error?) {
        guard let link = links[peripheral.identifier], let op = link.current, case .readRSSI = op.kind else { return }
        link.lastRSSI = RSSI.intValue
        finish(link, op, error.map { .failure(WebBluetoothError.from($0, "RSSI")) } ?? .success(nil))
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        guard let link = links[peripheral.identifier] else { return }
        drainWrites(link)
    }
}
