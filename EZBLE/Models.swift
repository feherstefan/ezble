import Foundation
import CoreBluetooth

/// One device seen while scanning, merged from all of its advertisement packets.
struct DiscoveredPeripheral: Identifiable {
    let id: UUID
    var name: String?
    var rssi: Int
    var isConnectable: Bool = false
    var serviceUUIDs: [CBUUID] = []
    var manufacturerData: Data?
    var serviceData: [String: Data] = [:]
    var txPower: Int?
    var lastSeen: Date
    /// Smoothed signal strength over the last minute, about two samples a second.
    var history: [RSSISample] = []

    init(id: UUID, rssi: Int, lastSeen: Date) {
        self.id = id
        self.rssi = rssi
        self.lastSeen = lastSeen
    }

    mutating func record(rssi: Int, at date: Date) {
        if let last = history.last, date.timeIntervalSince(last.date) < 0.5 { return }
        history.append(RSSISample(date: date, rssi: rssi))
        let cutoff = date.addingTimeInterval(-BLEManager.historyWindow)
        if let first = history.first, first.date < cutoff { history.removeAll { $0.date < cutoff } }
    }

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

    /// Manufacturer data after the company ID.
    var manufacturerPayload: Data? {
        guard let data = manufacturerData, data.count > 2 else { return nil }
        return data.dropFirst(2)
    }
}

struct RSSISample: Identifiable {
    let date: Date
    let rssi: Int
    var id: Date { date }
}

/// A service and the characteristics discovered under it, by the core's ids.
struct ScanService: Identifiable {
    let id: String
    let uuid: CBUUID
    var characteristics: [ScanCharacteristic]
}

struct ScanCharacteristic: Identifiable, Hashable {
    let id: String
    let uuid: CBUUID
    let properties: CBCharacteristicProperties

    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct ScanDescriptor: Identifiable {
    let id = UUID()
    let uuid: CBUUID
    let data: Data?
    let text: String?
}

extension CBCharacteristicProperties {
    /// From the core's Web Bluetooth-style property flags.
    init(flags: [String: Bool]) {
        self = []
        if flags["broadcast"] == true { insert(.broadcast) }
        if flags["read"] == true { insert(.read) }
        if flags["writeWithoutResponse"] == true { insert(.writeWithoutResponse) }
        if flags["write"] == true { insert(.write) }
        if flags["notify"] == true { insert(.notify) }
        if flags["indicate"] == true { insert(.indicate) }
        if flags["authenticatedSignedWrites"] == true { insert(.authenticatedSignedWrites) }
    }
}

/// One read, write or notification for a characteristic.
struct LogEntry: Identifiable {
    enum Kind: String { case read, write, notify }
    let id = UUID()
    let date = Date()
    let kind: Kind
    let data: Data
}

enum BluetoothCompanies {
    /// A few common Bluetooth SIG company identifiers.
    static let names: [UInt16: String] = [
        0x0002: "Intel", 0x0006: "Microsoft", 0x000A: "Qualcomm", 0x000D: "Texas Instruments",
        0x000F: "Broadcom", 0x001D: "Qualcomm", 0x0030: "STMicroelectronics", 0x004C: "Apple",
        0x0059: "Nordic Semiconductor", 0x006B: "Polar", 0x0075: "Samsung", 0x0087: "Garmin",
        0x009E: "Bose", 0x00C4: "LG Electronics", 0x00E0: "Google", 0x012D: "Sony", 0x0131: "Cypress",
        0x0157: "Huami", 0x0171: "Amazon", 0x01DA: "Logitech", 0x02E5: "Espressif", 0x038F: "Xiaomi",
        0x0499: "Ruuvi", 0x094A: "Zwift", 0xFFFF: "Test (no company)",
    ]
}
