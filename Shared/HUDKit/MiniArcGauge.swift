// MiniArcGauge.swift (WP5). Small arc for the Live Activity small family, widget and CarPlay images.
// Static (no animation, no glow by default): the widget, Live Activity and CarPlay images must not animate.
import SwiftUI

struct MiniArcGauge: View {
    var label: String
    /// Already formatted ("--" when not fresh).
    var valueText: String
    /// 0...1, nil when not fresh (segOff only).
    var fraction: Double?
    var tint: Color = HUDTheme.accent
    var glow: Bool = false

    @Environment(\.hudPalette) private var palette

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                Canvas { ctx, size in
                    var p = glow ? palette : palette.withoutGlow
                    p.accent = tint
                    var spec = ArcGaugeSpec.mini()
                    spec.lineWidth = max(3, min(HUDTheme.strokeMini, side * 0.09))
                    ArcGaugeRenderer.draw(&ctx, size: size, spec: spec,
                                          state: ArcGaugeState(fraction: fraction, severity: .normal), palette: p)
                }
                VStack(spacing: 0) {
                    Text(valueText)
                        .font(HUDTheme.numeral(size: max(10, side * 0.3)))
                        .foregroundStyle(fraction == nil ? palette.stale : palette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(label)
                        .font(.system(size: max(8, side * 0.14), weight: .semibold))
                        .textCase(.uppercase)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .padding(.horizontal, side * 0.16)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(valueText == "--" ? "No data" : valueText)
    }
}
