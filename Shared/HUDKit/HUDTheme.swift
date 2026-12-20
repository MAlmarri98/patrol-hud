// HUDTheme.swift (WP5). Colors, fonts (monospaced digits), glow, night dimming, high contrast. Values per DESIGN.md sec. 1-2.
// Compiled into the app AND the widget extension: SwiftUI + Foundation only.
import SwiftUI

/// Base tokens (DESIGN.md sec. 1). Screens should prefer the environment `HUDPalette`, which applies night / high contrast.
enum HUDTheme {
    static let bg = Color(hex: 0x05080A)
    static let surface = Color(hex: 0x0C1216)
    static let surfaceHi = Color(hex: 0x141C22)
    static let hairline = Color(hex: 0x1F2A31)
    static let segOff = Color(hex: 0x16222A)
    static let accent = Color(hex: 0x00E5FF)
    static let accentDim = Color(hex: 0x0A7C8C)
    static let textPrimary = Color(hex: 0xE8F7FA)
    static let textSecondary = Color(hex: 0x8FA7AE)
    static let warn = Color(hex: 0xFFB000)
    static let crit = Color(hex: 0xFF2D3C)
    static let stale = Color(hex: 0x5B6A70)
    /// Unlit redline segments.
    static let redlineOff = Color(hex: 0x5A141A)

    // Layout tokens (DESIGN.md sec. 3).
    static let grid: CGFloat = 4
    static let marginPortrait: CGFloat = 16
    static let marginLandscape: CGFloat = 24
    static let gap: CGFloat = 12
    static let cardRadius: CGFloat = 16
    static let minTouch: CGFloat = 44

    // Stroke tokens.
    static let strokeMain: CGFloat = 10
    static let strokeMini: CGFloat = 6
    static let strokeStrip: CGFloat = 4
    static let segmentGap: Double = 1.5

    /// Monospaced digits, medium weight (speed, RPM, gauge values).
    static func numeral(size: CGFloat) -> Font {
        .system(size: size, weight: .medium, design: .monospaced).monospacedDigit()
    }

    /// 12 pt semibold caps label; apply `.tracking(1.2)` and `.textCase(.uppercase)` via `HUDLabel`.
    static let labelFont = Font.system(size: 12, weight: .semibold)
    /// 17 pt caps unit under the speed.
    static let unitFont = Font.system(size: 17, weight: .semibold)
    /// Raw console.
    static let consoleFont = Font.system(size: 13, design: .monospaced)
}

/// Resolved colors for the current display mode (normal / night / high contrast).
struct HUDPalette: Sendable, Equatable {
    var bg: Color
    var surface: Color
    var surfaceHi: Color
    var hairline: Color
    var segOff: Color
    var redlineOff: Color
    var accent: Color
    var accentDim: Color
    var textPrimary: Color
    var textSecondary: Color
    var warn: Color
    var crit: Color
    var stale: Color
    /// Glow on lit segments (accent@0.45, radius 6). Off in night, high contrast, widget, Live Activity, CarPlay.
    var glow: Bool
    /// Added to every arc stroke width (High Contrast HUD: +2).
    var strokeBoost: CGFloat

    static let standard = HUDPalette(
        bg: HUDTheme.bg, surface: HUDTheme.surface, surfaceHi: HUDTheme.surfaceHi, hairline: HUDTheme.hairline,
        segOff: HUDTheme.segOff, redlineOff: HUDTheme.redlineOff, accent: HUDTheme.accent,
        accentDim: HUDTheme.accentDim, textPrimary: HUDTheme.textPrimary, textSecondary: HUDTheme.textSecondary,
        warn: HUDTheme.warn, crit: HUDTheme.crit, stale: HUDTheme.stale, glow: true, strokeBoost: 0)

    /// Night: accent #00B8CC, text #B8CCD1, bg #000000, no glow. warn/crit unchanged (safety).
    /// High contrast: segOff #22333D, no glow, stroke +2.
    static func make(night: Bool, highContrast: Bool, reduceTransparency: Bool = false) -> HUDPalette {
        var p = HUDPalette.standard
        if night {
            p.bg = Color(hex: 0x000000)
            p.accent = Color(hex: 0x00B8CC)
            p.accentDim = Color(hex: 0x087080)
            p.textPrimary = Color(hex: 0xB8CCD1)
            p.glow = false
        }
        if highContrast {
            p.segOff = Color(hex: 0x22333D)
            p.glow = false
            p.strokeBoost = 2
        }
        if reduceTransparency { p.glow = false }
        return p
    }

    /// Same palette without glow (widget / Live Activity / CarPlay images).
    var withoutGlow: HUDPalette {
        var p = self
        p.glow = false
        return p
    }
}

extension EnvironmentValues {
    @Entry var hudPalette: HUDPalette = .standard
}

/// Severity tint shared by gauges, chips and banners. Mirrors VehicleState.AlertLevel without importing it.
enum HUDSeverity: Int, Sendable, Comparable {
    case normal, warning, critical

    static func < (lhs: HUDSeverity, rhs: HUDSeverity) -> Bool { lhs.rawValue < rhs.rawValue }

    func color(_ p: HUDPalette) -> Color {
        switch self {
        case .normal: p.accent
        case .warning: p.warn
        case .critical: p.crit
        }
    }

    /// Alerts always carry an icon + text, never color alone.
    var symbol: String? {
        switch self {
        case .normal: nil
        case .warning: "exclamationmark.triangle.fill"
        case .critical: "exclamationmark.octagon.fill"
        }
    }

    var spoken: String {
        switch self {
        case .normal: "normal"
        case .warning: "warning"
        case .critical: "critical"
        }
    }
}

/// 12 pt semibold caps label, tracking 1.2.
struct HUDLabel: View {
    var text: String
    var color: Color?
    @Environment(\.hudPalette) private var palette

    init(_ text: String, color: Color? = nil) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(HUDTheme.labelFont)
            .tracking(1.2)
            .textCase(.uppercase)
            .foregroundStyle(color ?? palette.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

/// Card background: surface fill, radius 16 continuous, hairline border.
struct HUDCard: ViewModifier {
    @Environment(\.hudPalette) private var palette
    var padding: CGFloat = 12

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(palette.surface, in: .rect(cornerRadius: HUDTheme.cardRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: HUDTheme.cardRadius, style: .continuous)
                    .strokeBorder(palette.hairline, lineWidth: 1)
            }
    }
}

extension View {
    func hudCard(padding: CGFloat = 12) -> some View { modifier(HUDCard(padding: padding)) }
}

extension Color {
    /// 0xRRGGBB, sRGB.
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}
