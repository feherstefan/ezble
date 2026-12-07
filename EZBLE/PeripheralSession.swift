import Foundation
import CoreBluetooth
import Observation

/// The Scanner's connection to one device, through `BluetoothCore`: services, characteristics,
/// descriptors, values, a log, and the live signal strength.
@MainActor @Observable
final class PeripheralSession {
    enum State: Equatable {
        case disconnected, connecting, connected
        case failed(String)
    }

    let id: UUID
    var name: String?
    private(set) var state: State = .disconnected
    private(set) var services: [ScanService] = []
    private(set) var values: [String: Data] = [:]
    private(set) var logs: [String: [LogEntry]] = [:]
    private(set) var notifying: Set<String> = []
    private(set) var descriptors: [String: [ScanDescriptor]] = [:]
    /// Signal strength samples while connected, newest last (about one a second).
    private(set) var rssiHistory: [RSSISample] = []
    private(set) var maxWriteLength: Int?
    private(set) var lastError: String?
    /// False when a web page had the device connected before the Scanner opened it: the Scanner
    /// then never disconnects it, and its notifications are the page's too.
    private(set) var ownsLink = true

    static let maxLogEntries = 200

    @ObservationIgnored private let core = BluetoothCore.shared
    @ObservationIgnored private var pendingReads: Set<String> = []
    @ObservationIgnored private var listener: UUID?
    @ObservationIgnored private var rssiTask: Task<Void, Never>?

    init(id: UUID, name: String?) {
        self.id = id
        self.name = name
        let target = id
        listener = core.addListener { event in
            switch event {
            case .value(let peripheral, let characteristic, let data) where peripheral == target:
                Task { @MainActor in BLEManager.shared?.sessions[target]?.received(data, characteristic) }
            case .disconnected(let peripheral) where peripheral == target:
                Task { @MainActor in BLEManager.shared?.sessions[target]?.didDisconnect() }
            default:
                break
            }
        }
    }

    // MARK: Connection

    func connect() {
        guard state != .connected, state != .connecting else { return }
        state = .connecting
        lastError = nil
        Task {
            let alreadyLive = await core.establishedPeripherals().contains(id)
            do {
                try await core.connect(id)
                ownsLink = !alreadyLive
                state = .connected
                maxWriteLength = await core.maximumWriteLength(id)
                await discover()
                startRSSI()
            } catch {
                state = .failed(Self.message(error))
            }
        }
    }

    /// The Scanner is done with the device. Only a link the Scanner opened is closed.
    func release() {
        rssiTask?.cancel()
        if state == .connected, ownsLink { core.disconnect(id) }
        state = .disconnected
    }

    private func didDisconnect() {
        rssiTask?.cancel()
        notifying.removeAll()
        pendingReads.removeAll()
        if state == .connected { state = .disconnected }
    }

    private func discover() async {
        do {
            var found: [ScanService] = []
            for service in try await core.allServices(id) {
                guard let sid = service["id"], let uuid = service["uuid"] else { continue }
                let list = (try? await core.characteristics(id, service: sid, only: nil)) ?? []
                let characteristics = list.compactMap { item -> ScanCharacteristic? in
                    guard let cid = item["id"] as? String, let cuuid = item["uuid"] as? String else { return nil }
                    return ScanCharacteristic(id: cid, uuid: CBUUID(canonical: cuuid),
                                              properties: .init(flags: item["properties"] as? [String: Bool] ?? [:]))
                }
                found.append(ScanService(id: sid, uuid: CBUUID(canonical: uuid), characteristics: characteristics))
            }
            services = found
        } catch {
            lastError = Self.message(error)
        }
    }

