import Foundation
import CoreBluetooth

/// One device seen while scanning, merged from all of its advertisement packets.
struct DiscoveredPeripheral: Identifiable {
    let id: UUID
    let peripheral: CBPeripheral
    var name: String?
    var rssi: Int
    var isConnectable: Bool = false
    var serviceUUIDs: [CBUUID] = []
    var manufacturerData: Data?
    var txPower: Int?
    var lastSeen: Date

    var displayName: String { name ?? "Unnamed" }

    /// Manufacturer data starts with a 16-bit little-endian Bluetooth SIG company ID.
    var companyID: UInt16? {
        guard let data = manufacturerData, data.count >= 2 else { return nil }
        return UInt16(data[data.startIndex]) | UInt16(data[data.startIndex + 1]) << 8
    }

    var companyName: String? {
        guard let companyID else { return nil }
        return BluetoothCompanies.names[companyID] ?? String(format: "Company 0x%04X", companyID)
    }
}

/// A service and the characteristics discovered under it.
struct ServiceItem: Identifiable {
    let service: CBService
    var characteristics: [CBCharacteristic]
    var id: ObjectIdentifier { ObjectIdentifier(service) }
}

/// One read, write or notification for a characteristic.
struct LogEntry: Identifiable {
    enum Kind { case read, write, notify }
    let id = UUID()
    let date = Date()
    let kind: Kind
    let data: Data
}

enum BluetoothCompanies {
    /// A few common Bluetooth SIG company identifiers.
    static let names: [UInt16: String] = [
        0x0006: "Microsoft",
        0x004C: "Apple",
        0x0059: "Nordic Semiconductor",
        0x0075: "Samsung",
        0x0087: "Garmin",
        0x00E0: "Google",
        0x0131: "Cypress",
        0x0157: "Huami",
        0x0171: "Amazon",
        0x02E5: "Espressif",
        0x038F: "Xiaomi",
    ]
}
