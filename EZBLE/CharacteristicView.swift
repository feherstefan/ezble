import SwiftUI
import CoreBluetooth

struct CharacteristicView: View {
    let session: PeripheralSession
    let characteristic: CBCharacteristic

    @State private var input = ""
    @State private var inputIsHex = true
    @State private var inputError: String?

    private var key: ObjectIdentifier { ObjectIdentifier(characteristic) }
    private var props: CBCharacteristicProperties { characteristic.properties }
    private var canRead: Bool { props.contains(.read) }
    private var canWrite: Bool { props.contains(.write) || props.contains(.writeWithoutResponse) }
    private var canNotify: Bool { props.contains(.notify) || props.contains(.indicate) }
    private var isConnected: Bool { session.state == .connected }

    var body: some View {
        List {
            Section("Info") {
                LabeledContent("UUID") {
                    Text(characteristic.uuid.uuidString)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
                LabeledContent("Properties", value: props.names.joined(separator: ", "))
            }

            Section("Value") {
                if let value = session.values[key] {
                    Text(value.isEmpty ? "(empty)" : value.hexString)
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                    if let text = value.utf8Preview {
                        Text("\"\(text)\"").textSelection(.enabled)
                    }
                    Text(value.count == 1 ? "1 byte" : "\(value.count) bytes")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(canRead ? "No value yet" : "Not readable — use notifications if available")
                        .foregroundStyle(.secondary)
                }
                if canRead {
                    Button("Read") { session.read(characteristic) }
                        .disabled(!isConnected)
                }
                if canNotify {
                    Toggle(props.contains(.notify) ? "Notifications" : "Indications", isOn: Binding(
                        get: { session.notifying.contains(key) },
                        set: { session.setNotify($0, for: characteristic) }
                    ))
                    .disabled(!isConnected)
                }
            }

            if canWrite {
                Section {
                    Picker("Format", selection: $inputIsHex) {
                        Text("Hex").tag(true)
                        Text("Text").tag(false)
                    }
                    .pickerStyle(.segmented)
                    TextField(inputIsHex ? "01 02 FF" : "Hello", text: $input)
                        .font(.body.monospaced())
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .onSubmit(write)
                    if let inputError {
                        WarningText(inputError).font(.caption) // red is reserved for live
                    }
                    Button("Write", action: write)
                        .disabled(input.isEmpty || !isConnected)
                } header: {
                    Text("Write")
                } footer: {
                    Text(props.contains(.write) ? "Writes with response." : "Writes without response.")
                }
            }

            if let log = session.logs[key], !log.isEmpty {
                Section("Log") {
                    ForEach(log.reversed()) { entry in
                        LogRow(entry: entry)
                    }
                }
            }

            if let error = session.lastError {
                Section("Last error") {
                    WarningText(error)
                }
            }
        }
        .navigationTitle(characteristic.uuid.friendlyName ?? "Characteristic")
        .scrollContentBackground(.hidden)
        .background(Track.ground) // the arena floor, not the system grouped grey
        .scannerBand(characteristic.uuid.friendlyName ?? "Characteristic")
        .onAppear {
            if canRead && session.values[key] == nil { session.read(characteristic) }
        }
    }

    private func write() {
        let data: Data?
        if inputIsHex {
            data = Data(hexString: input)
        } else {
            data = input.data(using: .utf8)
        }
        guard let data, !data.isEmpty else {
            inputError = inputIsHex ? "Enter hex bytes, e.g. 01 A2 FF" : "Enter some text"
            return
        }
        inputError = nil
        session.write(data, to: characteristic)
    }
}

struct LogRow: View {
    let entry: LogEntry

    private var label: String {
        switch entry.kind {
        case .read: "READ"
        case .write: "WRITE"
        case .notify: "NOTIFY"
        }
    }

    private var color: Color {
        switch entry.kind {
        // Red and blue are reserved for live/saved; operation kinds are told apart by their word.
        case .read: Color.secondary
        case .write: Track.measure
        case .notify: Track.measure
        }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.caption2.bold())
                .foregroundStyle(color)
                .frame(width: 52, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.data.isEmpty ? "(empty)" : entry.data.hexString)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                Text(entry.date, format: .dateTime.hour().minute().second())
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
