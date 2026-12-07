import SwiftUI
import CoreBluetooth
import Observation

// MARK: - Description (JSON)

/// A virtual device as JSON, for example:
/// {"name": "My sensor", "services": [{"uuid": "180d", "characteristics": [
///   {"uuid": "2a37", "properties": ["notify"], "value": "00 8c"}]}]}
/// UUIDs are 16-bit ("180d"), 32-bit or full 128-bit. Values are hex. Properties: read, write,
/// writeWithoutResponse, notify, indicate.
struct VirtualDeviceSpec: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var services: [VirtualServiceSpec]
    /// The Dev page (scoped origin) that added it through EZBLE.virtual; nil when made in the drawer.
    /// A page may only control its own devices and the drawer's (security audit L1).
    var owner: String?

    enum CodingKeys: String, CodingKey { case id, name, services, owner }

    init(id: UUID = UUID(), name: String, services: [VirtualServiceSpec]) {
        self.id = id
        self.name = name
        self.services = services
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        services = try c.decode([VirtualServiceSpec].self, forKey: .services)
        owner = try? c.decode(String.self, forKey: .owner)
    }

    /// Parses and checks a JSON description. Throws a message fit to show.
    static func parse(_ json: String) throws -> VirtualDeviceSpec {
        guard let data = json.data(using: .utf8) else { throw VirtualError("The text isn't UTF-8.") }
        let spec: VirtualDeviceSpec
        do { spec = try JSONDecoder().decode(VirtualDeviceSpec.self, from: data) }
        catch { throw VirtualError("Not a device description: needs \"name\" and \"services\" (each with \"uuid\" and \"characteristics\").") }
        guard !spec.services.isEmpty else { throw VirtualError("A device needs at least one service.") }
        for service in spec.services {
            guard BLEUUID.isValid(service.uuid) else { throw VirtualError("Invalid service UUID \(service.uuid).") }
            for characteristic in service.characteristics {
                guard BLEUUID.isValid(characteristic.uuid) else { throw VirtualError("Invalid characteristic UUID \(characteristic.uuid).") }
                if let value = characteristic.value, !value.isEmpty, Data(hexString: value) == nil {
                    throw VirtualError("Value of \(characteristic.uuid) isn't hex: \(value)")
                }
                let unknown = Set(characteristic.properties).subtracting(VirtualCharacteristicSpec.knownProperties)
                if let first = unknown.first { throw VirtualError("Unknown property \"\(first)\" on \(characteristic.uuid).") }
            }
        }
        return spec
    }
}

struct VirtualServiceSpec: Codable, Equatable {
    var uuid: String
    var characteristics: [VirtualCharacteristicSpec]
}

struct VirtualCharacteristicSpec: Codable, Equatable {
    static let knownProperties: Set<String> = ["read", "write", "writeWithoutResponse", "notify", "indicate"]
    var uuid: String
    var properties: [String]
    var value: String?
}

struct VirtualError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

extension BLEUUID {
    static func isValid(_ text: String) -> Bool {
        let s = text.lowercased()
        if s.count == 4 || s.count == 8 { return s.allSatisfy(\.isHexDigit) }
        return UUID(uuidString: s) != nil
    }
}

// MARK: - Presets

enum VirtualPreset: String, CaseIterable, Identifiable {
    case heartRate = "Heart-rate strap", trainer = "Smart trainer (FTMS)", power = "Power meter", battery = "Battery sensor"
    var id: Self { self }

