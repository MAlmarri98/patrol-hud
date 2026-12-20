// SideGauge.swift (WP5). One arc gauge for any metric: `.mini` (flank, 34 pt value) or `.strip` (24 pt value).
import SwiftUI
import PIDDecoding
import VehicleState

struct SideGauge: View {
    enum Style { case mini, strip }

    var key: MetricKey
    var style: Style = .mini
    /// Startup sweep stagger (coolant / voltage flanks start 0.15 s after RPM).
    var sweepDelay: Double = 0
    var onSelect: (MetricKey) -> Void = { _ in }

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.sweepClock) private var sweepClock
    @Environment(\.hudPalette) private var palette
    @State private var driver = GaugeDriver(timeConstant: 0.6)

    var body: some View {
        let settings = model.settings
        let info = MetricInfo.info(for: key, settings: settings)
        let reading = model.snapshot.reading(key)
        let level = model.snapshot.level(for: key).hudSeverity
        let valueText = info.text(reading)
        let valueSize: CGFloat = style == .mini ? 34 : 24

        let spec = makeSpec(info: info, rules: settings.alerts.rules)

        Button {
            onSelect(key)
        } label: {
            VStack(spacing: 2) {
                TimelineView(.animation) { tl in
                    let sweep = sweepClock?.frame(at: tl.date, delay: sweepDelay, reduceMotion: reduceMotion)
                    let target: Double? = (reading.status == .fresh) ? reading.value.map(info.fraction) : nil
                    let frac = driver.fraction(target: target, now: tl.date, reduceMotion: reduceMotion, sweep: sweep)
                    let state = ArcGaugeState(
                        fraction: frac, severity: level, peakFraction: nil,
                        tickOpacity: sweep?.tickOpacity ?? 1,
                        criticalOutline: level == .critical ? pulse(tl.date) : nil)
                    ZStack {
                        ArcGaugeCanvas(spec: spec, state: state)
                        VStack(spacing: 0) {
                            Text(valueText)
                                .font(HUDTheme.numeral(size: valueSize))
                                .foregroundStyle(reading.status == .fresh ? palette.textPrimary : palette.stale)
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                            if style == .mini {
                                Text(info.unit)
                                    .font(HUDTheme.labelFont)
                                    .foregroundStyle(palette.textSecondary)
                            }
                        }
                        .padding(.horizontal, 8)
                    }
                    .aspectRatio(1, contentMode: .fit)
                }
                HUDLabel(info.label)
                if style == .mini {
                    caption(reading)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(info.name)
        .accessibilityValue(accessibilityValue(info: info, reading: reading, level: level))
        .accessibilityHint("Opens details")
    }

    private func makeSpec(info: MetricInfo, rules: [ThresholdRule]) -> ArcGaugeSpec {
        var spec: ArcGaugeSpec = style == .mini ? .mini(zero: info.zeroFraction) : .strip(zero: info.zeroFraction)
        spec.bands = info.bandsResolved(rules: rules)
        return spec
    }

    @ViewBuilder
    private func caption(_ reading: Reading) -> some View {
        switch reading.status {
        case .unsupported:
            Text("Not supported").font(.caption2).foregroundStyle(palette.stale)
        case .stale:
            if let date = reading.date {
                Text("Last \(date, style: .relative) ago").font(.caption2).foregroundStyle(palette.stale)
            } else {
                Text(" ").font(.caption2)
            }
        default:
            Text(" ").font(.caption2)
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
