import Foundation
import CoreBluetooth
import Observation

/// Dev: the iPhone advertises one of the virtual devices as a real Bluetooth peripheral, so other
/// phones, computers and apps can find it, connect, read, write and subscribe.
///
/// iOS limits: an app may advertise only a local name and service UUIDs (no manufacturer data), the
/// name may be shortened, and advertising stops in the background (EZ BLE has no bluetooth-peripheral
/// background mode). Values are the virtual device's; setting one in the Virtual tab notifies
/// subscribed centrals. Faults apply: a failed read or write answers with an ATT error.
@MainActor @Observable
final class VirtualPeripheral: NSObject {
    static let shared = VirtualPeripheral()

    struct Event: Identifiable {
        let id = UUID()
        let date = Date()
        let text: String
    }

    /// The virtual device being advertised, if any.
    private(set) var advertising: UUID?
    private(set) var status = ""
    private(set) var subscribers = 0
    private(set) var events: [Event] = []

    @ObservationIgnored private var manager: CBPeripheralManager?
    @ObservationIgnored private var characteristicIDs: [ObjectIdentifier: String] = [:]
    @ObservationIgnored private var characteristics: [String: CBMutableCharacteristic] = [:]
    @ObservationIgnored private var centrals: [UUID: CBCentral] = [:]
    @ObservationIgnored private var pendingStart: UUID?
    @ObservationIgnored private var queued: [(CBMutableCharacteristic, Data)] = []
    /// Services iOS serves itself (GAP, GATT, Device Information, Battery): an app can't publish them.
    static let reservedServices: Set<String> = ["1800", "1801", "180A", "180F"]
    /// Reserved services the advertised device had to leave out, for the note on screen.
    private(set) var leftOut: [String] = []

    func start(_ deviceID: UUID) {
        stop()
        pendingStart = deviceID
        if let manager, manager.state == .poweredOn {
            publish(deviceID)
        } else if manager == nil {
            status = "Starting Bluetooth…"
            manager = CBPeripheralManager(delegate: self, queue: nil) // publishes once powered on
        } else {
            status = "Bluetooth is off."
        }
    }

    func stop() {
        pendingStart = nil
        guard let manager else { return }
        if manager.isAdvertising { manager.stopAdvertising() }
        manager.removeAllServices()
        if advertising != nil { log("Stopped advertising") }
        advertising = nil
        characteristicIDs = [:]
        characteristics = [:]
        centrals = [:]
        queued = []
        subscribers = 0
        status = ""
    }

    /// A value changed in the Virtual tab or through EZBLE.virtual: tell subscribed centrals.
    func valueChanged(_ deviceID: UUID, _ characteristic: String, _ data: Data) {
        guard advertising == deviceID, let target = characteristics[characteristic],
              !(target.subscribedCentrals ?? []).isEmpty else { return }
        send(data, on: target)
        log("Notified \(Self.name(target.uuid)): \(data.hexString)")
    }

    private func publish(_ deviceID: UUID) {
        guard let manager, let device = VirtualAdapter.shared.device(deviceID) else { return }
        pendingStart = nil
        var services: [CBMutableService] = []
        leftOut = []
        for (s, spec) in device.spec.services.enumerated() {
            let uuid = CBUUID(canonical: BLEUUID.canonical(spec.uuid))
            if Self.reservedServices.contains(uuid.uuidString.uppercased()) {
                leftOut.append(uuid.friendlyName ?? uuid.uuidString)
                continue
            }
            let service = CBMutableService(type: CBUUID(canonical: BLEUUID.canonical(spec.uuid)), primary: true)
            var list: [CBMutableCharacteristic] = []
            for (c, item) in spec.characteristics.enumerated() {
                var properties: CBCharacteristicProperties = []
                var permissions: CBAttributePermissions = []
                let p = Set(item.properties)
                if p.contains("read") { properties.insert(.read); permissions.insert(.readable) }
                if p.contains("write") { properties.insert(.write); permissions.insert(.writeable) }
                if p.contains("writeWithoutResponse") { properties.insert(.writeWithoutResponse); permissions.insert(.writeable) }
                if p.contains("notify") { properties.insert(.notify) }
                if p.contains("indicate") { properties.insert(.indicate) }
                // No cached value: every read is answered from the virtual device's current value.
                let characteristic = CBMutableCharacteristic(type: CBUUID(canonical: BLEUUID.canonical(item.uuid)),
                                                             properties: properties, value: nil, permissions: permissions)
                let cid = VirtualAdapter.Device.characteristicID(s, c)
                characteristicIDs[ObjectIdentifier(characteristic)] = cid
                characteristics[cid] = characteristic
                list.append(characteristic)
            }
            service.characteristics = list
            services.append(service)
        }
        services.forEach(manager.add)
        manager.startAdvertising([
            CBAdvertisementDataLocalNameKey: device.spec.name,
            CBAdvertisementDataServiceUUIDsKey: services.map(\.uuid),
        ])
        advertising = deviceID
        status = "Starting to advertise…"
    }

