// TripDetailView.swift (WP5). Charts per metric plus CSV share.
import SwiftUI
import Charts
import PIDDecoding
import ELM327
import VehicleState

struct TripDetailView: View {
    var ref: TripSummaryRef
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @State private var trip: Trip?
    @State private var csvURL: URL?
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(spacing: HUDTheme.gap) {
                if let error {
                    Text(error).foregroundStyle(palette.warn).hudCard()
                }
                if let trip {
                    summary(trip)
                    chart(trip, key: .standard(.speed), title: "SPEED", unit: "km/h", color: palette.accent, rules: [])
                    chart(trip, key: .standard(.rpm), title: "RPM", unit: "rpm", color: palette.accent,
                          rules: [(model.settings.engine.redlineRPM, palette.crit)])
                    chart(trip, key: .standard(.coolant), title: "COOLANT", unit: "\u{00B0}C", color: palette.accent,
                          rules: thresholds(for: .standard(.coolant)))
                    chart(trip, key: .standard(.voltage), title: "VOLTAGE", unit: "V", color: palette.accent,
                          rules: thresholds(for: .standard(.voltage)))
                } else if error == nil {
                    ProgressView().padding()
                }
            }
            .padding(HUDTheme.marginPortrait)
        }
        .background(palette.bg)
        .navigationTitle(ref.start.formatted(date: .abbreviated, time: .shortened))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let csvURL {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: csvURL) { Label("Export CSV", systemImage: "square.and.arrow.up") }
                }
            }
        }
        .task { load() }
    }

    private func summary(_ t: Trip) -> some View {
        let s = t.summary
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                kv("DURATION", TripListView.format(duration: TripListView.seconds(s.duration)))
                Spacer()
                kv("DISTANCE", s.distanceKm.map { String(format: "%.1f km", $0) } ?? ReadingFormatter.placeholder)
            }
            HStack {
                kv("MAX RPM", s.maxRPM.map { String(format: "%.0f", $0) } ?? ReadingFormatter.placeholder)
                Spacer()
                kv("MAX COOLANT", s.maxCoolant.map { String(format: "%.0f \u{00B0}C", $0) } ?? ReadingFormatter.placeholder)
                Spacer()
                kv("MIN VOLT", s.minVoltage.map { String(format: "%.1f V", $0) } ?? ReadingFormatter.placeholder)
            }
            HStack {
                kv("FUEL USED (APPROX.)", s.fuelLiters.map { String(format: "%.1f L", $0) } ?? ReadingFormatter.placeholder)
                Spacer()
                kv("AVG (APPROX.)", s.avgLitersPer100.map { String(format: "%.1f L/100 km", $0) } ?? ReadingFormatter.placeholder)
            }
        }
        .hudCard()
    }

    private func kv(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HUDLabel(k)
            Text(v).font(HUDTheme.numeral(size: 20)).foregroundStyle(palette.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }

    private func thresholds(for key: MetricKey) -> [(Double, Color)] {
        guard let r = model.settings.alerts.rules.first(where: { $0.metric == key }) else { return [] }
        var out: [(Double, Color)] = []
        if let v = r.warnAbove { out.append((v, palette.warn)) }
        if let v = r.critAbove { out.append((v, palette.crit)) }
        if let v = r.warnBelow { out.append((v, palette.warn)) }
        if let v = r.critBelow { out.append((v, palette.crit)) }
        return out
    }

    private struct Point: Identifiable { let id: Int; let date: Date; let value: Double }

    private func points(_ t: Trip, _ key: MetricKey) -> [Point] {
        t.rows.enumerated().compactMap { i, r in r.values[key].map { Point(id: i, date: r.date, value: $0) } }
    }

    @ViewBuilder
    private func chart(_ t: Trip, key: MetricKey, title: String, unit: String, color: Color,
                       rules: [(Double, Color)]) -> some View {
        let pts = points(t, key)
        VStack(alignment: .leading, spacing: 8) {
            HStack { HUDLabel(title); Spacer(); Text(unit).font(HUDTheme.unitFont).foregroundStyle(palette.textSecondary) }
            if pts.isEmpty {
                Text("No data recorded").font(.footnote).foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            } else {
                Chart {
                    ForEach(pts) { p in
                        LineMark(x: .value("Time", p.date), y: .value(title, p.value))
                            .foregroundStyle(color).interpolationMethod(.linear)
                    }
                    ForEach(Array(rules.enumerated()), id: \.offset) { _, r in
                        RuleMark(y: .value("Threshold", r.0))
                            .foregroundStyle(r.1)
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(palette.hairline)
                    AxisValueLabel(format: .dateTime.hour().minute()).foregroundStyle(palette.textSecondary)
                } }
                .chartYAxis { AxisMarks { _ in
                    AxisGridLine().foregroundStyle(palette.hairline)
                    AxisValueLabel().foregroundStyle(palette.textSecondary)
                } }
                .frame(height: 140)
                .accessibilityLabel("\(title) chart")
                .accessibilityValue(summaryText(pts, unit))
            }
        }
        .hudCard()
    }

    private func summaryText(_ pts: [Point], _ unit: String) -> String {
        guard let lo = pts.map(\.value).min(), let hi = pts.map(\.value).max() else { return "No data" }
        return String(format: "Minimum %.0f, maximum %.0f %@", lo, hi, unit)
    }

    private func load() {
        do {
            let t = try model.trips.load(ref.id)
            trip = t
            var names: [MetricKey: (name: String, unit: String)] = [:]
            for id in MetricID.allCases {
                let s = StandardPIDs.spec(id)
                names[.standard(id)] = (s.name, s.unit)
            }
            for c in model.settings.session.customPIDs { names[.custom(c.id)] = (c.name, c.unit) }
            for x in ConsultIIMetrics.extras { names[x.key] = (x.name, x.unit) }
            let text = CSVExporter.csv(t, names: names)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("patrol-trip-\(ref.id.uuidString.prefix(8))")
                .appendingPathExtension("csv")
            try text.write(to: url, atomically: true, encoding: .utf8)
            csvURL = url
        } catch {
            self.error = "Could not load this trip: \(error.localizedDescription)"
        }
    }
}
