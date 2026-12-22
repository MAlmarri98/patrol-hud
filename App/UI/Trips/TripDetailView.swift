// TripDetailView.swift (WP5). Charts per metric plus CSV share.
import SwiftUI
import PIDDecoding
import ELM327
import VehicleState

struct TripDetailView: View {
    var ref: TripSummaryRef
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var trip: Trip?
    @State private var csvURL: URL?
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(spacing: HUDTheme.gap) {
                if let error {
                    Label { Text(error).foregroundStyle(palette.textPrimary) } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(palette.warn)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .hudCard()
                }
                if let trip {
                    summary(trip)
                    HUDTimeChart(title: "Speed", unit: "km/h", points: points(trip, .standard(.speed)))
                    HUDTimeChart(title: "RPM", unit: "rpm", points: points(trip, .standard(.rpm)),
                                 rules: [redlineRule])
                    HUDTimeChart(title: "Coolant", unit: "\u{00B0}C", points: points(trip, .standard(.coolant)),
                                 rules: thresholds(for: .standard(.coolant)))
                    HUDTimeChart(title: "Voltage", unit: "V", decimals: 1, points: points(trip, .standard(.voltage)),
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
        let seconds = TripListView.seconds(s.duration)
        let average = s.distanceKm.flatMap { seconds > 0 ? $0 / (seconds / 3600) : nil }
        let columns = Array(repeating: GridItem(.flexible(), spacing: HUDTheme.gap, alignment: .topLeading),
                            count: HUDTheme.columns(2, for: typeSize))
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
            HUDStat(label: "Duration", value: TripListView.format(duration: seconds))
            HUDStat(label: "Distance", value: text(s.distanceKm, 1), unit: "km")
            HUDStat(label: "Average speed", value: text(average, 0), unit: "km/h", isReference: true)
            HUDStat(label: "Max RPM", value: text(s.maxRPM, 0), unit: "rpm", isReference: true)
            HUDStat(label: "Max coolant", value: text(s.maxCoolant, 0), unit: "\u{00B0}C", isReference: true)
            HUDStat(label: "Min voltage", value: text(s.minVoltage, 1), unit: "V", isReference: true)
            HUDStat(label: "Fuel used (approx.)", value: text(s.fuelLiters, 1), unit: "L", isReference: true)
            HUDStat(label: "Average (approx.)", value: text(s.avgLitersPer100, 1), unit: "L/100 km", isReference: true)
        }
        .hudCard()
    }

    private func text(_ value: Double?, _ decimals: Int) -> String {
        guard let value, value.isFinite else { return ReadingFormatter.placeholder }
        return String(format: "%.\(decimals)f", value)
    }

    private var redlineRule: HUDChartRule {
        let rpm = model.settings.engine.redlineRPM
        return HUDChartRule(id: 0, value: rpm, label: "Redline \(plain(rpm))", severity: .critical)
    }

    private func thresholds(for key: MetricKey) -> [HUDChartRule] {
        guard let r = model.settings.alerts.rules.first(where: { $0.metric == key }) else { return [] }
        let limits: [(Double?, String, HUDSeverity)] = [
            (r.warnAbove, "Warning", .warning), (r.critAbove, "Critical", .critical),
            (r.warnBelow, "Low warning", .warning), (r.critBelow, "Low critical", .critical),
        ]
        return limits.enumerated().compactMap { index, limit in
            guard let value = limit.0 else { return nil }
            return HUDChartRule(id: index, value: value, label: "\(limit.1) \(plain(value))", severity: limit.2)
        }
    }

    private func plain(_ value: Double) -> String {
        value.formatted(.number.grouping(.never).precision(.fractionLength(0...1)))
    }

    private func points(_ t: Trip, _ key: MetricKey) -> [HUDChartPoint] {
        HUDChartPoint.segmented(t.rows.compactMap { row in row.values[key].map { (date: row.date, value: $0) } })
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
