import SwiftUI
import UIKit
import CoreBluetooth

/// The Scanner, a tab of Dev's tools drawer: nearby devices with search, filters and Scan/Stop.
/// Tapping a device opens its services and characteristics inside the drawer.
struct ScanView: View {
    @Environment(BLEManager.self) private var ble
    @State private var path: [UUID] = []
    @State private var search = ""
    @State private var sort: Sort = .signal
    @State private var hideUnnamed = false
    @State private var connectableOnly = false
    /// Hide devices weaker than this (dBm); nil shows every signal.
    @State private var minimumRSSI: Int?

    enum Sort: String, CaseIterable, Identifiable {
        case signal = "Signal", name = "Name"
        var id: Self { self }
    }

    private var rows: [DiscoveredPeripheral] {
        var list = Array(ble.peripherals.values)
        if hideUnnamed { list.removeAll { $0.name == nil } }
        if connectableOnly { list.removeAll { !$0.isConnectable } }
        if let minimumRSSI { list.removeAll { $0.rssi < minimumRSSI && !ble.live.contains($0.id) } }
        if !search.isEmpty {
            // Name, identifier, maker, or an advertised service (by name or UUID).
            list = list.filter {
                $0.displayName.localizedCaseInsensitiveContains(search)
                    || $0.id.uuidString.localizedCaseInsensitiveContains(search)
                    || ($0.companyName?.localizedCaseInsensitiveContains(search) ?? false)
                    || $0.serviceUUIDs.contains { uuid in
                        uuid.uuidString.localizedCaseInsensitiveContains(search)
                            || (uuid.friendlyName?.localizedCaseInsensitiveContains(search) ?? false)
                    }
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
            VStack(spacing: 0) {
                controls
                content
            }
            .background(Track.ground)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: UUID.self) { PeripheralView(id: $0) }
            // Back on the list: drop any connection made from the device screen and scan.
            .onAppear {
                ble.disconnectAll()
                ble.startScan()
            }
            // Scan only while the list is on screen.
            .onDisappear { ble.stopScan() }
            #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: .designDemoOpenDevice)) { _ in path = [UUID()] }
            .onReceive(NotificationCenter.default.publisher(for: .designDemoCloseDevice)) { _ in path = [] }
            #endif
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Name, UUID, maker or service", text: $search)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 36)
            .background(Track.lane, in: RoundedRectangle(cornerRadius: 8))
            filterMenu
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
            Button(ble.isScanning ? "Stop" : "Scan") {
                ble.isScanning ? ble.stopScan() : ble.startScan()
            }
            .fontWeight(.semibold)
            .frame(minHeight: 44)
            .disabled(ble.bluetoothState != .poweredOn)
        }
        .tint(Track.stayer)
        .padding(.horizontal)
        .padding(.vertical, 6)
    }

    @ViewBuilder private var content: some View {
        if ble.bluetoothState != .poweredOn {
            ContentUnavailableView("Bluetooth unavailable",
                                   systemImage: "antenna.radiowaves.left.and.right.slash",
                                   description: Text(ble.bluetoothState.message))
                .frame(maxHeight: .infinity)
        } else if rows.isEmpty {
            ContentUnavailableView(ble.isScanning ? "Scanning…" : "No devices",
                                   systemImage: "dot.radiowaves.left.and.right",
                                   description: Text(ble.isScanning ? "Nearby devices will appear here." : "Tap Scan to look for devices."))
                .frame(maxHeight: .infinity)
        } else {
            List(rows) { peripheral in
                NavigationLink(value: peripheral.id) {
                    PeripheralRow(peripheral: peripheral)
                }
                .listRowSeparator(.hidden)
                // Red = live (a page or the Scanner is connected); thin = out of reach, as the legend says.
                .listRowBackground(Track.lane.lane(ble.live.contains(peripheral.id) ? .live
                    : peripheral.rssi < -80 || !peripheral.isConnectable ? .faint : .available))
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
            Picker("Signal", selection: $minimumRSSI) {
                Text("Any signal").tag(Int?.none)
                Text("Stronger than −90 dBm").tag(Int?.some(-90))
                Text("Stronger than −80 dBm").tag(Int?.some(-80))
                Text("Stronger than −70 dBm").tag(Int?.some(-70))
                Text("Stronger than −60 dBm").tag(Int?.some(-60))
            }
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

