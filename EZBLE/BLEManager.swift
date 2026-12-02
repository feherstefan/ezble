import Foundation
import CoreBluetooth
import Observation

/// Owns the CBCentralManager. Scans, keeps the device list and creates a
/// `PeripheralSession` for each device you connect to.
///
/// Speed: advertisements arrive many times per second per device. They are
/// collected in `pending` and published to the UI only every `refreshInterval`,
/// so the list redraws a few times a second instead of hundreds.
@Observable
final class BLEManager: NSObject, CBCentralManagerDelegate {
    private(set) var bluetoothState: CBManagerState = .unknown
    private(set) var isScanning = false
    private(set) var peripherals: [UUID: DiscoveredPeripheral] = [:]
    private(set) var sessions: [UUID: PeripheralSession] = [:]

    static let refreshInterval: TimeInterval = 0.5
    static let staleAfter: TimeInterval = 10
    static let connectTimeout: TimeInterval = 10

    @ObservationIgnored private var central: CBCentralManager!
    @ObservationIgnored private var pending: [UUID: DiscoveredPeripheral] = [:]
    @ObservationIgnored private var flushTimer: Timer?
    @ObservationIgnored private var wantsScan = false

    // MARK: Scanning

    func startScan() {
        wantsScan = true
        // Created on first use, so the Bluetooth prompt doesn't appear at app launch (PP-01).
        // Delegate callbacks on the main queue keep this simple; batching keeps the UI fast.
        if central == nil {
            central = CBCentralManager(delegate: self, queue: nil)
            return // scanning starts in centralManagerDidUpdateState
        }
        guard bluetoothState == .poweredOn, !isScanning else { return }
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        isScanning = true
        flushTimer?.invalidate()
        flushTimer = Timer.scheduledTimer(withTimeInterval: Self.refreshInterval, repeats: true) { [weak self] _ in
            self?.flush()
        }
    }

    func stopScan() {
        wantsScan = false
        if bluetoothState == .poweredOn { central.stopScan() }
        isScanning = false
        flushTimer?.invalidate()
        flushTimer = nil
        flush()
    }

    func clear() {
        pending.removeAll()
        peripherals = peripherals.filter { sessions[$0.key] != nil }
    }

    private func flush() {
        var updated = peripherals
        var changed = !pending.isEmpty
        for (id, entry) in pending { updated[id] = entry }
        pending.removeAll(keepingCapacity: true)

        if isScanning {
            let cutoff = Date().addingTimeInterval(-Self.staleAfter)
            let before = updated.count
            updated = updated.filter { $0.value.lastSeen >= cutoff || sessions[$0.key] != nil }
            changed = changed || updated.count != before
        }
        if changed { peripherals = updated }
    }

    // MARK: Connections

    /// Connects (or reconnects) and returns the session for this device.
    @discardableResult
    func connect(_ id: UUID) -> PeripheralSession? {
        let session: PeripheralSession
        if let existing = sessions[id] {
            session = existing
        } else {
            guard let peripheral = (pending[id] ?? peripherals[id])?.peripheral else { return nil }
            session = PeripheralSession(peripheral: peripheral)
            sessions[id] = session
        }
        guard bluetoothState == .poweredOn else {
            session.state = .failed("Bluetooth is off")
            return session
        }
        guard session.state != .connected, session.state != .connecting else { return session }

        session.state = .connecting
        central.connect(session.peripheral)

        DispatchQueue.main.asyncAfter(deadline: .now() + Self.connectTimeout) { [weak self, weak session] in
            guard let self, let session, session.state == .connecting else { return }
            session.state = .failed("Connection timed out")
            self.central.cancelPeripheralConnection(session.peripheral)
        }
        return session
    }

    func disconnect(_ id: UUID) {
        guard let session = sessions.removeValue(forKey: id) else { return }
        if bluetoothState == .poweredOn { central.cancelPeripheralConnection(session.peripheral) }
    }

    func disconnectAll() {
        for id in Array(sessions.keys) { disconnect(id) }
    }

    // MARK: CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        bluetoothState = central.state
        if central.state == .poweredOn {
            if wantsScan { startScan() }
        } else {
            isScanning = false
            flushTimer?.invalidate()
            flushTimer = nil
            for session in sessions.values { session.didDisconnect(nil) }
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let rssi = RSSI.intValue
        guard rssi != 127 else { return } // 127 means "RSSI not available"

        let id = peripheral.identifier
        var entry: DiscoveredPeripheral
        if let known = pending[id] ?? peripherals[id] {
            entry = known
            // Light smoothing so the number doesn't jump around on every packet.
            entry.rssi = Int((Double(known.rssi) * 0.6 + Double(rssi) * 0.4).rounded())
        } else {
            entry = DiscoveredPeripheral(id: id, peripheral: peripheral, rssi: rssi, lastSeen: Date())
        }
        entry.lastSeen = Date()

        if let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String {
            entry.name = name
        } else if entry.name == nil {
            entry.name = peripheral.name
        }
        if let connectable = advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber {
            entry.isConnectable = connectable.boolValue
        }
        if let uuids = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] {
            for uuid in uuids where !entry.serviceUUIDs.contains(uuid) { entry.serviceUUIDs.append(uuid) }
        }
        if let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data {
            entry.manufacturerData = data
        }
        if let tx = advertisementData[CBAdvertisementDataTxPowerLevelKey] as? NSNumber {
            entry.txPower = tx.intValue
        }
        pending[id] = entry
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        sessions[peripheral.identifier]?.didConnect()
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        sessions[peripheral.identifier]?.state = .failed(error?.localizedDescription ?? "Failed to connect")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        sessions[peripheral.identifier]?.didDisconnect(error)
    }
}
