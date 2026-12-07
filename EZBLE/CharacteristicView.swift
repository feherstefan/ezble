import SwiftUI
import CoreBluetooth

struct CharacteristicView: View {
    let session: PeripheralSession
    let characteristic: ScanCharacteristic

    @State private var input = ""
    @State private var format: WriteFormat = .hex
    @State private var withResponse = true
    @State private var inputError: String?

    private var props: CBCharacteristicProperties { characteristic.properties }
    private var canRead: Bool { props.contains(.read) }
    private var canWriteWithResponse: Bool { props.contains(.write) }
    private var canWriteWithoutResponse: Bool { props.contains(.writeWithoutResponse) }
    private var canWrite: Bool { canWriteWithResponse || canWriteWithoutResponse }
    private var canNotify: Bool { props.contains(.notify) || props.contains(.indicate) }
    private var isConnected: Bool { session.state == .connected }
    private var title: String { characteristic.uuid.friendlyName ?? "Characteristic" }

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
                if let value = session.values[characteristic.id] {
                    if let reading = StandardValue.describe(characteristic.uuid, value) {
                        Text(reading).font(.headline)
                    }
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
                        get: { session.notifying.contains(characteristic.id) },
                        set: { session.setNotify($0, for: characteristic) }
                    ))
                    .disabled(!isConnected)
                }
            }

            if canWrite {
                Section {
                    Picker("Format", selection: $format) {
                        ForEach(WriteFormat.allCases) { Text($0.rawValue).tag($0) }
                    }
                    TextField(format.placeholder, text: $input)
                        .font(.body.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .keyboardType(format.keyboard)
                        .onSubmit(write)
                    if canWriteWithResponse && canWriteWithoutResponse {
                        Picker("Type", selection: $withResponse) {
                            Text("With response").tag(true)
                            Text("Without response").tag(false)
                        }
                        .pickerStyle(.segmented)
                    }
                    if let inputError {
                        WarningText(inputError).font(.caption) // red is reserved for live
                    }
                    Button("Write", action: write)
                        .disabled(input.isEmpty || !isConnected)
                } header: {
                    Text("Write")
                } footer: {
                    Text(footer)
                }
            }

            Section("Descriptors") {
                if let list = session.descriptors[characteristic.id] {
                    if list.isEmpty { Text("None").foregroundStyle(.secondary) }
                    ForEach(list) { descriptor in
                        LabeledContent(descriptor.uuid.friendlyName ?? descriptor.uuid.uuidString) {
                            Text(descriptorValue(descriptor))
                                .font(.caption.monospaced())
                                .multilineTextAlignment(.trailing)
                                .textSelection(.enabled)
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Reading descriptors…").foregroundStyle(.secondary)
                    }
                }
            }

            if let log = session.logs[characteristic.id], !log.isEmpty {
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
        .navigationTitle(title)
        .scrollContentBackground(.hidden)
        .background(Track.ground) // the arena floor, not the system grouped grey
        .scannerBand(title)
        .onAppear {
            withResponse = canWriteWithResponse
            if canRead && session.values[characteristic.id] == nil { session.read(characteristic) }
            session.loadDescriptors(characteristic)
        }
    }

    private var footer: String {
        let type = (canWriteWithResponse && (withResponse || !canWriteWithoutResponse)) ? "with response" : "without response"
        let max = session.maxWriteLength.map { " Up to \($0) bytes without response." } ?? ""
        return "Writes \(type). Numbers are little-endian.\(max)"
    }

    private func descriptorValue(_ descriptor: ScanDescriptor) -> String {
        if let data = descriptor.data {
            return StandardValue.describe(descriptor.uuid, data) ?? data.utf8Preview ?? data.hexString
        }
        return descriptor.text ?? "—"
    }

    private func write() {
        guard let data = format.encode(input), !data.isEmpty else {
            inputError = format.error
            return
        }
        inputError = nil
        let response = canWriteWithResponse && (withResponse || !canWriteWithoutResponse)
        session.write(data, to: characteristic, withResponse: response)
    }
}

/// How the write field's text becomes bytes. Numbers are little-endian, as BLE profiles use.
enum WriteFormat: String, CaseIterable, Identifiable {
    case hex = "Hex", text = "Text (UTF-8)", uint8 = "UInt8", uint16 = "UInt16", int16 = "Int16",
         uint32 = "UInt32", int32 = "Int32", float32 = "Float32"
    var id: Self { self }

    var placeholder: String {
        switch self {
        case .hex: "01 02 FF"
        case .text: "Hello"
        case .float32: "1.5"
        case .int16, .int32: "-120"
        default: "250"
        }
    }

    var keyboard: UIKeyboardType {
        switch self {
        case .hex, .text: .asciiCapable
        case .float32: .numbersAndPunctuation
        case .int16, .int32: .numbersAndPunctuation
        default: .numberPad
        }
    }

    var error: String {
        switch self {
        case .hex: "Enter hex bytes, e.g. 01 A2 FF"
        case .text: "Enter some text"
        default: "Enter a number that fits \(rawValue)"
        }
    }

    func encode(_ input: String) -> Data? {
        let text = input.trimmingCharacters(in: .whitespaces)
        func le<T: FixedWidthInteger>(_ value: T?) -> Data? {
            guard let value else { return nil }
            return withUnsafeBytes(of: value.littleEndian) { Data($0) }
        }
        switch self {
        case .hex: return Data(hexString: text)
        case .text: return input.data(using: .utf8)
        case .uint8: return le(UInt8(text))
        case .uint16: return le(UInt16(text))
        case .int16: return le(Int16(text))
        case .uint32: return le(UInt32(text))
        case .int32: return le(Int32(text))
        case .float32:
            guard let value = Float(text) else { return nil }
            return withUnsafeBytes(of: value.bitPattern.littleEndian) { Data($0) }
        }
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
