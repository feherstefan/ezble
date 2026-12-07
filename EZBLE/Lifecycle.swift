import Foundation
import UIKit
import AVFoundation
import os

/// RUN-07 / DEC-07: workout beeps play over music and with the silent switch on. `.playback` ignores the
/// switch; `.mixWithOthers` lets Spotify keep playing. No audio background mode: sound only while in use.
enum AudioSetup {
    static func configure() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        } catch {
            WebBluetoothBridge.log("audio session: \(error.localizedDescription)")
        }
    }
}

/// What happens when EZ BLE leaves and returns to the foreground (RUN-05, WEB-14).
@MainActor
final class BackgroundCoordinator {
    /// RUN-05: without a workout, devices are freed after this long in the background.
    static let releaseAfter: Duration = .seconds(600)
    static let saveGrace: TimeInterval = 5

    /// The live web views' bridges; the set changes as modes open and close.
    private let liveBridges: () -> [WebBluetoothBridge]
    private var bridges: [WebBluetoothBridge] { liveBridges() }
    private var releaseTask: Task<Void, Never>?
    private var saveTask: UIBackgroundTaskIdentifier = .invalid
    private var enteredBackground: Date?

    init(bridges: @escaping () -> [WebBluetoothBridge]) {
        liveBridges = bridges
    }

    func didEnterBackground() {
        enteredBackground = Date()
        let workout = bridges.contains { $0.workoutRecentlyActive }
        BluetoothCore.shared.log("app.background", ["workout": workout])
        bridges.forEach { $0.setSuspended(true) }

        // WEB-14: a few seconds for the page's save-on-hidden to finish.
        if saveTask == .invalid {
            saveTask = UIApplication.shared.beginBackgroundTask(withName: "Finish saving the page") { [weak self] in
                self?.endSaveTask()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.saveGrace) { [weak self] in self?.endSaveTask() }
        }

        // RUN-05: during a workout links stay up for as long as iOS lets us. Without one, free the
        // trainer for other apps after 10 min. bluetooth-central keeps waking the app while devices
        // send data, which is what lets this timer run.
        releaseTask?.cancel()
        guard !workout else { return }
        releaseTask = Task { [weak self] in
            try? await Task.sleep(for: Self.releaseAfter)
            guard let self, !Task.isCancelled else { return }
            guard !self.bridges.contains(where: { $0.workoutRecentlyActive }) else { return }
            self.bridges.forEach { $0.releaseDevices() }
        }
    }

    func didBecomeActive() {
        releaseTask?.cancel()
        releaseTask = nil
        if let enteredBackground {
            BluetoothCore.shared.log("app.foreground", ["away_s": Int(Date().timeIntervalSince(enteredBackground))])
            self.enteredBackground = nil
        }
        bridges.forEach { $0.setSuspended(false) }
    }

    private func endSaveTask() {
        guard saveTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(saveTask)
        saveTask = .invalid
    }
}

/// PERF-01: cold start timing, from the app's first code to suffer.online's shim saying hello.
/// Shows as one "Launch" interval with events in Instruments (os_signpost), and in the debug log.
@MainActor
enum LaunchTimeline {
    private static let start = Date()
    private static let signposter = OSSignposter(subsystem: "online.ezble", category: "Launch")
    private static var interval: OSSignpostIntervalState?
    private static var marked: Set<String> = []

    static func begin() {
        guard interval == nil else { return }
        _ = start
        interval = signposter.beginInterval("Launch")
    }

    /// Records each step once per launch. `finish` ends the interval.
    static func mark(_ step: String, finish: Bool = false) {
        guard let interval, !marked.contains(step) else { return }
        marked.insert(step)
        let ms = Int(Date().timeIntervalSince(start) * 1000)
        signposter.emitEvent("step", "\(step, privacy: .public) \(ms)ms")
        BluetoothCore.shared.log("launch.\(step)", ["ms": ms])
        if finish {
            signposter.endInterval("Launch", interval)
            self.interval = nil
        }
    }
}

/// PERF-03 (debug builds): the app's own memory footprint once a minute, for the 2 h soak test.
/// The web page runs in a separate WebContent process, which this doesn't include.
@MainActor
enum MemoryMonitor {
    private static var timer: Timer?

    static func start() {
        #if DEBUG
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            BluetoothCore.shared.log("memory", ["footprint_mb": footprintMB()])
        }
        #endif
    }

    nonisolated static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return -1 }
        return (Double(info.phys_footprint) / 1_048_576 * 10).rounded() / 10
    }
}
