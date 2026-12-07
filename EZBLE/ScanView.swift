import SwiftUI
import UIKit
import CoreBluetooth

struct ScanView: View {
    @Environment(BLEManager.self) private var ble
    /// Back to Dev's browser.
    let onClose: () -> Void
    let onSelectMode: (Space) -> Void
    let onSettings: () -> Void
    @State private var path: [UUID] = []
    @State private var search = ""
    @State private var sort: Sort = .signal
    @State private var hideUnnamed = false
    @State private var connectableOnly = false

    enum Sort: String, CaseIterable, Identifiable {
        case signal = "Signal", name = "Name"
        var id: Self { self }
    }

    private var rows: [DiscoveredPeripheral] {
        var list = Array(ble.peripherals.values)
        if hideUnnamed { list.removeAll { $0.name == nil } }
        if connectableOnly { list.removeAll { !$0.isConnectable } }
        if !search.isEmpty {
            list = list.filter {
                $0.displayName.localizedCaseInsensitiveContains(search)
                    || $0.id.uuidString.localizedCaseInsensitiveContains(search)
                    || ($0.companyName?.localizedCaseInsensitiveContains(search) ?? false)
            }
        }
        switch sort {
        case .signal:
            list.sort { $0.rssi != $1.rssi ? $0.rssi > $1.rssi : $0.id.uuidString < $1.id.uuidString }
        case .name:
            list.sort {
                let order = $0.displayName.localizedCaseInsensitiveCompare($1.displayName)
                return order != .orderedSame ? order == .orderedAscending : $0.id.uuidString < $1.id.uuidString
            }
        }
        return list
    }

    var body: some View {
        NavigationStack(path: $path) {
            content
                .navigationTitle("EZ BLE")
                .navigationDestination(for: UUID.self) { PeripheralView(id: $0) }
                .searchable(text: $search, prompt: "Name, UUID or maker")
                .toolbar {
                    // Navigation lives in the ⋯ menu (no tab bar), as in the browser.
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            Button("Back to Dev browser", systemImage: "globe", action: onClose)
                            Divider()
                            ModeMenuItems(current: .dev, onSelect: onSelectMode, onSettings: onSettings)
                        } label: {
                            Label("More", systemImage: "ellipsis.circle")
                        }
                        .tint(Track.bandInk)
                    }
                    ToolbarItem { filterMenu }
                    ToolbarItem(placement: .primaryAction) {
                        Button(ble.isScanning ? "Stop" : "Scan") {
                            ble.isScanning ? ble.stopScan() : ble.startScan()
                        }
                        .disabled(ble.bluetoothState != .poweredOn)
                    }
                }
                // Back on the list: drop any connection made from the device screen and scan.
                .onAppear {
                    ble.disconnectAll()
                    ble.startScan()
                }
                // Scan only while the list is on screen.
                .onDisappear { ble.stopScan() }
                .scannerBand("EZ BLE")
                .background(SearchFieldStyler())
                #if DEBUG
                .onReceive(NotificationCenter.default.publisher(for: .designDemoOpenDevice)) { _ in path = [UUID()] }
                .onReceive(NotificationCenter.default.publisher(for: .designDemoCloseDevice)) { _ in path = [] }
                #endif
        }
    }

    @ViewBuilder private var content: some View {
        if ble.bluetoothState != .poweredOn {
            ContentUnavailableView("Bluetooth unavailable",
                                   systemImage: "antenna.radiowaves.left.and.right.slash",
                                   description: Text(ble.bluetoothState.message))
        } else if rows.isEmpty {
            ContentUnavailableView(ble.isScanning ? "Scanning…" : "No devices",
                                   systemImage: "dot.radiowaves.left.and.right",
                                   description: Text(ble.isScanning ? "Nearby devices will appear here." : "Tap Scan to look for devices."))
        } else {
            List(rows) { peripheral in
                NavigationLink(value: peripheral.id) {
                    PeripheralRow(peripheral: peripheral)
                }
                .listRowSeparator(.hidden)
                // Thin = out of reach (weak signal or not connectable), as the legend says.
                .listRowBackground(Track.lane.lane(peripheral.rssi < -80 || !peripheral.isConnectable ? .faint : .available))
            }
            .listStyle(.plain)
            .listRowSpacing(8)
            .scrollContentBackground(.hidden)
            .background(Track.ground)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // The key to the lines, as on the pairing sheet.
                LaneLegend(onBand: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(Track.cote)
            }
        }
    }

    private var filterMenu: some View {
        Menu {
            Picker("Sort by", selection: $sort) {
                ForEach(Sort.allCases) { Text($0.rawValue).tag($0) }
            }
            Toggle("Hide unnamed", isOn: $hideUnnamed)
            Toggle("Connectable only", isOn: $connectableOnly)
            Divider()
            Button("Clear list", role: .destructive) { ble.clear() }
        } label: {
            Label("Filter", systemImage: "line.3.horizontal.decrease.circle")
        }
    }
}

struct PeripheralRow: View {
    let peripheral: DiscoveredPeripheral

    private var details: String {
        var parts: [String] = []
        if let company = peripheral.companyName { parts.append(company) }
        if !peripheral.serviceUUIDs.isEmpty {
            parts.append(peripheral.serviceUUIDs.count == 1 ? "1 service" : "\(peripheral.serviceUUIDs.count) services")
        }
        if !peripheral.isConnectable { parts.append("Not connectable") }
        return parts.isEmpty ? String(peripheral.id.uuidString.prefix(8)) : parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(peripheral.displayName)
                    .font(.headline)
                    .foregroundStyle(peripheral.name == nil ? .secondary : .primary)
                Text(details)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            LapNumber(rssi: peripheral.rssi)
        }
        .padding(.vertical, 8)
    }
}

extension View {
    /// The Scanner area colour: côte d'azur bars with the title drawn in band ink, so it reads in both
    /// appearances (the system draws inline titles white in dark mode).
    func scannerBand(_ title: String) -> some View {
        navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Track.cote, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.light, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title)
                        .font(.lapBoard(.headline))
                        .lineLimit(1)
                        .foregroundStyle(Track.bandInk)
                        .accessibilityAddTraits(.isHeader)
                }
            }
    }
}

/// Styles the Scanner's search field for the côte d'azur band: a light field and a band-ink placeholder
/// (~70%, well above 4.5:1). SwiftUI's `.searchable` gives no handle on the placeholder colour.
struct SearchFieldStyler: UIViewRepresentable {
    func makeUIView(context: Context) -> StylerView { StylerView() }
    func updateUIView(_ view: StylerView, context: Context) { view.restyleSoon() }

    final class StylerView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            restyleSoon()
        }

        func restyleSoon() {
            for delay in [0.0, 0.3, 1.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.restyle() }
            }
        }

        private func restyle() {
            guard let window else { return }
            let ink = UIColor(hex: 0x121316)
            for field in Self.searchFields(in: window) {
                field.backgroundColor = UIColor.white.withAlphaComponent(0.85)
                field.textColor = ink
                field.tintColor = ink
                field.leftView?.tintColor = ink.withAlphaComponent(0.7)
                if let text = field.placeholder ?? field.attributedPlaceholder?.string {
                    field.attributedPlaceholder = NSAttributedString(string: text, attributes: [.foregroundColor: ink.withAlphaComponent(0.7)])
                }
            }
        }

        private static func searchFields(in view: UIView) -> [UISearchTextField] {
            if let field = view as? UISearchTextField { return [field] }
            return view.subviews.flatMap { searchFields(in: $0) }
        }
    }
}
