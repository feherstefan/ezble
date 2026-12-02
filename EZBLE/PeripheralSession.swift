import Foundation
import CoreBluetooth
import Observation

/// A connection to one device: its services, characteristics, values and log.
@Observable
final class PeripheralSession: NSObject, CBPeripheralDelegate {
    enum State: Equatable {
        case disconnected, connecting, connected
        case failed(String)
    }

    let peripheral: CBPeripheral
    var state: State = .disconnected
    private(set) var services: [ServiceItem] = []
    private(set) var values: [ObjectIdentifier: Data] = [:]
    private(set) var logs: [ObjectIdentifier: [LogEntry]] = [:]
    private(set) var notifying: Set<ObjectIdentifier> = []
    private(set) var lastError: String?

    static let maxLogEntries = 100

    @ObservationIgnored private var pendingReads: Set<ObjectIdentifier> = []

    init(peripheral: CBPeripheral) {
        self.peripheral = peripheral
        super.init()
        peripheral.delegate = self
    }

    // MARK: Called by BLEManager

    func didConnect() {
        state = .connected
        lastError = nil
        services = []
        peripheral.discoverServices(nil)
    }

    func didDisconnect(_ error: Error?) {
        notifying.removeAll()
        pendingReads.removeAll()
        if case .failed = state { return } // keep the first error, e.g. a timeout
        if let error {
            state = .failed(error.localizedDescription)
        } else {
            state = .disconnected
        }
    }

    // MARK: Actions

    func value(for characteristic: CBCharacteristic) -> Data? {
        values[ObjectIdentifier(characteristic)]
    }

    func read(_ characteristic: CBCharacteristic) {
        guard state == .connected else { return }
        pendingReads.insert(ObjectIdentifier(characteristic))
        peripheral.readValue(for: characteristic)
    }

    func write(_ data: Data, to characteristic: CBCharacteristic) {
        guard state == .connected else { return }
        let type: CBCharacteristicWriteType = characteristic.properties.contains(.write) ? .withResponse : .withoutResponse
        peripheral.writeValue(data, for: characteristic, type: type)
        append(.write, data, for: characteristic)
    }

    func setNotify(_ enabled: Bool, for characteristic: CBCharacteristic) {
        guard state == .connected else { return }
        peripheral.setNotifyValue(enabled, for: characteristic)
    }

    private func append(_ kind: LogEntry.Kind, _ data: Data, for characteristic: CBCharacteristic) {
        let key = ObjectIdentifier(characteristic)
        var log = logs[key] ?? []
        log.append(LogEntry(kind: kind, data: data))
        if log.count > Self.maxLogEntries { log.removeFirst(log.count - Self.maxLogEntries) }
        logs[key] = log
    }

    // MARK: CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error { lastError = error.localizedDescription; return }
        let found = peripheral.services ?? []
        services = found.map { ServiceItem(service: $0, characteristics: []) }
        for service in found { peripheral.discoverCharacteristics(nil, for: service) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if let error { lastError = error.localizedDescription }
        guard let index = services.firstIndex(where: { $0.service === service }) else { return }
        services[index].characteristics = service.characteristics ?? []
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        let key = ObjectIdentifier(characteristic)
        let wasRead = pendingReads.remove(key) != nil
        if let error { lastError = error.localizedDescription; return }
        guard let data = characteristic.value else { return }
        values[key] = data
        append(wasRead ? .read : .notify, data, for: characteristic)
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error { lastError = error.localizedDescription }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        if let error { lastError = error.localizedDescription }
        let key = ObjectIdentifier(characteristic)
        if characteristic.isNotifying { notifying.insert(key) } else { notifying.remove(key) }
    }
}
