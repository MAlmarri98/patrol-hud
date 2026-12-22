// CompactHeroHeader.swift. Pinned speed + RPM readout that fades in once the hero dial has scrolled away.
// Binary visibility at a fixed position; opaque surface, no blur or shadow (DESIGN.md sec. 10).
import SwiftUI
import PIDDecoding
import VehicleState

struct CompactHeroHeader: View {
    /// Binary visibility (hysteresis decided upstream). Shown = fully opaque, fixed position.
    var shown: Bool
    /// Smoothed speed digits, shared with the hero gauge.
    var speedDriver: SpeedReadoutDriver
    var onSelect: (MetricKey) -> Void = { _ in }

    @Environment(AppModel.self) private var model
    @Environment(\.heldSnapshot) private var held
    @Environment(\.hudPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var barDriver = GaugeDriver(timeConstant: 0.15)

    var body: some View {
        let snap = held ?? model.snapshot
        let rpm = snap.reading(.standard(.rpm))
        let speed = snap.reading(.standard(.speed))
        let level = snap.level(for: .standard(.rpm)).hudSeverity
        let speedText = ReadingFormatter.string(speed, decimals: 0)
        let rpmText = ReadingFormatter.string(rpm, decimals: 0)
        let maxRPM = max(model.settings.engine.gaugeMaxRPM, 1000)
        let redline = TaperedArc.clamp(model.settings.engine.redlineRPM / maxRPM)
        let target: Double? = rpm.status == .fresh ? rpm.value.map { TaperedArc.clamp($0 / maxRPM) } : nil

        TimelineView(.animation(paused: !shown || held != nil)) { tl in
            let digitColor = speedDriver.color(speed, isOver: model.speedLimit.isOver, now: tl.date, palette: palette)
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(speedDriver.text(speed, snapshot: snap, gps: model.speedLimit.gpsFix, now: tl.date))
                            .font(HUDTheme.numeral(size: 36))
                            .foregroundStyle(digitColor)
                        Text("km/h")
                            .font(HUDTheme.labelFont)
                            .foregroundStyle(palette.textSecondary)
                    }
                    .lineLimit(1)
                    .fixedSize()
                    // Always laid out, so going over the limit moves nothing.
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.crit)
                        .opacity(digitColor == palette.crit ? 1 : 0)
                    if let limit = model.speedLimit.limitKmh {
                        SpeedLimitSignView(limitKmh: Int(limit.rounded()), size: 30, approximate: model.speedLimit.limitIsApproximate)
                            .fixedSize()
                    }
                    Spacer(minLength: 4)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(rpmText)
                            .font(HUDTheme.numeral(size: 20))
                            .foregroundStyle(rpm.status == .fresh
                                             ? (level == .normal ? palette.textPrimary : level.color(palette))
                                             : palette.stale)
                        Text("rpm")
                            .font(HUDTheme.labelFont)
                            .foregroundStyle(palette.textSecondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                }
                .frame(minHeight: 44)
                rpmBar(fraction: barDriver.fraction(target: target, now: tl.date, reduceMotion: reduceMotion, sweep: nil),
                       redline: redline, tint: level.color(palette))
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.bottom, 8)
        .background {
            // Opaque and wider than the content, so gauges scrolling underneath never show through.
            palette.surface
                .overlay(alignment: .bottom) { palette.hairline.frame(height: 1) }
                .padding(.top, -12)
                .padding(.horizontal, -24)
        }
        .opacity(shown ? 1 : 0)
        .contentShape(Rectangle())
        .onTapGesture { onSelect(.standard(.rpm)) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Engine speed and vehicle speed")
        .accessibilityValue("\(rpmText) RPM, \(speedText) kilometres per hour")
        .accessibilityAddTraits(.isButton)
        .accessibilityHidden(!shown)
        .allowsHitTesting(shown)
    }

    /// Linear echo of the hero arc: 2 to 6 pt taper, redline zone at the end. nil fraction = unlit track only.
    private func rpmBar(fraction: Double?, redline: Double, tint: Color) -> some View {
        let palette = palette
        return Canvas { ctx, size in
            func wedge(_ from: Double, _ to: Double) -> Path {
                func top(_ f: Double) -> CGFloat { size.height - (2 + (size.height - 2) * CGFloat(f)) }
                let x0 = size.width * CGFloat(from), x1 = size.width * CGFloat(to)
                var p = Path()
                p.addLines([CGPoint(x: x0, y: size.height), CGPoint(x: x0, y: top(from)),
                            CGPoint(x: x1, y: top(to)), CGPoint(x: x1, y: size.height)])
                p.closeSubpath()
                return p
            }
            ctx.fill(wedge(0, redline), with: .color(palette.segOff))
            if redline < 1 { ctx.fill(wedge(redline, 1), with: .color(palette.redlineOff)) }
            guard let fraction else { return }
            let f = TaperedArc.clamp(fraction)
            ctx.fill(wedge(0, min(f, redline)), with: .color(tint))
            if f > redline { ctx.fill(wedge(redline, f), with: .color(palette.crit)) }
        }
        .frame(height: 6)
    }
}