    var spec: VirtualDeviceSpec {
        switch self {
        case .heartRate:
            return VirtualDeviceSpec(name: "Virtual HR strap", services: [
                .init(uuid: "180d", characteristics: [
                    .init(uuid: "2a37", properties: ["notify"], value: "00 8C"),        // 140 bpm
                    .init(uuid: "2a38", properties: ["read"], value: "01"),             // chest
                ]),
                .init(uuid: "180f", characteristics: [.init(uuid: "2a19", properties: ["read", "notify"], value: "5A")]),
                .init(uuid: "180a", characteristics: [.init(uuid: "2a29", properties: ["read"], value: "45 5A 20 42 4C 45")]), // "EZ BLE"
            ])
        case .trainer:
            return VirtualDeviceSpec(name: "Virtual trainer", services: [
                .init(uuid: "1826", characteristics: [
                    .init(uuid: "2acc", properties: ["read"], value: "02 40 00 00 08 20 00 00"),     // features: cadence, power; target power
                    .init(uuid: "2ad2", properties: ["notify"], value: "44 00 00 00 B4 00 C8 00"),   // 0 km/h, 90 rpm, 200 W
                    .init(uuid: "2ad8", properties: ["read"], value: "00 00 E8 03 01 00"),           // power range 0–1000 W, step 1
                    .init(uuid: "2ad9", properties: ["write", "indicate"], value: nil),              // control point (answers 80 op 01)
                    .init(uuid: "2ada", properties: ["notify"], value: nil),                          // machine status
                ]),
                .init(uuid: "1818", characteristics: [
                    .init(uuid: "2a63", properties: ["notify"], value: "00 00 C8 00"),                // 200 W
                    .init(uuid: "2a65", properties: ["read"], value: "00 00 00 00"),
                ]),
            ])
        case .power:
            return VirtualDeviceSpec(name: "Virtual power meter", services: [
                .init(uuid: "1818", characteristics: [
                    .init(uuid: "2a63", properties: ["notify"], value: "00 00 C8 00"),                // 200 W
                    .init(uuid: "2a65", properties: ["read"], value: "00 00 00 00"),
                    .init(uuid: "2a5d", properties: ["read"], value: "0D"),                           // rear hub
                ]),
            ])
        case .battery:
            return VirtualDeviceSpec(name: "Virtual battery", services: [
                .init(uuid: "180f", characteristics: [.init(uuid: "2a19", properties: ["read", "notify"], value: "64")]),
            ])
        }
    }
}

// MARK: - The adapter

/// Dev's fake Bluetooth adapter. With "virtual only" on, pages in Dev see only these devices: no
/// radio, fully repeatable. Devices are kept between launches; values reset to their descriptions.
/// Values change only when the rider or a page script sets them (no simulation).
@MainActor @Observable
final class VirtualAdapter {
    static let shared = VirtualAdapter()
    private static let devicesKey = "ezble.virtualDevices.v1"
    private static let enabledKey = "ezble.virtualOnly"

    struct Faults: Equatable {
        var failNextRead = false
        var failNextWrite = false
        var failNextConnect = false
        var latency = 0 // ms added to every operation
    }

    /// Ids a page uses: "vs0" for a service, "vc0_1" for a characteristic (service 0, characteristic 1).
    final class Device: Identifiable {
        let spec: VirtualDeviceSpec
        var id: UUID { spec.id }
        var values: [String: Data] = [:]
        var notifying: Set<String> = []
        var connected = false
        var faults = Faults()

        init(spec: VirtualDeviceSpec) {
            self.spec = spec
            for (s, service) in spec.services.enumerated() {
                for (c, characteristic) in service.characteristics.enumerated() {
                    values[Self.characteristicID(s, c)] = characteristic.value.flatMap { Data(hexString: $0) } ?? Data()
                }
            }
        }

        static func characteristicID(_ s: Int, _ c: Int) -> String { "vc\(s)_\(c)" }

        func characteristic(_ id: String) -> (VirtualServiceSpec, VirtualCharacteristicSpec)? {
            let parts = id.dropFirst(2).split(separator: "_").compactMap { Int($0) }
            guard id.hasPrefix("vc"), parts.count == 2, parts[0] < spec.services.count,
                  parts[1] < spec.services[parts[0]].characteristics.count else { return nil }
            let service = spec.services[parts[0]]
            return (service, service.characteristics[parts[1]])
        }

