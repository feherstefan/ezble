import Foundation
import CoreBluetooth
import Observation

/// The Scanner's model, on the same `BluetoothCore` that web pages use: one CBCentralManager for the
/// whole app, so scanning or opening a device never drops a page's live connection.
///
/// Speed: advertisements arrive many times per second per device. They are collected in `pending`
/// and published only every `refreshInterval`, so the list redraws a few times a second.
@MainActor @Observable
final class BLEManager {
    private(set) var bluetoothState: CBManagerState = .unknown
    private(set) var isScanning = false
    private(set) var peripherals: [UUID: DiscoveredPeripheral] = [:]
    private(set) var sessions: [UUID: PeripheralSession] = [:]
    /// Devices with a live link right now, from a page or from the Scanner.
    private(set) var live: Set<UUID> = []

    static let refreshInterval: TimeInterval = 0.5
    static let staleAfter: TimeInterval = 10
    static let historyWindow: TimeInterval = 60

    @ObservationIgnored private let core = BluetoothCore.shared
    @ObservationIgnored private var pending: [UUID: DiscoveredPeripheral] = [:]
    @ObservationIgnored private var flushTimer: Timer?
    @ObservationIgnored private var scanToken: UUID?
    @ObservationIgnored private var listening = false

    // MARK: Scanning

    func startScan() {
        listen()
        guard scanToken == nil else { return }
        // The core creates its manager on first use, so the Bluetooth prompt appears only now.
        scanToken = core.addScanner { advertisement in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { BLEManager.shared?.saw(advertisement) }
            }
        }
        isScanning = true
        flushTimer?.invalidate()
        flushTimer = Timer.scheduledTimer(withTimeInterval: Self.refreshInterval, repeats: true) { _ in
            MainActor.assumeIsolated { BLEManager.shared?.flush() }
        }
        Task { bluetoothState = await core.managerState() }
    }

    func stopScan() {
        if let scanToken { core.removeScanner(scanToken) }
        scanToken = nil
        isScanning = false
        flushTimer?.invalidate()
        flushTimer = nil
        flush()
    }

    func clear() {
        pending.removeAll()
        peripherals = peripherals.filter { sessions[$0.key] != nil || live.contains($0.key) }
    }

    /// The scanner callback has no reference to its owner (it runs on the core's queue first).
    static weak var shared: BLEManager?

    init() { BLEManager.shared = self }

    private func listen() {
        guard !listening else { return }
        listening = true
        _ = core.addListener { event in
            guard case .availability = event else { return }
            Task { @MainActor in
                guard let manager = BLEManager.shared else { return }
                manager.bluetoothState = await manager.core.managerState()
            }
        }
    }

    private func saw(_ advertisement: Advertisement) {
        guard let rssi = advertisement.rssi, advertisement.peripheral != VirtualRemote.id else { return }
        let id = advertisement.peripheral
        let now = Date()
        var entry = pending[id] ?? peripherals[id] ?? DiscoveredPeripheral(id: id, rssi: rssi, lastSeen: now)
        // Light smoothing so the number doesn't jump on every packet.
        if pending[id] != nil || peripherals[id] != nil {
            entry.rssi = Int((Double(entry.rssi) * 0.6 + Double(rssi) * 0.4).rounded())
        }
        entry.lastSeen = now
        entry.record(rssi: entry.rssi, at: now)
        if let name = advertisement.name { entry.name = name }
        if let connectable = advertisement.connectable { entry.isConnectable = connectable }
        for uuid in advertisement.services.map { CBUUID(canonical: $0) } where !entry.serviceUUIDs.contains(uuid) {
            entry.serviceUUIDs.append(uuid)
        }
        if let data = advertisement.manufacturerData { entry.manufacturerData = data }
        if let tx = advertisement.txPower { entry.txPower = tx }
        for (uuid, data) in advertisement.serviceData { entry.serviceData[uuid] = data }
        pending[id] = entry
    }

    private func flush() {
        var updated = peripherals
        var changed = !pending.isEmpty
        for (id, entry) in pending { updated[id] = entry }
        pending.removeAll(keepingCapacity: true)

        if isScanning {
            let cutoff = Date().addingTimeInterval(-Self.staleAfter)
            let before = updated.count
            updated = updated.filter { $0.value.lastSeen >= cutoff || sessions[$0.key] != nil || live.contains($0.key) }
            changed = changed || updated.count != before
        }
        if changed { peripherals = updated }
        Task {
            let now = await core.establishedPeripherals()
            if now != live { live = now }
        }
    }

    // MARK: Connections

    /// Connects (or reconnects) and returns the session for this device.
    @discardableResult
    func connect(_ id: UUID) -> PeripheralSession? {
        guard peripherals[id] != nil || pending[id] != nil || live.contains(id) || sessions[id] != nil else { return nil }
        let session = sessions[id] ?? PeripheralSession(id: id, name: (peripherals[id] ?? pending[id])?.name)
        sessions[id] = session
        session.connect()
        return session
    }

    /// Ends the Scanner's use of a device. A link a web page also uses stays up.
    func disconnect(_ id: UUID) {
        sessions.removeValue(forKey: id)?.release()
    }

    func disconnectAll() {
        for id in Array(sessions.keys) { disconnect(id) }
    }
}