    private func send(_ data: Data, on characteristic: CBMutableCharacteristic) {
        guard let manager else { return }
        if !manager.updateValue(data, for: characteristic, onSubscribedCentrals: nil) {
            queued.append((characteristic, data)) // sent when the transmit queue has room
        }
    }

    private func log(_ text: String) {
        events.append(Event(text: text))
        if events.count > 50 { events.removeFirst(events.count - 50) }
    }

    private static func name(_ uuid: CBUUID) -> String { uuid.friendlyName ?? uuid.uuidString }

    private func device() -> VirtualAdapter.Device? { advertising.flatMap { VirtualAdapter.shared.device($0) } }
}

extension VirtualPeripheral: CBPeripheralManagerDelegate {
    nonisolated func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        MainActor.assumeIsolated {
            switch peripheral.state {
            case .poweredOn:
                if let id = pendingStart ?? advertising { advertising = nil; publish(id) }
            case .unauthorized:
                status = "Bluetooth isn't allowed for EZ BLE. Allow it in Settings."
            case .poweredOff:
                status = "Bluetooth is off."
                subscribers = 0
            default:
                break
            }
        }
    }

    nonisolated func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        MainActor.assumeIsolated {
            if let error {
                status = "Couldn't advertise: \(error.localizedDescription)"
                advertising = nil
            } else if let device = device() {
                status = "Advertising as \"\(device.spec.name)\""
                if !leftOut.isEmpty {
                    status += ". \(leftOut.joined(separator: " and ")) left out: iOS serves its own."
                }
                log("Advertising")
            }
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        guard let error else { return }
        MainActor.assumeIsolated { status = "Couldn't add \(Self.name(service.uuid)): \(error.localizedDescription)" }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        MainActor.assumeIsolated {
            centrals[central.identifier] = central
            subscribers += 1
            log("A central subscribed to \(Self.name(characteristic.uuid))")
            // Send the current value right away, as a sensor would on its next reading.
            if let cid = characteristicIDs[ObjectIdentifier(characteristic)], let target = characteristics[cid],
               let value = device()?.values[cid], !value.isEmpty {
                send(value, on: target)
            }
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        MainActor.assumeIsolated {
            subscribers = max(0, subscribers - 1)
            log("A central unsubscribed from \(Self.name(characteristic.uuid))")
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        MainActor.assumeIsolated {
            guard let device = device(), let cid = characteristicIDs[ObjectIdentifier(request.characteristic)] else {
                peripheral.respond(to: request, withResult: .attributeNotFound)
                return
            }
            if device.faults.failNextRead {
                device.faults.failNextRead = false
                VirtualAdapter.shared.setFaults(device.id, device.faults)
                peripheral.respond(to: request, withResult: .unlikelyError)
                log("Read \(Self.name(request.characteristic.uuid)): failed (virtual fault)")
                return
            }
            let value = device.values[cid] ?? Data()
            guard request.offset <= value.count else {
                peripheral.respond(to: request, withResult: .invalidOffset)
                return
            }
            request.value = value.subdata(in: request.offset..<value.count)
            let latency = device.faults.latency
            let answer = { peripheral.respond(to: request, withResult: .success) }
            if latency > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(latency), execute: answer) } else { answer() }
            log("Read \(Self.name(request.characteristic.uuid)): \(value.hexString)")
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        MainActor.assumeIsolated {
            guard let first = requests.first else { return }
            guard let device = device() else {
                peripheral.respond(to: first, withResult: .attributeNotFound)
                return
            }
            if device.faults.failNextWrite {
                device.faults.failNextWrite = false
                VirtualAdapter.shared.setFaults(device.id, device.faults)
                peripheral.respond(to: first, withResult: .unlikelyError)
                log("Write: failed (virtual fault)")
                return
            }
            for request in requests {
                guard let cid = characteristicIDs[ObjectIdentifier(request.characteristic)], let data = request.value else { continue }
                log("Write \(Self.name(request.characteristic.uuid)): \(data.hexString)")
                VirtualAdapter.shared.setValue(device.id, characteristic: cid, data)
                // An FTMS control point answers: 80, the op code, 01 (success).
                if request.characteristic.uuid == CBUUID(string: "2AD9"), let op = data.first {
                    let response = Data([0x80, op, 0x01])
                    VirtualAdapter.shared.setValue(device.id, characteristic: cid, response)
                }
            }
            peripheral.respond(to: first, withResult: .success)
        }
    }

    nonisolated func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        MainActor.assumeIsolated {
            while let (characteristic, data) = queued.first {
                guard peripheral.updateValue(data, for: characteristic, onSubscribedCentrals: nil) else { return }
                queued.removeFirst()
            }
        }
    }
}