        func id(service uuid: String, characteristic cuuid: String) -> String? {
            for (s, service) in spec.services.enumerated() where BLEUUID.canonical(service.uuid) == BLEUUID.canonical(uuid) {
                for (c, characteristic) in service.characteristics.enumerated()
                where BLEUUID.canonical(characteristic.uuid) == BLEUUID.canonical(cuuid) {
                    return Self.characteristicID(s, c)
                }
            }
            return nil
        }
    }

    private(set) var devices: [Device] = []
    /// Bumped on every change the Devices tab shows (values, connection, faults).
    private(set) var revision = 0
    var virtualOnly: Bool = UserDefaults.standard.bool(forKey: VirtualAdapter.enabledKey) {
        didSet {
            UserDefaults.standard.set(virtualOnly, forKey: Self.enabledKey)
            if !virtualOnly { dropAll() }
        }
    }

    @ObservationIgnored private var bridges: [WeakBridge] = []
    private struct WeakBridge { weak var bridge: WebBluetoothBridge? }

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.devicesKey),
           let specs = try? JSONDecoder().decode([VirtualDeviceSpec].self, from: data) {
            devices = specs.map(Device.init)
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(devices.map(\.spec)) { UserDefaults.standard.set(data, forKey: Self.devicesKey) }
        revision += 1
    }

    func register(_ bridge: WebBluetoothBridge) {
        bridges.removeAll { $0.bridge == nil || $0.bridge === bridge }
        bridges.append(WeakBridge(bridge: bridge))
    }

    func owns(_ id: UUID) -> Bool { devices.contains { $0.id == id } }

    /// Ends every virtual connection (virtual devices turned off for the page, or the page left).
    func dropAll() { for device in devices where device.connected { drop(device.id) } }
    func device(_ id: UUID) -> Device? { devices.first { $0.id == id } }

    /// The service UUID a page-facing service ("vsN") or characteristic ("vcN_M") id belongs to (audit M1).
    func serviceUUID(_ id: UUID, service: String? = nil, characteristic: String? = nil) -> String? {
        guard let device = device(id) else { return nil }
        if let characteristic { return device.characteristic(characteristic).map { BLEUUID.canonical($0.0.uuid) } }
        guard let service, service.hasPrefix("vs"), let s = Int(service.dropFirst(2)),
              device.spec.services.indices.contains(s) else { return nil }
        return BLEUUID.canonical(device.spec.services[s].uuid)
    }

    @discardableResult
    func add(_ spec: VirtualDeviceSpec) -> UUID {
        var spec = spec
        if owns(spec.id) { spec.id = UUID() }
        devices.append(Device(spec: spec))
        save()
        return spec.id
    }

    func remove(_ id: UUID) {
        if device(id)?.connected == true { drop(id) }
        if VirtualPeripheral.shared.advertising == id { VirtualPeripheral.shared.stop() }
        devices.removeAll { $0.id == id }
        save()
    }

    func setFaults(_ id: UUID, _ faults: Faults) {
        device(id)?.faults = faults
        revision += 1
    }

    /// Sets a characteristic's value and notifies (or indicates) the page if it subscribed.
    func setValue(_ id: UUID, characteristic: String, _ data: Data) {
        guard let device = device(id) else { return }
        device.values[characteristic] = data
        revision += 1
        VirtualPeripheral.shared.valueChanged(id, characteristic, data) // the iPhone, if it advertises this device
        if device.connected, device.notifying.contains(characteristic) {
            bridges.forEach { $0.bridge?.virtualValue(id, characteristic, data) }
        }
    }

    /// The device "goes out of range": the page gets a disconnect.
    func drop(_ id: UUID) {
        guard let device = device(id), device.connected else { return }
        device.connected = false
        device.notifying = []
        revision += 1
        bridges.forEach { $0.bridge?.virtualDisconnected(id) }
    }

    // MARK: Operations from a page (through the bridge)

    private func wait(_ device: Device) async {
        if device.faults.latency > 0 { try? await Task.sleep(for: .milliseconds(device.faults.latency)) }
    }

    private func connectedDevice(_ id: UUID) throws -> Device {
        guard let device = device(id) else { throw WebBluetoothError.network("Bluetooth Device is no longer in range.") }
        guard device.connected else { throw WebBluetoothError.disconnected }
        return device
    }

    /// `enabled`: virtual devices are on for the calling page (the saved switch, or the page's own
    /// EZBLE.virtual.enable() for this visit).
    func connect(_ id: UUID, enabled: Bool) async throws {
        guard enabled, let device = device(id) else { throw WebBluetoothError.network("Bluetooth Device is no longer in range.") }
        await wait(device)
        if device.faults.failNextConnect {
            device.faults.failNextConnect = false
            revision += 1
            throw WebBluetoothError.network("Connection attempt failed (virtual fault).")
        }
        device.connected = true
        revision += 1
    }

    func disconnect(_ id: UUID) {
        guard let device = device(id), device.connected else { return }
        device.connected = false
        device.notifying = []
        revision += 1
    }

    func services(_ id: UUID, allowed: Set<String>, only uuid: String?) throws -> [[String: String]] {
        let device = try connectedDevice(id)
        let list = device.spec.services.enumerated().compactMap { index, service -> [String: String]? in
            let canonical = BLEUUID.canonical(service.uuid)
            guard allowed.contains(canonical), uuid == nil || uuid == canonical else { return nil }
            return ["id": "vs\(index)", "uuid": canonical]
        }
        guard !list.isEmpty else {
            throw WebBluetoothError.notFound(uuid.map { "No Services matching UUID \($0) found in Device." } ?? "No Services found in device.")
        }
        return list
    }

    func characteristics(_ id: UUID, service serviceID: String, only uuid: String?) throws -> [[String: Any]] {
        let device = try connectedDevice(id)
        guard serviceID.hasPrefix("vs"), let s = Int(serviceID.dropFirst(2)), s < device.spec.services.count else {
            throw WebBluetoothError.invalidState("Service is no longer valid. Remember to retrieve the service again after reconnecting.")
        }
        let list = device.spec.services[s].characteristics.enumerated().compactMap { c, characteristic -> [String: Any]? in
            let canonical = BLEUUID.canonical(characteristic.uuid)
            guard uuid == nil || uuid == canonical else { return nil }
            let p = Set(characteristic.properties)
            return ["id": Device.characteristicID(s, c), "uuid": canonical, "properties": [
                "broadcast": false, "read": p.contains("read"), "writeWithoutResponse": p.contains("writeWithoutResponse"),
                "write": p.contains("write"), "notify": p.contains("notify"), "indicate": p.contains("indicate"),
                "authenticatedSignedWrites": false, "reliableWrite": false, "writableAuxiliaries": false,
            ]]
        }
        guard !list.isEmpty else {
            throw WebBluetoothError.notFound(uuid.map { "No Characteristics matching UUID \($0) found in Service." } ?? "No Characteristics found in service.")
        }
        return list
    }

    func read(_ id: UUID, characteristic: String) async throws -> Data {
        let device = try connectedDevice(id)
        guard let (_, spec) = device.characteristic(characteristic), spec.properties.contains("read") else {
            throw WebBluetoothError.notSupported("GATT operation not permitted.")
        }
        await wait(device)
        if device.faults.failNextRead {
            device.faults.failNextRead = false
            revision += 1
            throw WebBluetoothError.network("GATT operation failed for unknown reason (virtual fault).")
        }
        return device.values[characteristic] ?? Data()
    }

    func write(_ id: UUID, characteristic: String, data: Data) async throws {
        let device = try connectedDevice(id)
        guard let (_, spec) = device.characteristic(characteristic),
              spec.properties.contains("write") || spec.properties.contains("writeWithoutResponse") else {
            throw WebBluetoothError.notSupported("GATT operation not permitted.")
        }
        await wait(device)
        if device.faults.failNextWrite {
            device.faults.failNextWrite = false
            revision += 1
            throw WebBluetoothError.network("GATT operation failed for unknown reason (virtual fault).")
        }
        device.values[characteristic] = data
        revision += 1
        // An FTMS control point answers every command: 80, the op code, 01 (success).
        if BLEUUID.canonical(spec.uuid) == BLEUUID.canonical("2ad9"), let op = data.first {
            let response = Data([0x80, op, 0x01])
            device.values[characteristic] = response
            if device.notifying.contains(characteristic) {
                let bridges = bridges
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(20))
                    bridges.forEach { $0.bridge?.virtualValue(id, characteristic, response) }
                }
            }
        }
    }

    func setNotify(_ id: UUID, characteristic: String, enabled: Bool) async throws {
        let device = try connectedDevice(id)
        guard let (_, spec) = device.characteristic(characteristic),
              spec.properties.contains("notify") || spec.properties.contains("indicate") else {
            throw WebBluetoothError.notSupported("GATT operation not permitted.")
        }
        await wait(device)
        if enabled { device.notifying.insert(characteristic) } else { device.notifying.remove(characteristic) }
        revision += 1
    }

    // MARK: Page API (window.EZBLE.virtual)

    static let maxDevicesPerPage = 16
    static let maxDescriptionBytes = 64 * 1024

    /// `origin`: the calling page's scoped origin. "enable" is handled by the page's bridge (it lasts
    /// for that visit only), so a page can never change the drawer's saved switch.
    func handle(_ body: [String: Any], origin: String) throws -> Any? {
        func visible(_ device: Device) -> Bool { device.spec.owner == nil || device.spec.owner == origin }
        func deviceID() throws -> UUID {
            guard let text = body["id"] as? String, let id = UUID(uuidString: text),
                  let device = device(id), visible(device) else {
                throw WebBluetoothError.notFound("No virtual device with that id.")
            }
            return id
        }
        switch body["op"] as? String {
        case "add":
            guard let json = body["spec"] as? String else { throw WebBluetoothError.type("Missing device description.") }
            guard json.utf8.count <= Self.maxDescriptionBytes else { throw WebBluetoothError.type("Device description is too large.") }
            guard devices.filter({ $0.spec.owner == origin }).count < Self.maxDevicesPerPage else {
                throw WebBluetoothError.quota("This page already has \(Self.maxDevicesPerPage) virtual devices. Remove some first.")
            }
            do {
                var spec = try VirtualDeviceSpec.parse(json)
                spec.id = UUID()      // never a page-chosen id
                spec.owner = origin
                return add(spec).uuidString
            }
            catch let error as VirtualError { throw WebBluetoothError.type(error.description) }
        case "remove":
            remove(try deviceID())
            return nil
        case "list":
            return devices.filter(visible).map { ["id": $0.id.uuidString, "name": $0.spec.name, "connected": $0.connected] as [String: Any] }
        case "setValue":
            let id = try deviceID()
            guard let service = body["service"] as? String, let characteristic = body["characteristic"] as? String,
                  let hex = body["value"] as? String, let data = hex.isEmpty ? Data() : Data(hexString: hex) else {
                throw WebBluetoothError.type("setValue(id, service, characteristic, value) needs a value as bytes or hex.")
            }
            guard let cid = device(id)?.id(service: service, characteristic: characteristic) else {
                throw WebBluetoothError.notFound("No characteristic \(characteristic) in service \(service).")
            }
            setValue(id, characteristic: cid, data)
            return nil
        case "fault":
            let id = try deviceID()
            let options = body["options"] as? [String: Any] ?? [:]
            if options["disconnect"] as? Bool == true { drop(id) }
            var faults = device(id)?.faults ?? Faults()
            if let v = options["failNextRead"] as? Bool { faults.failNextRead = v }
            if let v = options["failNextWrite"] as? Bool { faults.failNextWrite = v }
            if let v = options["failNextConnect"] as? Bool { faults.failNextConnect = v }
            if let v = options["latencyMs"] as? Int { faults.latency = max(0, min(v, 10_000)) }
            setFaults(id, faults)
            return nil
        default:
            throw WebBluetoothError.type("Unknown virtual-device operation.")
        }
    }
}

