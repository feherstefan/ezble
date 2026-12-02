#if DEBUG
import SwiftUI
import UIKit

/// Debug only. Launch with `-design-demo` to walk the native screens in light and dark and save a
/// screenshot of each to Documents/design/ (copied off the device for design review; no Simulator needed).
@MainActor
enum DesignDemo {
    static var isEnabled: Bool { ProcessInfo.processInfo.arguments.contains("-design-demo") }

    static let demoTrainer = "00000000-0000-0000-0000-0000000000A1"
    static let demoStrap = "00000000-0000-0000-0000-0000000000A2"
    static let demoUnknown = "00000000-0000-0000-0000-0000000000A3"

    private static var windows: [UIWindow] {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
    }

    static func setAppearance(_ style: UIUserInterfaceStyle) {
        windows.forEach { $0.overrideUserInterfaceStyle = style }
    }

    /// The whole window, including presented sheets.
    static func snapshot(_ name: String) {
        guard let window = windows.first(where: \.isKeyWindow) ?? windows.first else { return }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("design", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? image.pngData()?.write(to: folder.appendingPathComponent("\(name).png"))
        WebBluetoothBridge.log("design snapshot: \(name)")
    }
}

extension WebBluetoothBridge {
    /// The pairing sheet with the three devices from the real ride logs.
    func showDemoChooser() {
        let demo = DeviceChooser(site: "suffer.online", acceptAllDevices: false, filters: [], known: [DesignDemo.demoTrainer])
        demo.update(id: DesignDemo.demoTrainer, name: "VANRYSEL-HT-f695", rssi: -58, services: DeviceChooser.trainerServices)
        demo.update(id: DesignDemo.demoStrap, name: "fenix 7", rssi: nil, services: [DeviceChooser.heartRateService])
        demo.update(id: DesignDemo.demoUnknown, name: nil, rssi: -84, services: [])
        setDemoChooser(demo)
    }

    func hideDemoChooser() { setDemoChooser(nil) }

    /// The device list while nothing has been found yet (spinner, then the tips after 5 s).
    func showEmptyDemoChooser() {
        setDemoChooser(DeviceChooser(site: "suffer.online", acceptAllDevices: false, filters: [], known: []))
    }
}

extension Notification.Name {
    /// Pushes the Scanner's device screen for an out-of-range device (no real connection is attempted).
    static let designDemoOpenDevice = Notification.Name("EZBLEDesignDemoOpenDevice")
    static let designDemoCloseDevice = Notification.Name("EZBLEDesignDemoCloseDevice")
}
#endif
