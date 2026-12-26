import AVFoundation
import AVKit
import CoreMedia
import SwiftUI
import UIKit

/// Ride PiP: when you leave EZ BLE mid-ride, a floating card keeps showing power, cadence, heart
/// rate, ride time and the last ERG target. The numbers come from LiveTelemetry, decoded natively,
/// so they stay live while suffer.online's JavaScript is suspended. The card says so: the web app's
/// workout clock is paused and the trainer holds the last target it was sent.
///
/// It's a sample-buffer PiP: a card image rendered once a second into an AVSampleBufferDisplayLayer.
/// Starting it automatically needs the audio background mode and an active playback session.
@MainActor
final class RidePiP: NSObject {
    static let shared = RidePiP()

    /// Card size in pixels (480 x 270 points at 2x). 16:9, the shape PiP windows default to.
    static let pixelSize = CGSize(width: 960, height: 540)

    let displayLayer = AVSampleBufferDisplayLayer()
    private var controller: AVPictureInPictureController?
    private var timer: Timer?
    private var hosted = false
    private var audioActive = false
    private(set) var isActive = false
    private var inBackground = false

    /// Off switch for people who don't want the floating card (⋯ menu).
    static let enabledKey = "ridePiPEnabled"
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) == nil ? true : UserDefaults.standard.bool(forKey: enabledKey)
    }

    override private init() {
        super.init()
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = UIColor(hex: 0x121316).cgColor
    }

    /// App mode is on screen: arm automatic PiP.
    func attach() {
        guard !hosted else { return }
        hosted = true
        if controller == nil, AVPictureInPictureController.isPictureInPictureSupported() {
            let source = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: displayLayer, playbackDelegate: self)
            let controller = AVPictureInPictureController(contentSource: source)
            controller.delegate = self
            controller.requiresLinearPlayback = true
            self.controller = controller
        }
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { RidePiP.shared.tick() }
        }
    }

    /// App mode left: nothing to float.
    func detach() {
        guard hosted else { return }
        hosted = false
        timer?.invalidate()
        timer = nil
        controller?.canStartPictureInPictureAutomaticallyFromInline = false
        if controller?.isPictureInPictureActive == true { controller?.stopPictureInPicture() }
        setAudio(false)
    }

    func didEnterBackground() {
        inBackground = true
        tick()
    }

    /// Back in EZ BLE: the page is awake again and shows everything, so the card goes away.
    func didBecomeActive() {
        inBackground = false
        if controller?.isPictureInPictureActive == true { controller?.stopPictureInPicture() }
        tick()
    }

    private func tick() {
        let telemetry = LiveTelemetry.shared
        let live = telemetry.isLive()
        let armed = hosted && live && Self.isEnabled
        // The audio session has to be active before iOS will start PiP on the way out.
        if armed || isActive { setAudio(true) } else if !inBackground { setAudio(false) }
        controller?.canStartPictureInPictureAutomaticallyFromInline = armed
        guard hosted, armed || isActive else { return }
        enqueue(RideCard.render(telemetry, live: live, background: inBackground || isActive))
    }

    private func setAudio(_ active: Bool) {
        guard active != audioActive else { return }
        do {
            try AVAudioSession.sharedInstance().setActive(active, options: active ? [] : [.notifyOthersOnDeactivation])
            audioActive = active
        } catch {
            WebBluetoothBridge.log("pip audio: \(error.localizedDescription)")
        }
    }

    private func enqueue(_ image: CGImage?) {
        guard let image, let sample = Self.sampleBuffer(image) else { return }
        let renderer = displayLayer.sampleBufferRenderer
        if renderer.status == .failed { renderer.flush() }
        renderer.enqueue(sample)
    }

    private static func sampleBuffer(_ image: CGImage) -> CMSampleBuffer? {
        let width = Int(pixelSize.width), height = Int(pixelSize.height)
        var pixelBuffer: CVPixelBuffer?
        let attributes: [CFString: Any] = [
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
        ]
        guard CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &pixelBuffer) == kCVReturnSuccess,
              let pixelBuffer else { return nil }
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(pixelBuffer), width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer), space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        var format: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixelBuffer, formatDescriptionOut: &format) == noErr,
              let format else { return nil }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 1),
                                        presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                        decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pixelBuffer, formatDescription: format,
                                                       sampleTiming: &timing, sampleBufferOut: &sample) == noErr,
              let sample else { return nil }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return sample
    }
}

extension RidePiP: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            isActive = true
            BluetoothCore.shared.log("pip.start", [:])
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            isActive = false
            BluetoothCore.shared.log("pip.stop", [:])
            tick()
        }
    }

    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController,
                                                failedToStartPictureInPictureWithError error: Error) {
        BluetoothCore.shared.log("pip.failed", ["error": error.localizedDescription])
    }

    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController,
                                                restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        completionHandler(true)
    }
}

/// The card is a live feed: no timeline, no pause, no skipping.
extension RidePiP: AVPictureInPictureSampleBufferPlaybackDelegate {
    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController, setPlaying playing: Bool) {}

    nonisolated func pictureInPictureControllerTimeRangeForPlayback(_ controller: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    nonisolated func pictureInPictureControllerIsPlaybackPaused(_ controller: AVPictureInPictureController) -> Bool { false }

    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController,
                                                didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}

    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController, skipByInterval skipInterval: CMTime,
                                                completion completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}

