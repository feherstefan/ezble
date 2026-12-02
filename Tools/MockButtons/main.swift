// MockButtons: a fake OpenBikeControl handlebar remote that runs on a Mac, for testing
// suffer.online's "Handlebar buttons" inside EZ BLE without real hardware.
//
// It advertises the OpenBikeControl service (d273f680-…), notifies button presses on the
// Button State characteristic, and logs what the app writes (app info, haptics).
// Commands are read line by line from the file given as the first argument (default
// /tmp/mockbuttons.cmd), so another shell can drive it: `echo harder >> /tmp/mockbuttons.cmd`.
//   harder easier next previous pause resume erg   press and release that button
//   raw <hex>                                      notify these bytes as-is
//   quit
import CoreBluetooth
import Foundation

let serviceUUID = CBUUID(string: "d273f680-d548-419d-b9d1-fa0472345229")
let buttonUUID = CBUUID(string: "d273f681-d548-419d-b9d1-fa0472345229")
let hapticUUID = CBUUID(string: "d273f682-d548-419d-b9d1-fa0472345229")
let appInfoUUID = CBUUID(string: "d273f683-d548-419d-b9d1-fa0472345229")
let buttons: [String: UInt8] = ["harder": 0x30, "easier": 0x31, "next": 0x32, "pause": 0x33,
                                "resume": 0x34, "previous": 0x36, "erg": 0x38]

func log(_ s: String) {
    let t = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withTime, .withColonSeparatorInTime])
    print("[\(t)] \(s)"); fflush(stdout)
}
func hex(_ d: Data) -> String { d.map { String(format: "%02x", $0) }.joined(separator: " ") }

final class Mock: NSObject, CBPeripheralManagerDelegate {
    var manager: CBPeripheralManager!
    let button = CBMutableCharacteristic(type: buttonUUID, properties: [.read, .notify], value: nil, permissions: [.readable])
    let haptic = CBMutableCharacteristic(type: hapticUUID, properties: [.write, .writeWithoutResponse], value: nil, permissions: [.writeable])
    let appInfo = CBMutableCharacteristic(type: appInfoUUID, properties: [.write, .writeWithoutResponse], value: nil, permissions: [.writeable])
    var subscribers: [CBCentral] = []
    var pending: [Data] = []
    var last = Data([0x01])

    override init() {
        super.init()
        manager = CBPeripheralManager(delegate: self, queue: .main)
    }

    func peripheralManagerDidUpdateState(_ p: CBPeripheralManager) {
        log("bluetooth state \(p.state.rawValue) (5 = on)")
        guard p.state == .poweredOn else { return }
        let service = CBMutableService(type: serviceUUID, primary: true)
        service.characteristics = [button, haptic, appInfo]
        // macOS doesn't let apps publish Device Information (0x180A), so only the OBC service is offered.
        p.add(service)
    }

    func peripheralManager(_ p: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if let error { log("add service failed: \(error)"); return }
        guard service.uuid == serviceUUID else { return }
        p.startAdvertising([CBAdvertisementDataLocalNameKey: "EZ Mock Buttons",
                            CBAdvertisementDataServiceUUIDsKey: [serviceUUID]])
    }

    func peripheralManagerDidStartAdvertising(_ p: CBPeripheralManager, error: Error?) {
        log(error.map { "advertising failed: \($0)" } ?? "advertising as \"EZ Mock Buttons\"")
    }

    func peripheralManager(_ p: CBPeripheralManager, central: CBCentral, didSubscribeTo c: CBCharacteristic) {
        subscribers.append(central)
        log("subscribed: \(central.identifier) mtu=\(central.maximumUpdateValueLength)")
    }

    func peripheralManager(_ p: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom c: CBCharacteristic) {
        subscribers.removeAll { $0.identifier == central.identifier }
        log("unsubscribed: \(central.identifier)")
    }

    func peripheralManager(_ p: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        request.value = last
        p.respond(to: request, withResult: .success)
        log("read button state")
    }

    func peripheralManager(_ p: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        for r in requests {
            let v = r.value ?? Data()
            switch r.characteristic.uuid {
            case appInfoUUID:
                log("app info: \(hex(v)) \(describeAppInfo(v))")
            case hapticUUID:
                log("haptic: \(hex(v))")
            default:
                log("write \(r.characteristic.uuid): \(hex(v))")
            }
        }
        if let first = requests.first { p.respond(to: first, withResult: .success) }
    }

    func peripheralManagerIsReady(toUpdateSubscribers p: CBPeripheralManager) { flush() }

    func send(_ data: Data) {
        pending.append(data)
        flush()
    }

    private func flush() {
        while let next = pending.first {
            guard manager.updateValue(next, for: button, onSubscribedCentrals: nil) else { return }
            last = next
            pending.removeFirst()
            log("notified \(hex(next)) to \(subscribers.count) subscriber(s)")
        }
    }

    func press(_ id: UInt8) {
        send(Data([0x01, id, 0x01]))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { self.send(Data([0x01, id, 0x00])) }
    }

    func describeAppInfo(_ v: Data) -> String {
        let b = [UInt8](v)
        guard b.count > 3, b[0] == 0x04 else { return "" }
        var i = 2
        func str() -> String? {
            guard i < b.count else { return nil }
            let n = Int(b[i]); i += 1
            guard i + n <= b.count else { return nil }
            defer { i += n }
            return String(decoding: b[i..<i + n], as: UTF8.self)
        }
        let id = str() ?? "?", version = str() ?? "?"
        let ids = i < b.count ? b[(i + 1)...].map { String(format: "0x%02x", $0) }.joined(separator: ",") : ""
        return "(app \(id) \(version), buttons \(ids))"
    }
}

let mock = Mock()
let commandPath = CommandLine.arguments.dropFirst().first ?? "/tmp/mockbuttons.cmd"
FileManager.default.createFile(atPath: commandPath, contents: nil)
let handle = FileHandle(forReadingAtPath: commandPath)!
handle.seekToEndOfFile()
log("reading commands from \(commandPath)")

Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
    let data = handle.readDataToEndOfFile()
    guard !data.isEmpty else { return }
    for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
        let words = line.split(separator: " ").map(String.init)
        guard let command = words.first?.lowercased() else { continue }
        if let id = buttons[command] {
            log("press \(command)")
            mock.press(id)
        } else if command == "raw" {
            let bytes = words.dropFirst().compactMap { UInt8($0, radix: 16) }
            mock.send(Data(bytes))
        } else if command == "quit" {
            exit(0)
        } else {
            log("unknown command: \(line)")
        }
    }
}
RunLoop.main.run()
