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

    /// CoreBluetooth names well-known UUIDs ("Battery", "Heart Rate"…); EZ BLE adds the fitness and
    /// remote ones it leaves out. Nil for custom ones.
    var friendlyName: String? {
        let name = description
        if name != uuidString { return name }
        return Self.extraNames[uuidString.uppercased()]
    }

    private static let extraNames: [String: String] = [
        "1816": "Cycling Speed and Cadence", "1818": "Cycling Power", "1826": "Fitness Machine",
        "2A5B": "CSC Measurement", "2A5C": "CSC Feature", "2A5D": "Sensor Location",
        "2A63": "Cycling Power Measurement", "2A65": "Cycling Power Feature", "2A66": "Cycling Power Control Point",
        "2ACC": "Fitness Machine Feature", "2AD2": "Indoor Bike Data", "2AD3": "Training Status",
        "2AD6": "Supported Resistance Level Range", "2AD8": "Supported Power Range",
        "2AD9": "Fitness Machine Control Point", "2ADA": "Fitness Machine Status",
        "D273F680-D548-419D-B9D1-FA0472345229": "OpenBikeControl",
        "D273F681-D548-419D-B9D1-FA0472345229": "OBC Button State",
        "D273F682-D548-419D-B9D1-FA0472345229": "OBC Haptic Feedback",
        "D273F683-D548-419D-B9D1-FA0472345229": "OBC App Information",
    ]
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