/// Velodrome Lines in a PiP window: ink ground, côte d'azur band, lap-board numerals,
/// sprinter red under the power while the trainer is live.
@MainActor
enum RideCard {
    private static let ink = UIColor(hex: 0x121316)
    private static let cote = UIColor(hex: 0x8FCBE8)
    private static let measure = UIColor(hex: 0xE9E7E0)
    private static let sprint = UIColor(hex: 0xFF5A5F)
    private static let quiet = UIColor(hex: 0xE9E7E0).withAlphaComponent(0.6)

    static func render(_ t: LiveTelemetry, live: Bool, background: Bool, now: Date = .now) -> CGImage? {
        let size = CGSize(width: RidePiP.pixelSize.width / 2, height: RidePiP.pixelSize.height / 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            draw(t, live: live, background: background, now: now, size: size, cg: context.cgContext)
        }
        return image.cgImage
    }

    private static func draw(_ t: LiveTelemetry, live: Bool, background: Bool, now: Date, size: CGSize, cg: CGContext) {
        ink.setFill()
        cg.fill(CGRect(origin: .zero, size: size))

        // Band: name and ride time.
        let band: CGFloat = 40
        cote.setFill()
        cg.fill(CGRect(x: 0, y: 0, width: size.width, height: band))
        text("EZ BLE", lap(18), ink, at: CGPoint(x: 18, y: band / 2), anchor: .leftCenter)
        text(clock(t.elapsed(at: now)), lap(18), ink, at: CGPoint(x: size.width - 18, y: band / 2), anchor: .rightCenter)

        // Power, the number that matters.
        let dim = live ? measure : quiet
        let powerText = live ? t.power.map(String.init) ?? "—" : "—"
        let powerFont = lap(104)
        let powerOrigin = CGPoint(x: 18, y: band + 14)
        let powerSize = text(powerText, powerFont, dim, at: powerOrigin, anchor: .topLeft)
        text("W", lap(22), quiet, at: CGPoint(x: powerOrigin.x + powerSize.width + 6, y: powerOrigin.y + powerSize.height - 14),
             anchor: .bottomLeft)
        // State line: sprinter red while live, a thin line when not.
        let lineY = powerOrigin.y + powerSize.height + 6
        if live {
            sprint.setFill()
            cg.fill(CGRect(x: 18, y: lineY, width: 232, height: 4))
        } else {
            quiet.setFill()
            cg.fill(CGRect(x: 18, y: lineY + 1.5, width: 232, height: 1))
        }

        // Side column: target, cadence, heart rate.
        let rows: [(String, String)] = [
            ("TARGET", t.target.map { "\($0)" } ?? "—"),
            ("RPM", live ? t.cadence.map(String.init) ?? "—" : "—"),
            ("BPM", live ? t.heartRate.map(String.init) ?? "—" : "—"),
        ]
        var y = band + 18
        for (label, value) in rows {
            text(label, .systemFont(ofSize: 11, weight: .semibold), quiet, at: CGPoint(x: size.width - 18, y: y), anchor: .topRight)
            text(value, lap(30), dim, at: CGPoint(x: size.width - 18, y: y + 13), anchor: .topRight)
            y += 54
        }

        // Footer: say honestly what's running and what isn't.
        let note: String
        if !live {
            note = "No sensor data · check the trainer"
        } else if background {
            let page = RideSiteStore.shared.site?.name ?? "Page"
            note = t.target.map { "\(page) paused · trainer holds \($0) W" } ?? "\(page) paused · sensors live"
        } else {
            note = "Sensors live"
        }
        text(note, .systemFont(ofSize: 14, weight: .medium), quiet, at: CGPoint(x: 18, y: size.height - 16), anchor: .leftBottomBaseline)
    }

    private static func lap(_ size: CGFloat) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: .black, width: .expanded)
        let descriptor = base.fontDescriptor.addingAttributes([.featureSettings: [[
            UIFontDescriptor.FeatureKey.type: kNumberSpacingType,
            UIFontDescriptor.FeatureKey.selector: kMonospacedNumbersSelector,
        ]]])
        return UIFont(descriptor: descriptor, size: size)
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let s = Int(seconds)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    private enum Anchor { case topLeft, topRight, bottomLeft, leftCenter, rightCenter, leftBottomBaseline }

    @discardableResult
    private static func text(_ string: String, _ font: UIFont, _ color: UIColor, at point: CGPoint, anchor: Anchor) -> CGSize {
        let attributed = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
        let size = attributed.size()
        var origin = point
        switch anchor {
        case .topLeft: break
        case .topRight: origin.x -= size.width
        case .bottomLeft: origin.y -= size.height
        case .leftCenter: origin.y -= size.height / 2
        case .rightCenter: origin.x -= size.width; origin.y -= size.height / 2
        case .leftBottomBaseline: origin.y -= size.height
        }
        attributed.draw(at: origin)
        return size
    }
}

/// Hosts the PiP source layer in app mode, under the page. PiP needs the layer in the window to
/// start automatically; it animates out from here.
struct RidePiPHost: UIViewRepresentable {
    final class LayerView: UIView {
        override func layoutSubviews() {
            super.layoutSubviews()
            RidePiP.shared.displayLayer.frame = bounds
        }
    }

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        view.layer.addSublayer(RidePiP.shared.displayLayer)
        RidePiP.shared.attach()
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {}

    static func dismantleUIView(_ view: LayerView, coordinator: ()) {
        RidePiP.shared.detach()
        RidePiP.shared.displayLayer.removeFromSuperlayer()
    }
}