// MARK: - The drawer's Devices tab

struct VirtualDevicesTab: View {
    @State private var adapter = VirtualAdapter.shared
    @State private var showJSON = false

    var body: some View {
        let _ = adapter.revision // redraw on any change
        NavigationStack {
            List {
                Section {
                    Toggle("Virtual devices only", isOn: $adapter.virtualOnly)
                } footer: {
                    Text(adapter.virtualOnly
                         ? "Pages in Dev see only the devices below: no radio, the same every time."
                         : "Off: pages in Dev use real Bluetooth. Turn on to test with the devices below.")
                }
                Section {
                    if adapter.devices.isEmpty {
                        Text("No virtual devices yet. Add a preset or paste a JSON description.").foregroundStyle(.secondary)
                    }
                    ForEach(adapter.devices) { device in
                        NavigationLink {
                            VirtualDeviceView(deviceID: device.id)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(device.spec.name)
                                    Text(device.spec.services.map { CBUUID(canonical: BLEUUID.canonical($0.uuid)).friendlyName ?? $0.uuid }
                                        .joined(separator: " · "))
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                if device.connected {
                                    Text("Connected").font(.caption.weight(.semibold)).foregroundStyle(Track.sprint)
                                }
                            }
                        }
                        .swipeActions { Button("Delete", role: .destructive) { adapter.remove(device.id) } }
                    }
                } header: {
                    HStack {
                        Text("Devices")
                        Spacer()
                        Menu {
                            ForEach(VirtualPreset.allCases) { preset in
                                Button(preset.rawValue) { adapter.add(preset.spec) }
                            }
                            Divider()
                            Button("From JSON…", systemImage: "curlybraces") { showJSON = true }
                        } label: {
                            Label("Add", systemImage: "plus").font(.subheadline.weight(.semibold))
                        }
                        .textCase(nil)
                    }
                } footer: {
                    Text("Pages can also control these from JavaScript with EZBLE.virtual (see the README).")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Track.ground)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showJSON) { VirtualJSONSheet { showJSON = false } }
        }
    }
}