    /// Live signal strength, about once a second, while connected (CoreBluetooth gives no stream).
    private func startRSSI() {
        rssiTask?.cancel()
        rssiTask = Task { [id] in
            while !Task.isCancelled {
                if let value = try? await BluetoothCore.shared.readRSSI(id), value != 0, value != 127 {
                    rssiHistory.append(RSSISample(date: Date(), rssi: value))
                    let cutoff = Date().addingTimeInterval(-BLEManager.historyWindow)
                    rssiHistory.removeAll { $0.date < cutoff }
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    // MARK: Values

    func value(for characteristic: ScanCharacteristic) -> Data? { values[characteristic.id] }

    func read(_ characteristic: ScanCharacteristic) {
        guard state == .connected else { return }
        pendingReads.insert(characteristic.id)
        Task {
            do {
                let data = try await core.read(id, characteristic: characteristic.id)
                values[characteristic.id] = data
                append(.read, data, for: characteristic.id)
            } catch {
                lastError = Self.message(error)
            }
            pendingReads.remove(characteristic.id)
        }
    }

    func write(_ data: Data, to characteristic: ScanCharacteristic, withResponse: Bool) {
        guard state == .connected else { return }
        append(.write, data, for: characteristic.id)
        Task {
            do { try await core.write(id, characteristic: characteristic.id, data: data, withResponse: withResponse) }
            catch { lastError = Self.message(error) }
        }
    }

    func setNotify(_ enabled: Bool, for characteristic: ScanCharacteristic) {
        guard state == .connected else { return }
        Task {
            do {
                try await core.setNotify(id, characteristic: characteristic.id, enabled: enabled)
                if enabled { notifying.insert(characteristic.id) } else { notifying.remove(characteristic.id) }
            } catch {
                lastError = Self.message(error)
            }
        }
    }

    func loadDescriptors(_ characteristic: ScanCharacteristic) {
        guard state == .connected, descriptors[characteristic.id] == nil else { return }
        Task {
            do {
                let list = try await core.descriptors(id, characteristic: characteristic.id)
                descriptors[characteristic.id] = list.compactMap { item in
                    guard let uuid = item["uuid"] as? String else { return nil }
                    return ScanDescriptor(uuid: CBUUID(canonical: uuid), data: item["value"] as? Data, text: item["text"] as? String)
                }
            } catch {
                descriptors[characteristic.id] = []
                lastError = Self.message(error)
            }
        }
    }

    private func received(_ data: Data, _ characteristic: String) {
        values[characteristic] = data
        // A read's own value event is logged by `read`, once.
        guard !pendingReads.contains(characteristic) else { return }
        append(.notify, data, for: characteristic)
    }

    private func append(_ kind: LogEntry.Kind, _ data: Data, for characteristic: String) {
        var log = logs[characteristic] ?? []
        log.append(LogEntry(kind: kind, data: data))
        if log.count > Self.maxLogEntries { log.removeFirst(log.count - Self.maxLogEntries) }
        logs[characteristic] = log
    }

    // MARK: Export

    /// The device's advertisement, its GATT table and every logged value, as text for the share sheet.
    func export(advertisement: DiscoveredPeripheral?) -> String {
        var lines = ["EZ BLE Scanner · \(name ?? "Unnamed") · \(id.uuidString) · \(Date().formatted(.iso8601))"]
        if let ad = advertisement {
            lines.append("RSSI \(ad.rssi) dBm · connectable \(ad.isConnectable)")
            if let company = ad.companyName { lines.append("Manufacturer \(company)") }
            if let data = ad.manufacturerData { lines.append("Manufacturer data \(data.hexString)") }
            for (uuid, data) in ad.serviceData.sorted(by: { $0.key < $1.key }) { lines.append("Service data \(uuid): \(data.hexString)") }
        }
        if let maxWriteLength { lines.append("Max write without response: \(maxWriteLength) bytes") }
        for service in services {
            lines.append("")
            lines.append("Service \(service.uuid.friendlyName ?? "Custom") \(service.uuid.uuidString)")
            for characteristic in service.characteristics {
                lines.append("  \(characteristic.uuid.friendlyName ?? "Characteristic") \(characteristic.uuid.uuidString) [\(characteristic.properties.names.joined(separator: ", "))]")
                for entry in logs[characteristic.id] ?? [] {
                    lines.append("    \(entry.date.formatted(.iso8601)) \(entry.kind) \(entry.data.hexString)")
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func message(_ error: Error) -> String {
        (error as? WebBluetoothError)?.message ?? error.localizedDescription
    }
}
