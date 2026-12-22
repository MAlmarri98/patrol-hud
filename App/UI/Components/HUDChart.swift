// HUDChart.swift. Ridge-styled time chart: one accent line, labelled threshold rules, gaps kept as gaps.
import SwiftUI
import Charts

/// One recorded value. Points with the same `segment` are joined by the line.
struct HUDChartPoint: Identifiable, Equatable, Sendable {
    var id: Int
    var date: Date
    var value: Double
    var segment: Int = 0

    /// Starts a new segment wherever samples are missing, so the line never bridges a gap.
    static func segmented(_ samples: [(date: Date, value: Double)]) -> [HUDChartPoint] {
        let clean = samples.filter { $0.value.isFinite }
        let steps = zip(clean.dropFirst(), clean).map { $0.date.timeIntervalSince($1.date) }.sorted()
        let median = steps.isEmpty ? 0 : steps[steps.count / 2]
        let limit = max(15, median * 4)
        var out: [HUDChartPoint] = []
        out.reserveCapacity(clean.count)
        var segment = 0
        for (index, sample) in clean.enumerated() {
            if let last = out.last, sample.date.timeIntervalSince(last.date) > limit { segment += 1 }
            out.append(HUDChartPoint(id: index, date: sample.date, value: sample.value, segment: segment))
        }
        return out
    }

    /// Keeps the lowest and highest point of each bucket, so peaks survive on long trips.
    static func decimated(_ points: [HUDChartPoint], limit: Int = 800) -> [HUDChartPoint] {
        guard points.count > limit, limit >= 4 else { return points }
        let bucket = max(points.count * 2 / limit, 2)
        var out: [HUDChartPoint] = []
        var start = 0
        while start < points.count {
            let segment = points[start].segment
            var end = start
            var low = points[start]
            var high = points[start]
            while end < points.count, end - start < bucket, points[end].segment == segment {
                if points[end].value < low.value { low = points[end] }
                if points[end].value > high.value { high = points[end] }
                end += 1
            }
            if low.id == high.id {
                out.append(low)
            } else {
                out.append(low.id < high.id ? low : high)
                out.append(low.id < high.id ? high : low)
            }
            start = end
        }
        return out
    }
}

/// Horizontal threshold line. The label says what it is, so colour is never the only signal.
struct HUDChartRule: Identifiable, Equatable, Sendable {
    var id: Int
    var value: Double
    var label: String
    var severity: HUDSeverity
}

struct HUDTimeChart: View {
    var title: String
    var unit: String
    var decimals: Int = 0
    var points: [HUDChartPoint]
    var rules: [HUDChartRule] = []
    @Environment(\.hudPalette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                HUDLabel(title)
                Spacer(minLength: 8)
                Text(unit).font(HUDTheme.labelFont).foregroundStyle(palette.textSecondary)
            }
            if let low = points.map(\.value).min(), let high = points.map(\.value).max() {
                plot(low: low, high: high)
                footer(low: low, high: high)
            } else {
                Text("No data recorded")
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .hudCard()
    }

    // MARK: Plot

    private func plot(low: Double, high: Double) -> some View {
        let scale = yDomain(low: low, high: high)
        let shown = HUDChartPoint.decimated(points)
        return Chart {
            if !palette.isHighContrast { area(shown, floor: scale.lowerBound) }
            line(shown)
            singles(shown)
            thresholds
        }
        .chartLegend(.hidden)
        .chartYScale(domain: scale)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisValueLabel(format: .dateTime.hour().minute())
                    .font(HUDTheme.axisFont)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(palette.hairline)
                AxisValueLabel()
                    .font(HUDTheme.axisFont)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .frame(height: 140)
        .accessibilityLabel("\(title) chart")
        .accessibilityValue("Minimum \(text(low)), maximum \(text(high)) \(unit)")
    }

    @ChartContentBuilder
    private func area(_ shown: [HUDChartPoint], floor: Double) -> some ChartContent {
        ForEach(shown) { point in
            AreaMark(x: .value("Time", point.date),
                     yStart: .value("Floor", floor),
                     yEnd: .value(title, point.value),
                     series: .value("Segment", point.segment))
                .interpolationMethod(.linear)
                .foregroundStyle(LinearGradient(colors: [palette.accent.opacity(0.16), palette.accent.opacity(0)],
                                                startPoint: .top, endPoint: .bottom))
        }
    }

    @ChartContentBuilder
    private func line(_ shown: [HUDChartPoint]) -> some ChartContent {
        ForEach(shown) { point in
            LineMark(x: .value("Time", point.date),
                     y: .value(title, point.value),
                     series: .value("Segment", point.segment))
                .interpolationMethod(.linear)
                .lineStyle(StrokeStyle(lineWidth: palette.isHighContrast ? 3 : 2, lineCap: .round, lineJoin: .round))
                .foregroundStyle(palette.accent)
        }
    }

    /// A segment with a single sample has no line, so it gets a dot.
    @ChartContentBuilder
    private func singles(_ shown: [HUDChartPoint]) -> some ChartContent {
        let counts = Dictionary(grouping: shown, by: \.segment).mapValues(\.count)
        ForEach(shown.filter { counts[$0.segment] == 1 }) { point in
            PointMark(x: .value("Time", point.date), y: .value(title, point.value))
                .symbolSize(24)
                .foregroundStyle(palette.accent)
        }
    }

    @ChartContentBuilder
    private var thresholds: some ChartContent {
        ForEach(rules) { rule in
            RuleMark(y: .value("Threshold", rule.value))
                .lineStyle(StrokeStyle(lineWidth: palette.isHighContrast ? 2 : 1))
                .foregroundStyle(rule.severity.color(palette))
                .annotation(position: .top, alignment: rule.id.isMultiple(of: 2) ? .leading : .trailing, spacing: 2) {
                    Text(rule.label)
                        .font(HUDTheme.axisFont)
                        .foregroundStyle(palette.textSecondary)
                }
        }
    }

    // MARK: Text and scale

    private func footer(low: Double, high: Double) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { extremes(low: low, high: high) }
            VStack(alignment: .leading, spacing: 2) { extremes(low: low, high: high) }
        }
        .font(HUDTheme.labelFont)
        .monospacedDigit()
        .foregroundStyle(palette.textSecondary)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func extremes(low: Double, high: Double) -> some View {
        Text("Min \(text(low)) \(unit)")
        Text("Max \(text(high)) \(unit)")
    }

    private func text(_ value: Double) -> String { String(format: "%.\(decimals)f", value) }

    /// Data and thresholds always fit, with room above the top rule for its label.
    private func yDomain(low: Double, high: Double) -> ClosedRange<Double> {
        let limits = rules.map(\.value)
        let bottom = min(low, limits.min() ?? low)
        let top = max(high, limits.max() ?? high)
        let span = max(top - bottom, decimals > 0 ? 1 : 10)
        var lower = bottom - span * 0.05
        if bottom >= 0 { lower = max(lower, 0) }
        let upper = max(top + span * (limits.isEmpty ? 0.05 : 0.14), lower + span)
        return lower...upper
    }
}