struct VirtualJSONSheet: View {
    let onDone: () -> Void
    @State private var text = """
    {"name": "My sensor", "services": [{"uuid": "180d", "characteristics": [
      {"uuid": "2a37", "properties": ["notify"], "value": "00 8C"}]}]}
    """
    @State private var error: String?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 8) {
                TextEditor(text: $text)
                    .font(.callout.monospaced())
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .scrollContentBackground(.hidden)
                    .background(Track.lane)
                if let error { WarningText(error).font(.footnote) }
            }
            .padding()
            .background(Track.ground)
            .navigationTitle("Device from JSON")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onDone) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        do {
                            VirtualAdapter.shared.add(try VirtualDeviceSpec.parse(text))
                            onDone()
                        } catch {
                            self.error = "\(error)"
                        }
                    }
                }
            }
        }
    }
}

/// One virtual device: its values (edit and notify) and its faults.
struct VirtualDeviceView: View {
    let deviceID: UUID
    @State private var adapter = VirtualAdapter.shared
    @State private var drafts: [String: String] = [:]
    @State private var peripheral = VirtualPeripheral.shared

    var body: some View {
        let _ = adapter.revision
        if let device = adapter.device(deviceID) {
            List {
                Section {
                    LabeledContent("Status", value: device.connected ? "Connected to a page" : "Not connected")
                    if device.connected {
                        Button("Drop the connection", role: .destructive) { adapter.drop(deviceID) }
                    }
                }
                Section {
                    Toggle("Advertise from this iPhone", isOn: Binding(
                        get: { peripheral.advertising == deviceID },
                        set: { $0 ? peripheral.start(deviceID) : peripheral.stop() }
                    ))
                    if peripheral.advertising == deviceID || !peripheral.status.isEmpty {
                        if !peripheral.status.isEmpty { Text(peripheral.status).font(.footnote).foregroundStyle(.secondary) }
                        if peripheral.advertising == deviceID {
                            LabeledContent("Subscriptions", value: "\(peripheral.subscribers)")
                            ForEach(peripheral.events.suffix(8).reversed()) { event in
                                HStack(alignment: .firstTextBaseline) {
                                    Text(event.date, format: .dateTime.hour().minute().second())
                                        .font(.caption2.monospaced()).foregroundStyle(.secondary)
                                    Text(event.text).font(.caption.monospaced())
                                }
                            }
                        }
                    }
                } header: {
                    Text("Real Bluetooth")
                } footer: {
                    Text("Other phones, computers and apps can find this device and connect. iOS advertises only the name and service UUIDs (no manufacturer data), and only while EZ BLE is on screen.")
                }
                Section {
                    Toggle("Fail the next connect", isOn: faultBinding(\.failNextConnect))
                    Toggle("Fail the next read", isOn: faultBinding(\.failNextRead))
                    Toggle("Fail the next write", isOn: faultBinding(\.failNextWrite))
                    Picker("Added latency", selection: faultBinding(\.latency)) {
                        ForEach([0, 50, 200, 1000, 3000], id: \.self) { Text($0 == 0 ? "None" : "\($0) ms").tag($0) }
                    }
                } header: {
                    Text("Faults")
                } footer: {
                    Text("A failed operation rejects with NetworkError, once.")
                }
                ForEach(Array(device.spec.services.enumerated()), id: \.offset) { s, service in
                    Section {
                        ForEach(Array(service.characteristics.enumerated()), id: \.offset) { c, characteristic in
                            let cid = VirtualAdapter.Device.characteristicID(s, c)
                            let uuid = CBUUID(canonical: BLEUUID.canonical(characteristic.uuid))
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(uuid.friendlyName ?? characteristic.uuid).font(.subheadline)
                                    Spacer()
                                    if device.notifying.contains(cid) {
                                        Text("Subscribed").font(.caption2.weight(.semibold)).foregroundStyle(Track.sprint)
                                    }
                                }
                                Text(characteristic.properties.joined(separator: " · ")).font(.caption2).foregroundStyle(.secondary)
                                HStack {
                                    TextField("Hex value", text: draftBinding(cid, current: device.values[cid] ?? Data()))
                                        .font(.callout.monospaced())
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                    Button(characteristic.properties.contains("notify") || characteristic.properties.contains("indicate") ? "Set & notify" : "Set") {
                                        let text = drafts[cid] ?? (device.values[cid] ?? Data()).hexString
                                        if let data = text.isEmpty ? Data() : Data(hexString: text) {
                                            adapter.setValue(deviceID, characteristic: cid, data)
                                        }
                                    }
                                    .buttonStyle(.borderless)
                                    .fontWeight(.semibold)
                                }
                                if let reading = StandardValue.describe(uuid, device.values[cid] ?? Data()), !reading.isEmpty {
                                    Text(reading).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    } header: {
                        UUIDHeader(uuid: CBUUID(canonical: BLEUUID.canonical(service.uuid)))
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Track.ground)
            .scannerBand(device.spec.name)
        } else {
            ContentUnavailableView("Device removed", systemImage: "trash")
        }
    }

    private func faultBinding<T>(_ key: WritableKeyPath<VirtualAdapter.Faults, T>) -> Binding<T> {
        Binding(
            get: { (adapter.device(deviceID)?.faults ?? .init())[keyPath: key] },
            set: { value in
                var faults = adapter.device(deviceID)?.faults ?? .init()
                faults[keyPath: key] = value
                adapter.setFaults(deviceID, faults)
            }
        )
    }

    private func draftBinding(_ cid: String, current: Data) -> Binding<String> {
        Binding(get: { drafts[cid] ?? current.hexString }, set: { drafts[cid] = $0 })
    }
}
