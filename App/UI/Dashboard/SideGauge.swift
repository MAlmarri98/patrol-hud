// SideGauge.swift (WP5, DESIGN.md sec. 17.3 / 17.4). One gauge for any metric.
// `.card`: large coolant/volts style card (min height 132, value + unit + arc or bar).
// `.tile`: secondary tile (min height 112, mini arc on top, then value + unit, then name).
// Content height is fixed by the content, never by the space offered, so nothing can collapse.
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
    @Environment(\.hudPalette) private var palette
    @State private var driver = GaugeDriver(timeConstant: 0.6)
    @State private var didLongPress = false

    var body: some View {
        let settings = model.settings
        let info = MetricInfo.info(for: key, settings: settings)
        let reading = model.snapshot.reading(key)
        let level = model.snapshot.level(for: key).hudSeverity
        let spec = makeSpec(info: info, rules: settings.alerts.rules)

        Button {
            if didLongPress { didLongPress = false; return }
            onSelect(key)
        } label: {
            TimelineView(.animation) { tl in
                let sweep = sweepClock?.frame(at: tl.date, delay: sweepDelay, reduceMotion: reduceMotion)
                let target: Double? = (reading.status == .fresh) ? reading.value.map(info.fraction) : nil
                let frac = driver.fraction(target: target, now: tl.date, reduceMotion: reduceMotion, sweep: sweep)
                let state = ArcGaugeState(
                    fraction: frac, severity: level, peakFraction: nil,
                    tickOpacity: sweep?.tickOpacity ?? 1,
                    criticalOutline: level == .critical ? pulse(tl.date) : nil)
                Group {
                    switch style {
                    case .card: cardContent(info: info, reading: reading, level: level, spec: spec, state: state)
                    case .tile: tileContent(info: info, reading: reading, level: level, spec: spec, state: state)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hudCard(padding: style == .card ? 12 : 10)
        .overlay {
            if level != .normal {
                RoundedRectangle(cornerRadius: HUDTheme.cardRadius, style: .continuous)
                    .strokeBorder(level.color(palette), lineWidth: 1.5)
            }
        }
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

    private var minHeight: CGFloat {
        switch style {
        case .card: 132 - 24
        case .tile: (regular ? 128 : 112) - 20
        }
    }

    // MARK: Card (coolant / volts)

    private func cardContent(info: MetricInfo, reading: Reading, level: HUDSeverity,
                             spec: ArcGaugeSpec, state: ArcGaugeState) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                HUDLabel(info.label)
                Spacer(minLength: 0)
                severityIcon(level)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 8) {
                    valueRow(info: info, reading: reading, level: level, size: regular ? 44 : 40, unitSize: 17, floor: 0.6)
                    ArcGaugeCanvas(spec: smallSpec(spec, width: 6), state: state)
                        .frame(width: 56, height: 56)
                }
                VStack(alignment: .leading, spacing: 8) {
                    valueRow(info: info, reading: reading, level: level, size: regular ? 44 : 40, unitSize: 17, floor: 0.6)
                    segmentBar(fraction: state.fraction, level: level)
                }
            }
            caption(reading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Tile (secondary)

    private func tileContent(info: MetricInfo, reading: Reading, level: HUDSeverity,
                             spec: ArcGaugeSpec, state: ArcGaugeState) -> some View {
        let side: CGFloat = regular ? 60 : 52
        return VStack(spacing: 4) {
            ZStack(alignment: .topTrailing) {
                ArcGaugeCanvas(spec: smallSpec(spec, width: 4), state: state)
                    .frame(width: side, height: side)
                    .frame(maxWidth: .infinity)
                severityIcon(level)
            }
            valueRow(info: info, reading: reading, level: level, size: regular ? 28 : 24, unitSize: 13, floor: 0.7)
                .frame(maxWidth: .infinity)
            Text(info.label)
                .font(HUDTheme.labelFont)
                .tracking(0.8)
                .textCase(.uppercase)
                .foregroundStyle(palette.textSecondary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .multilineTextAlignment(.center)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            caption(reading)
        }
    }

    // MARK: Pieces

    /// Value and unit on the same baseline. Unit stays visible when the value is "--"; unitless metrics show none.
    private func valueRow(info: MetricInfo, reading: Reading, level: HUDSeverity,
                          size: CGFloat, unitSize: CGFloat, floor: CGFloat) -> some View {
        let fresh = reading.status == .fresh
        let color: Color = !fresh ? palette.stale : (level == .normal ? palette.textPrimary : level.color(palette))
        return HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(info.text(reading))
                .font(HUDTheme.numeral(size: size))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(floor)
            if !info.unit.isEmpty {
                Text(info.unit)
                    .font(.system(size: unitSize, weight: .semibold))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
        }
    }

    @ViewBuilder
    private func severityIcon(_ level: HUDSeverity) -> some View {
        if let symbol = level.symbol {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(level.color(palette))
                .accessibilityHidden(true)
        }
    }

    /// 24-segment linear bar for narrow cards.
    private func segmentBar(fraction: Double?, level: HUDSeverity) -> some View {
        let lit = Int(((fraction ?? 0) * 24).rounded())
        let color = level.color(palette)
        return HStack(spacing: 1.5) {
            ForEach(0..<24, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(i < lit ? color : palette.segOff)
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }

    private func smallSpec(_ spec: ArcGaugeSpec, width: CGFloat) -> ArcGaugeSpec {
        var s = spec
        s.lineWidth = width
        s.majorTicks = []
        s.minorTicks = []
        s.majorLabels = []
        return s
    }

    private func makeSpec(info: MetricInfo, rules: [ThresholdRule]) -> ArcGaugeSpec {
        var spec: ArcGaugeSpec = style == .card ? .mini(zero: info.zeroFraction) : .strip(zero: info.zeroFraction)
        spec.bands = info.bandsResolved(rules: rules)
        return spec
    }

    /// Reserves the line height so the card never jumps.
    @ViewBuilder
    private func caption(_ reading: Reading) -> some View {
        switch reading.status {
        case .unsupported:
            Text("Not supported").font(.system(size: 11)).foregroundStyle(palette.stale)
        case .stale:
            if let date = reading.date {
                Text("Last \(date, style: .relative) ago").font(.system(size: 11)).foregroundStyle(palette.stale)
            } else {
                Text(" ").font(.system(size: 11))
            }
        default:
            Text(" ").font(.system(size: 11))
        }
    }

    private func pulse(_ date: Date) -> Double {
        if reduceMotion { return 1 }
        return 0.65 + 0.35 * sin(date.timeIntervalSinceReferenceDate * 2 * .pi)
    }

    private func accessibilityValue(info: MetricInfo, reading: Reading, level: HUDSeverity) -> String {
        var s = info.spoken(reading)
        if reading.status == .unsupported { s = "Not supported by this vehicle" }
        else if reading.status == .stale { s += ", stale" }
        if level != .normal { s += ", \(level.spoken)" }
        return s
    }
}
