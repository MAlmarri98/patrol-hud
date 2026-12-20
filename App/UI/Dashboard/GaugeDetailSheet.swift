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
                VStack(spacing: 16) {
                    HUDLabel(info.name)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(info.text(reading))
                            .font(HUDTheme.numeral(size: 88))
                            .foregroundStyle(reading.status == .fresh ? level.color(palette) : palette.stale)
                            .minimumScaleFactor(0.5).lineLimit(1)
                        Text(info.unit).font(HUDTheme.unitFont).foregroundStyle(palette.textSecondary)
                    }
                    if let sym = level.symbol {
                        Label(level.spoken.capitalized, systemImage: sym).foregroundStyle(level.color(palette))
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        row("Status", statusText(reading))
                        if let d = reading.date { row("Last sample", d.formatted(date: .omitted, time: .standard)) }
                        if let rate { row("Update rate", String(format: "%.1f Hz", rate)) }
                        row("Gauge range", "\(info.range.lowerBound.formatted()) to \(info.range.upperBound.formatted()) \(info.unit)")
                        if let rule = settings.alerts.rules.first(where: { $0.metric == key }) {
                            if let v = rule.warnAbove { row("Warn above", "\(v.formatted()) \(info.unit)") }
                            if let v = rule.critAbove { row("Critical above", "\(v.formatted()) \(info.unit)") }
                            if let v = rule.warnBelow { row("Warn below", "\(v.formatted()) \(info.unit)") }
                            if let v = rule.critBelow { row("Critical below", "\(v.formatted()) \(info.unit)") }
                        }
                    }
                    .hudCard()
                }
                .padding()
            }
            .background(palette.bg)
            .navigationTitle(info.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func statusText(_ r: Reading) -> String {
        switch r.status {
        case .fresh: "Live"
        case .stale: "Stale (no recent sample)"
        case .unsupported: "Not supported by this vehicle"
        case .missing: "No data"
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundStyle(palette.textSecondary)
            Spacer()
            Text(v).foregroundStyle(palette.textPrimary).monospacedDigit()
        }
        .font(.system(size: 15))
    }
}
