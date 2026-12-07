// CentralProbe: a Bluetooth central on a Mac, for testing EZ BLE's "Advertise from this iPhone".
// Scans for a device by name, connects, reads every readable characteristic, subscribes to every
// notify/indicate one, and logs what arrives. Usage: CentralProbe "<name>" [seconds]
import CoreBluetooth
import Foundation

let target = CommandLine.arguments.dropFirst().first ?? "Virtual HR strap"
let seconds = Double(CommandLine.arguments.dropFirst(2).first ?? "120") ?? 120

func log(_ s: String) {
    let t = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withTime, .withColonSeparatorInTime])
    print("[\(t)] \(s)"); fflush(stdout)
}
func hex(_ d: Data?) -> String { (d ?? Data()).map { String(format: "%02x", $0) }.joined(separator: " ") }

final class Probe: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    var central: CBCentralManager!
    var device: CBPeripheral?

    override init() { super.init(); central = CBCentralManager(delegate: self, queue: .main) }

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        log("bluetooth state \(c.state.rawValue) (5 = on)")
        if c.state == .poweredOn { c.scanForPeripherals(withServices: nil); log("scanning for \"\(target)\"") }
    }
    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData ad: [String: Any], rssi: NSNumber) {
        let name = ad[CBAdvertisementDataLocalNameKey] as? String ?? p.name ?? ""
        let services = (ad[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        // iOS may shorten or drop an advertised name, so a prefix of the target counts, and so does
        // advertising the Heart Rate service (180D) from an iOS device.
        let byName = name.count >= 6 && (name.hasPrefix(target) || target.hasPrefix(name))
        let byService = services.contains(CBUUID(string: "180D"))
        if byService && !byName { log("saw 180D from \"\(name)\" \(p.identifier)") }
        guard device == nil, byName || byService else { return }
        log("found \"\(name)\" rssi \(rssi) services \((ad[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? [])")
        device = p; p.delegate = self; c.stopScan(); c.connect(p)
    }
    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) { log("connected"); p.discoverServices(nil) }
    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) { log("connect failed: \(error?.localizedDescription ?? "?")") }
    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) { log("disconnected \(error?.localizedDescription ?? "")") }
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        for s in p.services ?? [] { log("service \(s.uuid)"); p.discoverCharacteristics(nil, for: s) }
    }
    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        for ch in s.characteristics ?? [] {
            log("  characteristic \(ch.uuid) props \(ch.properties.rawValue)")
            if ch.properties.contains(.read) { p.readValue(for: ch) }
            if ch.properties.contains(.notify) || ch.properties.contains(.indicate) { p.setNotifyValue(true, for: ch) }
        }
    }
    func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        if let error { log("value \(ch.uuid) error: \(error.localizedDescription)"); return }
        log("value \(ch.uuid): \(hex(ch.value))")
    }
    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor ch: CBCharacteristic, error: Error?) {
        log("subscribed \(ch.uuid): \(ch.isNotifying) \(error?.localizedDescription ?? "")")
    }
}

let probe = Probe()
DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { log("done"); exit(0) }
RunLoop.main.run()
