// SideGauge.swift (WP5, DESIGN.md sec. 7). One gauge for any metric.
// `.card`: 240 degree solid arc with the value centred, unit under it, label at the bottom (coolant / volts).
// `.tile`: label, value + unit, horizontal scale with threshold notches (secondary tiles).
// Content height is fixed by the content, never by the space offered, so nothing can collapse.
// Only the arc / scale redraws per frame; text redraws when the snapshot changes.
import SwiftUI
import PIDDecoding
import VehicleState

struct SideGauge: View {
    enum Style { case card, tile }

    var key: MetricKey
    var style: Style = .card
    /// Startup sweep stagger (coolant / voltage flanks start 0.15 s after RPM).
    var sweepDelay: Double = 0
    /// True when the container is regular width (>= 400 pt): larger fonts.
    var regular: Bool = false
    var onSelect: (MetricKey) -> Void = { _ in }
    var onLongPress: () -> Void = {}

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.sweepClock) private var sweepClock
    @Environment(\.heldSnapshot) private var held
    @Environment(\.hudPalette) private var palette
    @State private var driver = GaugeDriver(timeConstant: 0.6)
    @State private var didLongPress = false

    var body: some View {
        let settings = model.settings
        let info = MetricInfo.info(for: key, settings: settings)
        let snap = held ?? model.snapshot
        let reading = snap.reading(key)
        let level = snap.level(for: key).hudSeverity
        let rules = settings.alerts.rules

        Button {
            if didLongPress { didLongPress = false; return }
            onSelect(key)
        } label: {
            Group {
                switch style {
                case .card: cardContent(info: info, reading: reading, level: level, rules: rules)
                case .tile: tileContent(info: info, reading: reading, level: level, rules: rules)
                }
            }
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hudCard(padding: padding, severity: level)
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.6).onEnded { _ in
            didLongPress = true
            onLongPress()
            // Safety reset in case the trailing tap never arrives.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { didLongPress = false }
        })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(info.name)
        .accessibilityValue(accessibilityValue(info: info, reading: reading, level: level))
        .accessibilityHint("Opens details")
    }

    private var padding: CGFloat { style == .card ? 12 : 10 }

    private var minHeight: CGFloat { (style == .card ? 132 : 112) - padding * 2 }

    // MARK: Card (coolant / volts)

    private func cardContent(info: MetricInfo, reading: Reading, level: HUDSeverity, rules: [ThresholdRule]) -> some View {
        // Fixed sides: the smallest card is 138 pt wide (320 pt screen).
        let side: CGFloat = regular ? 132 : 108
        let bands = info.bandsResolved(rules: rules)
        return VStack(spacing: 4) {
            ZStack {
                live(info: info, reading: reading) { fraction in
                    SideArc(fraction: fraction, zero: info.zeroFraction, severity: level, bands: bands)
                }
                VStack(spacing: -2) {
                    HUDValueText(info.text(reading), size: HUDTheme.cardValueSize, severity: level,
                                 isStale: reading.status != .fresh)
                    // A blank unit keeps its line, so every card has the same layout.
                    Text(info.unit.isEmpty ? " " : info.unit)
                        .font(HUDTheme.unitFont)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                }
                .frame(width: side * 0.68)
                .padding(.top, side * 0.08)
            }
            .frame(width: side, height: side)
            // The arc is open at the bottom: give that empty strip back to the label.
            .frame(height: side * 0.82, alignment: .top)
            HStack(spacing: 4) {
                severityIcon(level)
                HUDLabel(info.label).multilineTextAlignment(.center)
                // Balances the icon slot so the label stays centred.
                Color.clear.frame(width: Self.iconSlot, height: 1)
            }
            caption(reading)
        }
        .frame(maxWidth: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    // MARK: Tile (secondary)

    private func tileContent(info: MetricInfo, reading: Reading, level: HUDSeverity, rules: [ThresholdRule]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 2) {
                // Two lines always reserved: tiles in a row stay the same height.
                Text(info.label)
                    .font(HUDTheme.labelFont)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(2, reservesSpace: true)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                severityIcon(level)
            }
            tileValue(info: info, reading: reading, level: level)
            live(info: info, reading: reading) { fraction in
                HUDLinearScale(fraction: fraction, zero: info.zeroFraction, tint: level.color(palette))
            }
            .overlay { ScaleNotches(marks: info.thresholdMarks(rules: rules)) }
            caption(reading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Small 13 pt unit (not `HUDValueText`): a tile is only about 86 pt wide, and the unit must never be cut off.
    private func tileValue(info: MetricInfo, reading: Reading, level: HUDSeverity) -> some View {
        let fresh = reading.status == .fresh
        let color: Color = !fresh ? palette.stale : (level == .normal ? palette.textPrimary : level.color(palette))
        return HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(info.text(reading))
                .font(HUDTheme.numeral(size: HUDTheme.tileValueSize))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            if !info.unit.isEmpty {
                Text(info.unit)
                    .font(.system(.footnote, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
        }
    }

    // MARK: Pieces

    private static let iconSlot: CGFloat = 14

    /// The only per-frame part: smooths the value (or follows the startup sweep) and hands the fraction to `content`.
    private func live<V: View>(info: MetricInfo, reading: Reading,
                               @ViewBuilder content: @escaping (Double?) -> V) -> some View {
        let target: Double? = reading.status == .fresh ? reading.value.map(info.fraction) : nil
        return TimelineView(.animation(paused: held != nil)) { tl in
            let sweep = sweepClock?.frame(at: tl.date, delay: sweepDelay, reduceMotion: reduceMotion)
            content(driver.fraction(target: target, now: tl.date, reduceMotion: reduceMotion, sweep: sweep))
                .opacity(sweep?.tickOpacity ?? 1)
        }
    }

    /// The slot is always reserved, so an alert never moves the label.
    private func severityIcon(_ level: HUDSeverity) -> some View {
        ZStack {
            if let symbol = level.symbol {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(level.color(palette))
                    .hudCriticalPulse(level == .critical)
            }
        }
        .frame(width: Self.iconSlot, height: 15)
        .accessibilityHidden(true)
    }

    /// Always one line, so the card never jumps.
    private func caption(_ reading: Reading) -> some View {
        captionText(reading)
            .font(.system(.caption2))
            .foregroundStyle(palette.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func captionText(_ reading: Reading) -> Text {
        switch reading.status {
        case .unsupported:
            return Text("Not supported")
        case .stale:
            guard let date = reading.date else { return Text(" ") }
            return Text("Last \(date, style: .relative) ago")
        default:
            return Text(" ")
        }
    }

    private func accessibilityValue(info: MetricInfo, reading: Reading, level: HUDSeverity) -> String {
        var s = info.spoken(reading)
        if reading.status == .unsupported { s = "Not supported by this vehicle" }
        else if reading.status == .stale { s += ", stale" }
        if level != .normal { s += ", \(level.spoken)" }
        return s
    }
}

/// Solid 240 degree arc in one Canvas: track, threshold bands, lit part, zero notch, tip.
private struct SideArc: View {
    /// nil = stale or missing: empty track.
    var fraction: Double?
    var zero: Double?
    var severity: HUDSeverity
    var bands: [ArcBand]
    @Environment(\.hudPalette) private var palette

    private static let start = 150.0
    private static let sweep = 240.0

    var body: some View {
        let palette = palette
        let fraction = fraction
        let zero = zero
        let severity = severity
        let bands = bands
        Canvas { ctx, size in
            let width = 8 + palette.strokeBoost
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            // 6 pt outside the arc is always kept for the bands.
            let radius = max(min(size.width, size.height) / 2 - 6 - width / 2, 1)
            let stroke = StrokeStyle(lineWidth: width, lineCap: .butt)

            func arc(_ from: Double, _ to: Double, radius: CGFloat) -> Path {
                var path = Path()
                path.addArc(center: center, radius: radius,
                            startAngle: .degrees(Self.start + Self.sweep * from),
                            endAngle: .degrees(Self.start + Self.sweep * to), clockwise: false)
                return path
            }
            func tick(_ position: Double, overhang: CGFloat) -> Path {
                let angle = (Self.start + Self.sweep * position) * .pi / 180
                let dx = CGFloat(cos(angle)), dy = CGFloat(sin(angle))
                let inner = radius - width / 2 - overhang, outer = radius + width / 2 + overhang
                var path = Path()
                path.move(to: CGPoint(x: center.x + dx * inner, y: center.y + dy * inner))
                path.addLine(to: CGPoint(x: center.x + dx * outer, y: center.y + dy * outer))
                return path
            }

            ctx.stroke(arc(0, 1, radius: radius), with: .color(palette.segOff), style: stroke)
            for band in bands {
                ctx.stroke(arc(band.from, band.to, radius: radius + width / 2 + 3),
                           with: .color(band.severity.color(palette)), lineWidth: 2)
            }
            if let fraction {
                let from = min(zero ?? 0, fraction), to = max(zero ?? 0, fraction)
                if to > from {
                    let shading: GraphicsContext.Shading
                    if severity == .normal && zero == nil {
                        // Starts 10 degrees early so the gradient seam stays off the arc.
                        shading = .conicGradient(
                            Gradient(stops: [.init(color: palette.accentDim, location: 0),
                                             .init(color: palette.accent, location: (Self.sweep + 10) / 360)]),
                            center: center, angle: .degrees(Self.start - 10))
                    } else {
                        shading = .color(severity.color(palette))
                    }
                    ctx.stroke(arc(from, to, radius: radius), with: shading, style: stroke)
                }
            }
            if let zero {
                ctx.stroke(tick(zero, overhang: 1), with: .color(palette.textSecondary), lineWidth: 2)
            }
            if let fraction {
                ctx.stroke(tick(fraction, overhang: 1), with: .color(palette.needle), lineWidth: 3)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Static 2 pt threshold notches laid over a `HUDLinearScale` (which takes only one of each; volts has low and high).
private struct ScaleNotches: View {
    var marks: [ScaleMark]
    @Environment(\.hudPalette) private var palette

    var body: some View {
        let palette = palette
        let marks = marks
        Canvas { ctx, size in
            for mark in marks {
                let x = min(max(size.width * CGFloat(mark.position) - 1, 0), max(size.width - 2, 0))
                ctx.fill(Path(CGRect(x: x, y: 1, width: 2, height: max(size.height - 2, 0))),
                         with: .color(mark.severity.color(palette)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
