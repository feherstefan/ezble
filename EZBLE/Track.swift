import SwiftUI
import UIKit

/// Velodrome Lines: EZ BLE's native visual system (DESIGN.md, surface brief in .impeccable/surfaces/).
/// Track lines carry state: sprinter's red = live, stayer's blue = saved, measurement ink = available.
/// Colour is flat paint: no gradients, glows or custom shadows.
enum Track {
    /// Côte d'azur, the pale-blue band at the foot of a track: the pairing sheet's band and app-mode overlays.
    static let cote = Color(hex: 0x8FCBE8)
    /// Ink on côte d'azur and board, in both appearances (contrast ≥ 9:1).
    static let bandInk = Color(hex: 0x121316)
    /// Measurement ink at full strength: the browser's band, in both appearances. (Not stayer blue:
    /// blue means "saved" in the lanes, so it is never an area colour.)
    static let inkBand = Color(hex: 0x121316)

    /// Sprinter's line: live (connected, data flowing).
    static let sprint = Color(light: 0xD6262E, dark: 0xFF5A5F)
    /// Stayer's line: saved / last used. Also the interactive tint (AccentColor asset).
    static let stayer = Color(light: 0x1B4FB3, dark: 0x7FA2F5)
    /// Measurement line: available.
    static let measure = Color(light: 0x121316, dark: 0xE9E7E0)
    /// The arena floor between lanes.
    static let ground = Color(light: 0xF7F6F2, dark: 0x121316)
    /// A lane's surface.
    static let lane = Color(light: 0xFFFFFF, dark: 0x1C1D21)

    /// Fixed light-appearance line colours for drawing the key on a côte d'azur band in either appearance.
    static let sprintOnBand = Color(hex: 0xD6262E)
    static let stayerOnBand = Color(hex: 0x1B4FB3)

    /// Line weights: a painted lane line, and the thin line of an out-of-reach device.
    static let lineWeight: CGFloat = 4
    static let faintLineWeight: CGFloat = 1
}

/// Where a device stands, drawn as the line under its lane. `.faint` is "out of reach":
/// a weak signal (below −80 dBm) or a device that can't be connected.
enum LaneState {
    case live, saved, available, faint

    var color: Color {
        switch self {
        case .live: return Track.sprint
        case .saved: return Track.stayer
        case .available, .faint: return Track.measure
        }
    }

    var lineWeight: CGFloat { self == .faint ? Track.faintLineWeight : Track.lineWeight }
}

extension Font {
    /// Lap-board voice: SF Pro Expanded, black. Titles and the numbers a rider reads at arm's length.
    static func lapBoard(_ style: Font.TextStyle) -> Font {
        .system(style, weight: .black).width(.expanded)
    }
}

extension View {
    /// Paints the lane's state line along its bottom edge.
    func lane(_ state: LaneState) -> some View {
        overlay(alignment: .bottom) {
            Rectangle()
                .fill(state.color.opacity(state == .faint ? 0.45 : 1))
                .frame(height: state.lineWeight)
                .accessibilityHidden(true)
        }
    }
}

/// A full-strength band of track colour carrying a screen's title (the pairing sheet, overlays).
struct TrackBand: View {
    let title: String
    var subtitle: String?
    var color: Color = Track.cote

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.lapBoard(.title2))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(Track.bandInk.opacity(0.72))
            }
        }
        .foregroundStyle(Track.bandInk)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 16)
        .background(color)
    }
}

/// A signal reading as a lap-board number: "−58" over "dBm". Weak signals dim, they don't change colour:
/// colour is reserved for state.
struct LapNumber: View {
    let value: String
    let unit: String
    var color: Color = .primary
    var dim = false

    init(rssi: Int, dim: Bool? = nil) {
        value = rssi < 0 ? "−\(-rssi)" : "\(rssi)" // true minus sign
        unit = "dBm"
        self.dim = dim ?? (rssi < -80)
    }

    init(value: String, unit: String, color: Color = .primary) {
        self.value = value
        self.unit = unit
        self.color = color
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(value)
                .font(.lapBoard(.title2))
                .monospacedDigit()
                .foregroundStyle(color.opacity(dim ? 0.45 : 1))
            if !unit.isEmpty {
                Text(unit)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The key to the lines, so the meaning is learnable in one look.
struct LaneLegend: View {
    /// On a côte d'azur band the swatches and words switch to band ink.
    var onBand = false

    var body: some View {
        HStack(spacing: 14) {
            item("Live", onBand ? Track.sprintOnBand : Track.sprint)
            item("Saved", onBand ? Track.stayerOnBand : Track.stayer)
            item("Available", onBand ? Track.bandInk : Track.measure)
            item("Out of reach", onBand ? Track.bandInk : Track.measure, weight: Track.faintLineWeight)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(onBand ? Track.bandInk.opacity(0.8) : Color.secondary)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Red line: live. Blue line: saved. Ink line: available. Thin line: out of reach, a weak signal or not connectable.")
    }

    private func item(_ label: String, _ color: Color, weight: CGFloat = Track.lineWeight) -> some View {
        HStack(spacing: 6) {
            Rectangle().fill(color).frame(width: 18, height: weight)
            Text(label).lineLimit(1)
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(uiColor: UIColor(hex: hex))
    }

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}
