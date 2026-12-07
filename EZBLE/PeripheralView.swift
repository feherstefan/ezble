import SwiftUI
import CoreBluetooth
import Charts

struct PeripheralView: View {
    let id: UUID
    @Environment(BLEManager.self) private var ble
    @State private var session: PeripheralSession?
    @State private var notFound = false

    private var statusLane: LaneState {
        if notFound { return .faint }
        switch session?.state ?? .connecting {
        case .connected: return .live
        case .connecting: return .available
        case .disconnected, .failed: return .faint
        }
    }

    private var title: String { ble.peripherals[id]?.displayName ?? session?.name ?? "Device" }

    var body: some View {
        let info = ble.peripherals[id]
        List {
            Section("Device") {
                // The status is a lane: its line says live / connecting / out of reach, as in the lists.
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Status").font(.footnote).foregroundStyle(.secondary)
                        if notFound {
                            WarningText("Device no longer in range") // red is reserved for live
                        } else {
                            StatusLabel(state: session?.state ?? .connecting)
                        }
                    }
                    Spacer(minLength: 8)
                    if let rssi = session?.rssiHistory.last?.rssi ?? info?.rssi, !notFound { LapNumber(rssi: rssi) }
                }
                .padding(.vertical, 6)
                .listRowBackground(Track.lane.lane(statusLane))
                if let session, !session.ownsLink, session.state == .connected {
                    Text("A web page is also connected to this device. The Scanner won't disconnect it, and turning notifications off affects the page too.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                LabeledContent("UUID") {
                    Text(id.uuidString)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
                if let max = session?.maxWriteLength {
                    LabeledContent("Max write", value: "\(max) bytes")
                }
            }

            signalSection(info: info)

            if let info { advertisementSection(info) }

            if let session, session.state == .connected {
                if session.services.isEmpty {
                    Section {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Discovering services…").foregroundStyle(.secondary)
                        }
                    }
                }
                ForEach(session.services) { item in
                    Section {
                        if item.characteristics.isEmpty {
                            Text("No characteristics").foregroundStyle(.secondary)
                        }
                        ForEach(item.characteristics) { characteristic in
                            NavigationLink {
                                CharacteristicView(session: session, characteristic: characteristic)
                            } label: {
                                CharacteristicRow(characteristic: characteristic,
                                                  value: session.value(for: characteristic))
                            }
                        }
                    } header: {
                        UUIDHeader(uuid: item.uuid)
                    }
                }
            }
        }
        .navigationTitle(title)
        .scrollContentBackground(.hidden)
        .background(Track.ground) // the arena floor, not the system grouped grey
        .scannerBand(title)
        .toolbar {
            if let state = session?.state, state == .disconnected || isFailed(state) {
                Button("Reconnect") { session = ble.connect(id) }
            }
            if let session {
                ShareLink(item: session.export(advertisement: info)) { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel("Export this device's log")
            }
        }
        .task {
            guard session == nil else { return }
            session = ble.connect(id)
            notFound = session == nil
        }
    }

    @ViewBuilder
    private func signalSection(info: DiscoveredPeripheral?) -> some View {
        let samples = session?.state == .connected ? (session?.rssiHistory ?? []) : (info?.history ?? [])
        if samples.count > 1 {
            Section {
                Chart(samples) { sample in
                    LineMark(x: .value("Time", sample.date), y: .value("RSSI", sample.rssi))
                        .foregroundStyle(Track.measure)
                        .interpolationMethod(.monotone)
                }
                .chartYScale(domain: -100 ... -20)
                .chartYAxis { AxisMarks(values: [-100, -80, -60, -40, -20]) }
                .chartXAxis { AxisMarks(values: .stride(by: .second, count: 15)) { _ in AxisGridLine() } }
                .frame(height: 140)
                .accessibilityLabel("Signal strength over the last minute, now \(samples.last?.rssi ?? 0) dBm")
            } header: {
                Text("Signal, last minute")
            } footer: {
                Text(session?.state == .connected ? "Read from the connection about once a second." : "From advertisements while scanning.")
            }
        }
    }

