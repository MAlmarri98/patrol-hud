// WidgetStyle.swift (WP7). Small view pieces shared by the Live Activity and the Last Readings widget.
import SwiftUI
import VehicleState

enum WidgetStyle {
    /// The gauge arc geometry (DESIGN): 240° sweep starting at 150°, 16 segments in the mini sizes.
    static let arcStart: Double = 150
    static let arcSweep: Double = 240

    /// The value or arc tint. No value = stale grey; otherwise the per-metric alert level.
    static func tint(_ level: AlertLevel, hasValue: Bool) -> Color {
        guard hasValue else { return HUDTheme.stale }
        switch level {
        case .none: return HUDTheme.accent
        case .warning: return HUDTheme.warn
        case .critical: return HUDTheme.crit
        }
    }

    /// Text tint for widget numerals: warn/crit tint on the value only, otherwise primary (DESIGN 13).
    static func valueTint(_ level: AlertLevel, hasValue: Bool, dimmed: Bool) -> Color {
        if !hasValue || dimmed { return HUDTheme.stale }
        switch level {
        case .none: return HUDTheme.textPrimary
        case .warning: return HUDTheme.warn
        case .critical: return HUDTheme.crit
        }
    }

    /// The color for the worst state overall (minimal DI ring, keyline, border).
    static func worstTint(_ level: AlertLevel, live: Bool) -> Color {
        guard live else { return HUDTheme.stale }
        switch level {
        case .none: return HUDTheme.accent
        case .warning: return HUDTheme.warn
        case .critical: return HUDTheme.crit
        }
    }

    static func alertSymbol(_ level: AlertLevel) -> String? {
        switch level {
        case .none: return nil
        case .warning: return "exclamationmark.triangle.fill"
        case .critical: return "exclamationmark.octagon.fill"
        }
    }
}

/// A segmented mini arc: unlit track plus the lit portion. Draws its own stroke inset so nothing clips.
struct WidgetArc: View {
    var fraction: Double?
    var tint: Color
    var size: CGFloat
    var lineWidth: CGFloat
    var segments: Int = 16

    var body: some View {
        ZStack {
            ArcGaugeShape(startAngle: WidgetStyle.arcStart, sweep: WidgetStyle.arcSweep,
                          segments: segments, fraction: 1)
                .stroke(HUDTheme.segOff, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
            if let fraction, fraction > 0 {
                ArcGaugeShape(startAngle: WidgetStyle.arcStart, sweep: WidgetStyle.arcSweep,
                              segments: segments, fraction: fraction)
                    .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
            }
        }
        .padding(lineWidth / 2)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The alert glyph (amber triangle or red octagon). Draws nothing when there is no alert.
struct AlertGlyph: View {
    var level: AlertLevel
    var size: CGFloat = 13

    var body: some View {
        if let name = WidgetStyle.alertSymbol(level) {
            Image(systemName: name)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(level == .critical ? HUDTheme.crit : HUDTheme.warn)
                .accessibilityLabel(level == .critical ? "Critical alert" : "Warning")
        }
    }
}
