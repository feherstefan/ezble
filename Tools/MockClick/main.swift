// MockClick: a fake Zwift Click V2 pod on a Mac, for testing EZ BLE's Click support without hardware.
// macOS can't advertise manufacturer data, so it is found by its "Zwift Click" name instead of
// Zwift's company ID. Commands (one per line, appended to the command file):
//   tap <A|B|Y|Z|PLUS|UP|DOWN|LEFT|RIGHT|MINUS>   press and release
//   hold <button> / release                      press without releasing / release everything
//   challenge                                    send an FF 03 unlock challenge
//   quit
import CoreBluetooth
import Foundation

let service = CBUUID(string: "00000001-19CA-4651-86E5-FA29DCDD09D1")
let asyncUUID = CBUUID(string: "00000002-19CA-4651-86E5-FA29DCDD09D1")
let rxUUID = CBUUID(string: "00000003-19CA-4651-86E5-FA29DCDD09D1")
let txUUID = CBUUID(string: "00000004-19CA-4651-86E5-FA29DCDD09D1")
let bits: [String: UInt32] = ["LEFT": 0x1, "UP": 0x2, "RIGHT": 0x4, "DOWN": 0x8, "A": 0x10, "B": 0x20,
                              "Y": 0x40, "Z": 0x80, "MINUS": 0x100, "PLUS": 0x1000]
let allReleased: UInt32 = 0x11FF

func log(_ s: String) {
    let t = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withTime, .withColonSeparatorInTime])
    print("[\(t)] \(s)"); fflush(stdout)
}
func hex(_ d: Data) -> String { d.map { String(format: "%02x", $0) }.joined(separator: " ") }
func varint(_ v: UInt32) -> [UInt8] {
    var v = v, out: [UInt8] = []
    repeat { var b = UInt8(v & 0x7F); v >>= 7; if v != 0 { b |= 0x80 }; out.append(b) } while v != 0
    return out
}

final class Mock: NSObject, CBPeripheralManagerDelegate {
    var manager: CBPeripheralManager!
    let async = CBMutableCharacteristic(type: asyncUUID, properties: [.notify], value: nil, permissions: [.readable])
    let rx = CBMutableCharacteristic(type: rxUUID, properties: [.write, .writeWithoutResponse], value: nil, permissions: [.writeable])
    let tx = CBMutableCharacteristic(type: txUUID, properties: [.indicate], value: nil, permissions: [.readable])
    var pending: [(CBMutableCharacteristic, Data)] = []
    var pressed: UInt32 = 0

    override init() { super.init(); manager = CBPeripheralManager(delegate: self, queue: .main) }

    func peripheralManagerDidUpdateState(_ p: CBPeripheralManager) {
        log("bluetooth state \(p.state.rawValue) (5 = on)")
        guard p.state == .poweredOn else { return }
        let s = CBMutableService(type: service, primary: true)
        s.characteristics = [async, rx, tx]
        p.add(s)
    }
    func peripheralManager(_ p: CBPeripheralManager, didAdd s: CBService, error: Error?) {
        if let error { log("add failed: \(error)"); return }
        p.startAdvertising([CBAdvertisementDataLocalNameKey: "Zwift Click", CBAdvertisementDataServiceUUIDsKey: [service]])
    }
    func peripheralManagerDidStartAdvertising(_ p: CBPeripheralManager, error: Error?) {
        log(error.map { "advertising failed: \($0)" } ?? "advertising as \"Zwift Click\"")
    }
    func peripheralManager(_ p: CBPeripheralManager, central: CBCentral, didSubscribeTo c: CBCharacteristic) {
        log("subscribed to \(c.uuid == asyncUUID ? "async" : "sync-tx")")
    }
    func peripheralManager(_ p: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom c: CBCharacteristic) {
        log("unsubscribed from \(c.uuid == asyncUUID ? "async" : "sync-tx")")
    }
    func peripheralManager(_ p: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        for r in requests {
            let v = r.value ?? Data()
            let text = v.starts(with: Data("RideOn".utf8)) ? "RideOn \(hex(v.dropFirst(6)))" : hex(v)
            log("sync-rx: \(text)")
            if v.starts(with: Data("RideOn".utf8)) && v.count > 6 { send(tx, Data("RideOn".utf8)) } // echo on handshake
        }
        if let first = requests.first { p.respond(to: first, withResult: .success) }
    }
    func peripheralManagerIsReady(toUpdateSubscribers p: CBPeripheralManager) { flush() }

    func send(_ c: CBMutableCharacteristic, _ d: Data) { pending.append((c, d)); flush() }
    func flush() {
        while let (c, d) = pending.first {
            guard manager.updateValue(d, for: c, onSubscribedCentrals: nil) else { return }
            pending.removeFirst()
            if c === async { log("async: \(hex(d))") }
        }
    }
    func frame() {
        send(async, Data([0x23, 0x08] + varint(allReleased & ~pressed)))
    }
}

let mock = Mock()
let path = CommandLine.arguments.dropFirst().first ?? "/tmp/mockclick.cmd"
FileManager.default.createFile(atPath: path, contents: nil)
let handle = FileHandle(forReadingAtPath: path)!
handle.seekToEndOfFile()
log("reading commands from \(path)")
Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
    let data = handle.readDataToEndOfFile()
    guard !data.isEmpty else { return }
    for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
        let w = line.split(separator: " ").map { $0.uppercased() }
        switch w.first {
        case "TAP" where w.count > 1 && bits[w[1]] != nil:
            mock.pressed |= bits[w[1]]!; mock.frame()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { mock.pressed &= ~bits[w[1]]!; mock.frame() }
        case "HOLD" where w.count > 1 && bits[w[1]] != nil:
            mock.pressed |= bits[w[1]]!; mock.frame()
        case "RELEASE":
            mock.pressed = 0; mock.frame()
        case "CHALLENGE":
            mock.send(mock.async, Data([0xFF, 0x03, 0x00, 0x0A, 0x04, 0xDE, 0xAD, 0xBE, 0xEF]))
        case "QUIT": exit(0)
        default: log("unknown: \(line)")
        }
    }
}
RunLoop.main.run()