    private func advertisementSection(_ info: DiscoveredPeripheral) -> some View {
        Section("Advertisement") {
            LabeledContent("Connectable", value: info.isConnectable ? "Yes" : "No")
            if let tx = info.txPower { LabeledContent("TX power", value: "\(tx) dBm") }
            if let company = info.companyName { LabeledContent("Manufacturer", value: company) }
            if let payload = info.manufacturerPayload {
                LabeledContent("Manufacturer data") { hexText(payload) }
            }
            ForEach(info.serviceData.sorted(by: { $0.key < $1.key }), id: \.key) { uuid, data in
                let name = CBUUID(canonical: uuid).friendlyName ?? BLEUUID.short(CBUUID(canonical: uuid))
                LabeledContent("Service data · \(name)") { hexText(data) }
            }
            if !info.serviceUUIDs.isEmpty {
                LabeledContent("Advertised services") {
                    Text(info.serviceUUIDs.map { $0.friendlyName ?? $0.uuidString }.joined(separator: "\n"))
                        .font(.caption)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
    }

    private func hexText(_ data: Data) -> some View {
        Text(data.hexString)
            .font(.caption.monospaced())
            .multilineTextAlignment(.trailing)
            .textSelection(.enabled)
    }

    private func isFailed(_ state: PeripheralSession.State) -> Bool {
        if case .failed = state { return true }
        return false
    }
}

struct StatusLabel: View {
    let state: PeripheralSession.State

    var body: some View {
        switch state {
        case .connecting:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Connecting…")
            }
        case .connected:
            // Live is the sprinter's line.
            Label("Connected", systemImage: "circle.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(Track.sprint)
        case .disconnected:
            Text("Disconnected").foregroundStyle(.secondary)
        case .failed(let message):
            // Errors keep their own mark, so they never read as "live" red.
            WarningText(message)
        }
    }
}

struct UUIDHeader: View {
    let uuid: CBUUID

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(uuid.friendlyName ?? "Custom service")
            Text(uuid.uuidString).font(.caption2.monospaced()).textCase(nil)
        }
    }
}

struct CharacteristicRow: View {
    let characteristic: ScanCharacteristic
    let value: Data?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(characteristic.uuid.friendlyName ?? characteristic.uuid.uuidString)
                .font(characteristic.uuid.friendlyName == nil ? .caption.monospaced() : .subheadline)
            if characteristic.uuid.friendlyName != nil {
                Text(characteristic.uuid.uuidString)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }
            Text(characteristic.properties.names.joined(separator: " · "))
                .font(.caption2)
                .foregroundStyle(.secondary) // blue is reserved for saved
            if let value {
                Text(StandardValue.describe(characteristic.uuid, value) ?? value.utf8Preview.map { "\"\($0)\"" } ?? value.hexString)
                    .font(.caption.monospaced())
                    .lineLimit(1)
            }
        }
    }
}

/// An error or warning: a yellow triangle and plain text, so red stays reserved for "live".
/// A plain HStack, because a Label inside LabeledContent stretches the row to the card's height.
struct WarningText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .symbolRenderingMode(.multicolor)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Plain-language readings of a few standard characteristics and descriptors.
enum StandardValue {
    static func describe(_ uuid: CBUUID, _ data: Data) -> String? {
        let b = [UInt8](data)
        switch uuid.uuidString.uppercased() {
        case "2A19":
            return b.first.map { "\($0) % battery" }
        case "2902":
            guard let first = b.first else { return nil }
            var parts: [String] = []
            if first & 1 != 0 { parts.append("notifications on") }
            if first & 2 != 0 { parts.append("indications on") }
            return parts.isEmpty ? "notifications off" : parts.joined(separator: ", ")
        case "2A37", "2A63", "2AD2":
            guard let reading = TelemetryDecoder.decode(uuid, data) else { return nil }
            return [reading.power.map { "\($0) W" }, reading.cadence.map { "\($0) rpm" }, reading.heartRate.map { "\($0) bpm" }]
                .compactMap { $0 }.joined(separator: " · ")
        default:
            return nil
        }
    }
}
