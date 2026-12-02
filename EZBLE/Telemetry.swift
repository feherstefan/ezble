import CoreBluetooth
import Foundation
import Observation
import UIKit

/// What the sensors say right now, decoded natively from the same notifications the page gets.
/// It keeps updating while suffer.online's JavaScript is suspended in the background, which is
/// what lets the ride PiP show real numbers when the web app cannot.
@MainActor @Observable
final class LiveTelemetry {
    static let shared = LiveTelemetry()

    private(set) var power: Int?
    private(set) var cadence: Int?
    private(set) var heartRate: Int?
    /// The last ERG target written to the trainer's FTMS control point (nil in simulation mode).
    private(set) var target: Int?
    private(set) var lastData: Date?
    private(set) var startedAt: Date?

    /// A reading is stale after this long; a ride gap longer than `restartGap` starts a new clock.
    static let staleAfter: TimeInterval = 5
    static let restartGap: TimeInterval = 120

    func isLive(at now: Date = .now) -> Bool {
        guard let lastData else { return false }
        return now.timeIntervalSince(lastData) < Self.staleAfter
    }

    func elapsed(at now: Date = .now) -> TimeInterval {
        guard let startedAt else { return 0 }
        return max(0, now.timeIntervalSince(startedAt))
    }

    func apply(_ reading: TelemetryDecoder.Reading, at now: Date = .now) {
        if let last = lastData, now.timeIntervalSince(last) > Self.restartGap { reset() }
        if startedAt == nil { startedAt = now }
        if let value = reading.power { power = value }
        if let value = reading.cadence { cadence = value }
        if let value = reading.heartRate { heartRate = value }
        lastData = now
    }

    func setTarget(_ watts: Int?) { target = watts }

    func reset() {
        power = nil; cadence = nil; heartRate = nil; target = nil
        lastData = nil; startedAt = nil
    }
}

/// Decoders for the three standard sensor characteristics and the FTMS control point.
/// Pure functions over bytes, safe to call from the Bluetooth queue.
enum TelemetryDecoder {
    struct Reading: Equatable {
        var power: Int?
        var cadence: Int?
        var heartRate: Int?
        var isEmpty: Bool { power == nil && cadence == nil && heartRate == nil }
    }

    static let indoorBikeData = CBUUID(string: "2AD2")
    static let cyclingPower = CBUUID(string: "2A63")
    static let heartRate = CBUUID(string: "2A37")
    static let controlPoint = CBUUID(string: "2AD9")

    static func decode(_ uuid: CBUUID, _ data: Data) -> Reading? {
        let bytes = [UInt8](data)
        let reading: Reading?
        switch uuid {
        case indoorBikeData: reading = indoorBike(bytes)
        case cyclingPower: reading = power(bytes)
        case heartRate: reading = heart(bytes)
        default: return nil
        }
        return reading?.isEmpty == false ? reading : nil
    }

    /// FTMS Indoor Bike Data (0x2AD2). Fields follow the flags in order; bit 0 clear means
    /// instantaneous speed is present.
    static func indoorBike(_ b: [UInt8]) -> Reading? {
        guard b.count >= 2 else { return nil }
        let flags = Int(b[0]) | Int(b[1]) << 8
        var i = 2
        var r = Reading()
        func has(_ bit: Int) -> Bool { flags & (1 << bit) != 0 }
        if !has(0) { i += 2 }                       // instantaneous speed
        if has(1) { i += 2 }                        // average speed
        if has(2) {                                 // instantaneous cadence, 0.5 rpm
            guard let v = u16(b, i) else { return r }
            r.cadence = v / 2; i += 2
        }
        if has(3) { i += 2 }                        // average cadence
        if has(4) { i += 3 }                        // total distance
        if has(5) { i += 2 }                        // resistance level
        if has(6) {                                 // instantaneous power, signed
            guard let v = s16(b, i) else { return r }
            r.power = max(0, v); i += 2
        }
        if has(7) { i += 2 }                        // average power
        if has(8) { i += 5 }                        // expended energy
        if has(9) {                                 // heart rate
            guard i < b.count else { return r }
            if b[i] > 0 { r.heartRate = Int(b[i]) }
        }
        return r
    }

    /// Cycling Power Measurement (0x2A63): power always at offset 2. Crank cadence would need
    /// two samples to derive, so it is left to a dedicated cadence sensor or the trainer.
    static func power(_ b: [UInt8]) -> Reading? {
        guard let v = s16(b, 2) else { return nil }
        return Reading(power: max(0, v))
    }

    /// Heart Rate Measurement (0x2A37): u16 when flag bit 0 is set, else u8.
    static func heart(_ b: [UInt8]) -> Reading? {
        guard let flags = b.first else { return nil }
        let value = flags & 1 != 0 ? u16(b, 1) : (b.count > 1 ? Int(b[1]) : nil)
        guard let value, value > 0 else { return nil }
        return Reading(heartRate: value)
    }

    enum ControlCommand: Equatable { case target(Int), simulation, reset, other }

    /// FTMS Control Point (0x2AD9) writes: 0x05 sets a target power, 0x11 simulation, 0x01 reset.
    static func controlPoint(_ data: Data) -> ControlCommand? {
        let b = [UInt8](data)
        guard let op = b.first else { return nil }
        switch op {
        case 0x05: return s16(b, 1).map { .target(max(0, $0)) }
        case 0x11: return .simulation
        case 0x01: return .reset
        default: return .other
        }
    }

    private static func u16(_ b: [UInt8], _ i: Int) -> Int? {
        guard i + 1 < b.count else { return nil }
        return Int(b[i]) | Int(b[i + 1]) << 8
    }

    private static func s16(_ b: [UInt8], _ i: Int) -> Int? {
        guard let v = u16(b, i) else { return nil }
        return Int(Int16(bitPattern: UInt16(v)))
    }
}

#if DEBUG
/// `-pip-demo`: a synthetic ride (power around an ERG target, cadence, heart rate) so the PiP can be
/// tried and tested without a trainer. Also saves the rendered card to Documents/design/pip-card-*.png.
@MainActor
enum TelemetryDemo {
    private static var timer: Timer?

    static func startIfRequested() {
        guard ProcessInfo.processInfo.arguments.contains("-pip-demo"), timer == nil else { return }
        let telemetry = LiveTelemetry.shared
        telemetry.setTarget(250)
        var tick = 0
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated {
                tick += 1
                let wobble = Int(12 * sin(Double(tick) / 3))
                telemetry.apply(.init(power: 250 + wobble, cadence: 88 + wobble / 4, heartRate: 142 + tick / 20 % 6))
                if tick == 6 { saveCards() }
            }
        }
    }

    private static func saveCards() {
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("design", isDirectory: true) else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (name, live, background) in [("live", true, false), ("background", true, true), ("stale", false, true)] {
            guard let image = RideCard.render(LiveTelemetry.shared, live: live, background: background),
                  let png = UIImage(cgImage: image).pngData() else { continue }
            try? png.write(to: dir.appendingPathComponent("pip-card-\(name).png"))
        }
    }
}
#endif
