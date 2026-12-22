// GaugeDetailSheet.swift (WP5). Large value, status and thresholds for one metric.
import SwiftUI
import PIDDecoding
import VehicleState

struct DetailTarget: Identifiable, Hashable {
    var key: MetricKey
    var id: MetricKey { key }
}

struct GaugeDetailSheet: View {
    var key: MetricKey
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.hudPalette) private var palette

    var body: some View {
        let settings = model.settings
        let info = MetricInfo.info(for: key, settings: settings)
        let reading = model.snapshot.reading(key)
        let level = model.snapshot.level(for: key).hudSeverity
        let rate = model.diagnostics.rateHz[key]

        NavigationStack {
            ScrollView {
                VStack(spacing: HUDTheme.gap) {
                    valueCard(info: info, reading: reading, level: level, rules: settings.alerts.rules)
                    VStack(alignment: .leading, spacing: 12) {
                        row("Status", statusText(reading))
                        if let d = reading.date { row("Last sample", d.formatted(date: .omitted, time: .standard)) }
                        if let rate { row("Update rate", String(format: "%.1f Hz", rate)) }
                        row("Gauge range", "\(info.range.lowerBound.formatted()) to \(info.range.upperBound.formatted()) \(info.unit)")
                        if let rule = settings.alerts.rules.first(where: { $0.metric == key }) {
                            if let v = rule.warnAbove { row("Warn above", "\(v.formatted()) \(info.unit)", .warning) }
                            if let v = rule.critAbove { row("Critical above", "\(v.formatted()) \(info.unit)", .critical) }
                            if let v = rule.warnBelow { row("Warn below", "\(v.formatted()) \(info.unit)", .warning) }
                            if let v = rule.critBelow { row("Critical below", "\(v.formatted()) \(info.unit)", .critical) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .hudCard()
                }
                .padding(HUDTheme.marginPortrait)
            }
            .background(palette.bg)
            .navigationTitle(info.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func valueCard(info: MetricInfo, reading: Reading, level: HUDSeverity,
                           rules: [ThresholdRule]) -> some View {
        let text = info.text(reading)
        let isLive = reading.status == .fresh && text != ReadingFormatter.placeholder
        return VStack(alignment: .leading, spacing: 10) {
            HUDLabel(info.name)
            HUDValueText(text, unit: info.unit, size: HUDTheme.detailValueSize,
                         severity: isLive ? level : .normal, isStale: !isLive)
            HStack(spacing: 6) {
                if let symbol = level.symbol {
                    Image(systemName: symbol).foregroundStyle(level.color(palette))
                    Text(level.spoken.capitalized).foregroundStyle(palette.textPrimary)
                } else {
                    Text(statusText(reading)).foregroundStyle(palette.textSecondary)
                }
            }
            .font(.subheadline.weight(.semibold))
            .accessibilityElement(children: .combine)
            VStack(spacing: 4) {
                HUDLinearScale(fraction: isLive ? reading.value.map { info.fraction($0) } : nil,
                               zero: info.zeroFraction, height: 8)
                    .overlay { notches(info.thresholdMarks(rules: rules)) }
                HStack {
                    Text(info.range.lowerBound.formatted())
                    Spacer()
                    Text(info.range.upperBound.formatted())
                }
                .font(HUDTheme.axisFont)
                .monospacedDigit()
                .foregroundStyle(palette.textSecondary)
            }
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .hudCard(severity: isLive ? level : .normal)
    }

    /// All warn and critical limits, including the low ones.
    private func notches(_ marks: [ScaleMark]) -> some View {
        let palette = palette
        return Canvas { ctx, size in
            for mark in marks {
                let x = min(max(size.width * CGFloat(mark.position) - 1, 0), max(size.width - 2, 0))
                ctx.fill(Path(CGRect(x: x, y: 0, width: 2, height: size.height)),
                         with: .color(mark.severity.color(palette)))
            }
        }
        .allowsHitTesting(false)
    }

    private func statusText(_ r: Reading) -> String {
        switch r.status {
        case .fresh: "Live"
        case .stale: "Stale (no recent sample)"
        case .unsupported: "Not supported by this vehicle"
        case .missing: "No data"
        }
    }

    private func row(_ title: String, _ value: String, _ severity: HUDSeverity = .normal) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                rowTitle(title, severity)
                Spacer(minLength: 12)
                rowValue(value)
            }
            VStack(alignment: .leading, spacing: 2) {
                rowTitle(title, severity)
                rowValue(value)
            }
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    private func rowTitle(_ title: String, _ severity: HUDSeverity) -> some View {
        HStack(spacing: 6) {
            if let symbol = severity.symbol {
                Image(systemName: symbol).foregroundStyle(severity.color(palette)).accessibilityHidden(true)
            }
            Text(title).foregroundStyle(palette.textSecondary)
        }
    }

    private func rowValue(_ value: String) -> some View {
        Text(value).foregroundStyle(palette.textPrimary).monospacedDigit()
    }
}
