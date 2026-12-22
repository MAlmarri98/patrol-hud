// CompactHeroHeader.swift. Pinned speed + RPM readout that fades in as the hero RPM gauge scrolls away.
// Driven by `progress` (0 = hero fully visible, 1 = hero collapsed). Digits use fixedSize so they never clip.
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
    @Environment(\.hudPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let snap = model.snapshot
        let rpm = snap.reading(.standard(.rpm))
        let speed = snap.reading(.standard(.speed))
        let level = snap.level(for: .standard(.rpm)).hudSeverity
        let speedText = ReadingFormatter.string(speed, decimals: 0)
        let rpmText = ReadingFormatter.string(rpm, decimals: 0)
        let maxRPM = model.settings.engine.gaugeMaxRPM
        let rpmFraction: Double = rpm.status == .fresh ? min(max((rpm.value ?? 0) / maxRPM, 0), 1) : 0
        // Not scroll-linked: either fully shown or fully hidden, so it never rests mid-fade.
        let reveal: Double = shown ? 1 : 0
        let tint = level.color(palette)
        let scale: CGFloat = reduceMotion ? 1 : CGFloat(0.94 + 0.06 * reveal)
        let lift: CGFloat = 0
        let blur: CGFloat = reduceMotion ? 0 : CGFloat(4 * (1 - reveal))

        VStack(spacing: 6) {
            TimelineView(.animation(paused: !shown)) { tl in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(speedDriver.text(speed, snapshot: snap, gps: model.speedLimit.gpsFix, now: tl.date))
                        .font(HUDTheme.numeral(size: 34))
                        .foregroundStyle(speedDriver.color(speed, isOver: model.speedLimit.isOver, now: tl.date, palette: palette))
                        .lineLimit(1)
                        .fixedSize()
                    Text("km/h")
                        .font(HUDTheme.labelFont)
                        .foregroundStyle(palette.textSecondary)
                        .fixedSize()
                    if let limit = model.speedLimit.limitKmh {
                        SpeedLimitSignView(limitKmh: Int(limit.rounded()), size: 30, approximate: model.speedLimit.limitIsApproximate)
                            .fixedSize()
                    }
                    Spacer(minLength: 8)
                    Text(rpmText)
                        .font(HUDTheme.numeral(size: 26))
                        .foregroundStyle(rpm.status == .fresh ? tint : palette.stale)
                        .shadow(color: palette.glow ? tint.opacity(0.55) : .clear, radius: 6)
                        .lineLimit(1)
                        .fixedSize()
                    Text("RPM")
                        .font(HUDTheme.labelFont)
                        .foregroundStyle(palette.textSecondary)
                        .fixedSize()
                }
            }
            rpmBar(fraction: rpmFraction, tint: tint)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(palette.surface.opacity(0.92), in: .rect(cornerRadius: HUDTheme.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: HUDTheme.cardRadius, style: .continuous)
                .strokeBorder(palette.accent.opacity(0.18 + 0.22 * reveal), lineWidth: 1)
        }
        .shadow(color: palette.glow ? palette.accent.opacity(0.18 * reveal) : .clear, radius: 10)
        .background(alignment: .top) {
            // Opaque backdrop so gauge content scrolling underneath never shows through the header.
            palette.bg
                .padding(.top, -12)
                .padding(.horizontal, -20)
                .padding(.bottom, -6)
        }
        .opacity(reveal)
        .scaleEffect(scale, anchor: .top)
        .offset(y: lift)
        .blur(radius: blur)
        .contentShape(Rectangle())
        .onTapGesture { onSelect(.standard(.rpm)) }
        .accessibilityHidden(reveal < 0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Engine speed and vehicle speed")
        .accessibilityValue("\(rpmText) RPM, \(speedText) kilometres per hour")
        .accessibilityAddTraits(.isButton)
        .allowsHitTesting(reveal > 0.9)
    }

    private func rpmBar(fraction: Double, tint: Color) -> some View {
        GeometryReader { geo in
            let width = geo.size.width * CGFloat(fraction)
            ZStack(alignment: .leading) {
                Capsule().fill(palette.segOff)
                Capsule()
                    .fill(tint)
                    .frame(width: width)
                    .shadow(color: palette.glow ? tint.opacity(0.6) : .clear, radius: 4)
            }
        }
        .frame(height: 3)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: fraction)
    }
}
