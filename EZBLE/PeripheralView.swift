import SwiftUI
import CoreBluetooth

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
                    if let info, !notFound { LapNumber(rssi: info.rssi) }
                }
                .padding(.vertical, 6)
                .listRowBackground(Track.lane.lane(statusLane))
                LabeledContent("UUID") {
                    Text(id.uuidString)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
                if let info {
                    LabeledContent("RSSI", value: "\(info.rssi) dBm")
                    LabeledContent("Connectable", value: info.isConnectable ? "Yes" : "No")
                    if let tx = info.txPower { LabeledContent("TX power", value: "\(tx) dBm") }
                    if let company = info.companyName { LabeledContent("Manufacturer", value: company) }
                    if let data = info.manufacturerData {
                        LabeledContent("Manufacturer data") {
                            Text(data.hexString)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                        }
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
                        ForEach(item.characteristics, id: \.self) { characteristic in
                            NavigationLink {
                                CharacteristicView(session: session, characteristic: characteristic)
                            } label: {
                                CharacteristicRow(characteristic: characteristic,
                                                  value: session.value(for: characteristic))
                            }
                        }
                    } header: {
                        UUIDHeader(uuid: item.service.uuid)
                    }
                }
            }
        }
        .navigationTitle(info?.displayName ?? session?.peripheral.name ?? "Device")
        .scrollContentBackground(.hidden)
        .background(Track.ground) // the arena floor, not the system grouped grey
        .scannerBand(info?.displayName ?? session?.peripheral.name ?? "Device")
        .toolbar {
            if let state = session?.state, state == .disconnected || isFailed(state) {
                Button("Reconnect") { session = ble.connect(id) }
            }
        }
        .task {
            guard session == nil else { return }
            session = ble.connect(id)
            notFound = session == nil
        }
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
    let characteristic: CBCharacteristic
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
                Text(value.utf8Preview.map { "\"\($0)\"" } ?? value.hexString)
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
