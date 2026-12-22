// SideGauge.swift (WP5, DESIGN.md sec. 7). One gauge for any metric.
// `.card`: 240 degree solid arc with the value centred, unit under it, label at the bottom (coolant / volts).
// `.tile`: label, value + unit, horizontal scale with threshold notches (secondary tiles).
// `.compactCard` / `.compactTile`: the same two for the sideways dashboard, sized by `LandscapeFit`.
// Content height is fixed by the content, never by the space offered, so nothing can collapse.
// Only the arc / scale redraws per frame; text redraws when the snapshot changes.
import SwiftUI
import PIDDecoding
import ELM327
import VehicleState

struct SideGauge: View {
    enum Style: Equatable {
        case card, tile
        case compactCard(LandscapeFit, height: CGFloat)
        case compactTile(LandscapeFit, height: CGFloat)
    }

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
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var driver = GaugeDriver(timeConstant: 0.6)
    @State private var didLongPress = false

    var body: some View {
        let settings = model.settings
        let info = resolvedInfo(settings)
        let snap = held ?? model.snapshot
        let reading = resolvedReading(snap)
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
                case .compactCard(let fit, _):
                    compactCard(fit: fit, info: info, reading: reading, level: level, rules: rules)
                case .compactTile(let fit, let height):
                    compactTile(fit: fit, height: height, info: info, reading: reading, level: level, rules: rules)
                }
            }
            .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: fixedHeight, alignment: fixedHeight == nil ? .top : .center)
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
        .modifier(CompactLargeContent(isOn: isCompactCard, title: "\(info.name) \(info.text(reading)) \(info.unit)"))
    }

    private var padding: CGFloat {
        switch style {
        case .card: 12
        case .tile: 10
        case .compactCard: 6
        case .compactTile(let fit, _): fit.tileIsOneRow ? 4 : 2
        }
    }

    private var minHeight: CGFloat {
        switch style {
        case .card: 132 - padding * 2
        case .tile: 112 - padding * 2
        case .compactCard(_, let height), .compactTile(_, let height): max(height - padding * 2, 0)
        }
    }

    /// nil = as tall as the content (upright styles).
    private var fixedHeight: CGFloat? {
        switch style {
        case .card, .tile: nil
        case .compactCard, .compactTile: minHeight
        }
    }

    // MARK: Sideways styles

    private var isCompact: Bool { fixedHeight != nil }

    private var isCompactCard: Bool {
        if case .compactCard = style { true } else { false }
    }

    /// The short labels leave out "(approx.)", so the value itself says it is an estimate.
    private var isFuelEstimate: Bool {
        isCompact && [ConsultIIMetrics.fuelEconomy, ConsultIIMetrics.fuelRange, ConsultIIMetrics.instFuel,
                      ConsultIIMetrics.fuelUsed].contains { $0.key == key }
    }

    /// Fuel economy switches to L/h at standstill.
    private var showsLitersPerHour: Bool {
        guard isCompact, key == ConsultIIMetrics.fuelEconomy.key,
              case .litersPerHour = model.fuel.display() else { return false }
        return true
    }

    private func resolvedInfo(_ settings: AppSettings) -> MetricInfo {
        var info = MetricInfo.info(for: key, settings: settings)
        if isCompact { info.label = info.compactLabel }
        if showsLitersPerHour { info.unit = "L/h" }
        return info
    }

    private func resolvedReading(_ snap: VehicleSnapshot) -> Reading {
        let reading = snap.reading(key)
        // The range is known from the tank before the car has sent anything.
        if isCompact, key == ConsultIIMetrics.fuelRange.key, reading.value == nil,
           let range = model.fuelTank.rangeKm(litersPer100: model.settings.fuelTargetLitersPer100) {
            return Reading(value: range, date: nil, status: .fresh)
        }
        return reading
    }

    private func compactText(_ info: MetricInfo, _ reading: Reading) -> String {
        let text = info.text(reading)
        return isFuelEstimate && text != ReadingFormatter.placeholder ? "\u{2248}\(text)" : text
    }

    private func compactColor(_ reading: Reading, _ level: HUDSeverity) -> Color {
        guard reading.status == .fresh else { return palette.stale }
        return level == .normal ? palette.textPrimary : level.color(palette)
    }

    /// Arc with the value inside and the label in its bottom opening.
    private func compactCard(fit: LandscapeFit, info: MetricInfo, reading: Reading, level: HUDSeverity,
                             rules: [ThresholdRule]) -> some View {
        let side = CGFloat(fit.gaugeArc)
        let bands = info.bandsResolved(rules: rules)
        return ZStack(alignment: .top) {
            live(info: info, reading: reading) { fraction in
                SideArc(fraction: fraction, zero: info.zeroFraction, severity: level, bands: bands,
                        strokeWidth: side * 0.07 + palette.strokeBoost)
            }
            .frame(width: side, height: side)
            VStack(spacing: -2) {
                Text(compactText(info, reading))
                    .font(.system(size: fit.sideValueSize, weight: .semibold).monospacedDigit())
                    .foregroundStyle(compactColor(reading, level))
                Text(info.unit.isEmpty ? " " : info.unit)
                    .font(.system(size: fit.sideUnitSize, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: side * 0.68, height: side * 0.60)
            .padding(.top, side * 0.16)
        }
        .frame(maxWidth: .infinity)
        // The arc is open at the bottom: the label sits in that strip.
        .frame(height: side * 0.92, alignment: .top)
        .overlay(alignment: .bottom) {
            HStack(spacing: 4) {
                severityIcon(level)
                Text(info.label)
                    .font(.system(size: fit.sideLabelSize, weight: .semibold))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Color.clear.frame(width: Self.iconSlot, height: 1)
            }
        }
    }

    /// Label and value side by side, or the label on top in narrow columns and at large text sizes.
    private func compactTile(fit: LandscapeFit, height: CGFloat, info: MetricInfo, reading: Reading, level: HUDSeverity,
                             rules: [ThresholdRule]) -> some View {
        let large = typeSize.isAccessibilitySize
        // Beside the value, a long unit such as L/100 km would take the label's room.
        let unitUnderLabel = fit.tileIsOneRow && info.unit.count > 4
        let label = HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 0) {
                Text(info.label)
                    .font(.system(size: large ? 17 : fit.tileLabelSize, weight: .semibold))
                    .lineLimit((fit.tileIsOneRow && !unitUnderLabel) || large ? 2 : 1)
                    .minimumScaleFactor(0.75)
                    .multilineTextAlignment(.leading)
                if unitUnderLabel {
                    Text(info.unit)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .foregroundStyle(palette.textSecondary)
            severityIcon(level)
        }
        let value = HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(compactText(info, reading))
                .font(.system(size: fit.tileValueSize(height: height), weight: .semibold).monospacedDigit())
                .foregroundStyle(compactColor(reading, level))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .layoutPriority(1)
            if !info.unit.isEmpty, !unitUnderLabel {
                Text(info.unit)
                    .font(.system(size: fit.tileUnitSize, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        // An L/h value does not belong on the L/100 km scale.
        let scaled = showsLitersPerHour ? Reading(value: nil, date: nil, status: .missing) : reading
        return ZStack(alignment: .bottom) {
            Group {
                if fit.tileIsOneRow {
                    HStack(spacing: 4) {
                        label
                        Spacer(minLength: 0)
                        value.layoutPriority(1)
                    }
                    .padding(.bottom, 4)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        label
                        value.layoutPriority(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 3)
                }
            }
            .frame(maxHeight: .infinity)
            live(info: info, reading: scaled) { fraction in
                HUDLinearScale(fraction: fraction, zero: info.zeroFraction, height: 3, tint: level.color(palette))
            }
            .overlay { ScaleNotches(marks: info.thresholdMarks(rules: rules)) }
        }
        .padding(.horizontal, 8)
    }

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
        if isFuelEstimate, reading.value != nil { s = "about \(s)" }
        if reading.status == .unsupported { s = "Not supported by this vehicle" }
        else if reading.status == .stale { s += ", stale" }
        if level != .normal { s += ", \(level.spoken)" }
        return s
    }
}

/// The sideways gauges keep fixed text sizes, so large text shows them enlarged on touch and hold.
private struct CompactLargeContent: ViewModifier {
    var isOn: Bool
    var title: String

    func body(content: Content) -> some View {
        if isOn {
            content.accessibilityShowsLargeContentViewer { Text(title) }
        } else {
            content
        }
    }
}

/// Solid 240 degree arc in one Canvas: track, threshold bands, lit part, zero notch, tip.
private struct SideArc: View {
    /// nil = stale or missing: empty track.
    var fraction: Double?
    var zero: Double?
    var severity: HUDSeverity
    var bands: [ArcBand]
    /// nil = the upright width.
    var strokeWidth: CGFloat? = nil
    @Environment(\.hudPalette) private var palette

    private static let start = 150.0
    private static let sweep = 240.0

    var body: some View {
        let palette = palette
        let fraction = fraction
        let zero = zero
        let severity = severity
        let bands = bands
        let strokeWidth = strokeWidth
        Canvas { ctx, size in
            let width = strokeWidth ?? (8 + palette.strokeBoost)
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
