import Foundation
import CoreBluetooth

extension Data {
    /// "01 A2 FF"
    var hexString: String {
        map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    /// Parses "01a2ff", "01 A2 FF", "0x01A2FF" or "01:A2:FF". Returns nil for anything else.
    init?(hexString: String) {
        var clean = hexString.replacingOccurrences(of: "0x", with: "", options: .caseInsensitive)
        clean.removeAll { $0.isWhitespace || $0 == ":" || $0 == "-" || $0 == "," }
        guard !clean.isEmpty, clean.count.isMultiple(of: 2), clean.allSatisfy(\.isHexDigit) else { return nil }
        var bytes = [UInt8]()
        bytes.reserveCapacity(clean.count / 2)
        var index = clean.startIndex
        while index < clean.endIndex {
            let next = clean.index(index, offsetBy: 2)
            guard let byte = UInt8(clean[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        self.init(bytes)
    }

    /// The value as text, when it is printable UTF-8.
    var utf8Preview: String? {
        guard !isEmpty, let text = String(data: self, encoding: .utf8) else { return nil }
        let printable = text.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
        return printable ? text : nil
    }
}

extension CBUUID {
    /// From the core's canonical 128-bit form. Standard Bluetooth UUIDs (0000xxxx-0000-1000-8000-00805f9b34fb)
    /// go back to their 16-bit form, which is the only form CoreBluetooth names ("Device Information").
    convenience init(canonical text: String) {
        let lower = text.lowercased()
        if lower.count == 36, lower.hasPrefix("0000"), lower.hasSuffix("-0000-1000-8000-00805f9b34fb") {
            self.init(string: String(lower.dropFirst(4).prefix(4)))
        } else {
            self.init(string: text)
        }
    }

    /// CoreBluetooth names well-known UUIDs ("Battery", "Heart Rate"…). Nil for custom ones.
    var friendlyName: String? {
        let name = description
        return name == uuidString ? nil : name
    }
}

extension CBCharacteristicProperties {
    var names: [String] {
        var result: [String] = []
        if contains(.broadcast) { result.append("Broadcast") }
        if contains(.read) { result.append("Read") }
        if contains(.write) { result.append("Write") }
        if contains(.writeWithoutResponse) { result.append("Write No Response") }
        if contains(.notify) { result.append("Notify") }
        if contains(.indicate) { result.append("Indicate") }
        if contains(.authenticatedSignedWrites) { result.append("Signed Write") }
        if contains(.extendedProperties) { result.append("Extended") }
        return result
    }
}

extension CBManagerState {
    var message: String {
        switch self {
        case .poweredOff: "Turn on Bluetooth in Control Center or Settings."
        case .unauthorized: "Allow Bluetooth for EZ BLE in Settings → Privacy & Security → Bluetooth."
        case .unsupported: "This device doesn't support Bluetooth Low Energy."
        case .resetting: "Bluetooth is restarting…"
        default: "Waiting for Bluetooth…"
        }
    }
}
