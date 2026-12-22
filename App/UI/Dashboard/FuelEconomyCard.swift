// FuelEconomyCard.swift. Approximate fuel economy: instant value, trip average and a rolling line graph with the
// calibration target as a dashed rule. Values come from injector pulse width, scaled to the user's known consumption.
import SwiftUI
import Charts
import PIDDecoding
import ELM327
import VehicleState

struct FuelEconomyCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette

    var body: some View {
        let target = model.settings.fuelTargetLitersPer100
        let display = model.fuel.display()
        let points = model.fuel.history

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                HUDLabel("Fuel economy")
                HUDTag("approx.", kind: .reference)
                Spacer(minLength: 0)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .lastTextBaseline, spacing: 16) {
                    value(display)
                    Spacer(minLength: 0)
                    tripAverage
                }
                VStack(alignment: .leading, spacing: 8) {
                    value(display)
                    tripAverage
                }
            }
            if points.count >= 2 {
                chart(points, target: target)
            } else {
                VStack(spacing: 4) {
                    Text("Drive to build the graph")
                    if let target { Text(targetText(target)) }
                }
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 60)
            }
        }
        .hudCard()
        .accessibilityElement(children: .combine)
    }

    private func value(_ display: FuelEconomy.Display?) -> some View {
        HUDValueText(valueText(display), unit: unitText(display), size: HUDTheme.cardValueSize, isStale: display == nil)
    }

    private var tripAverage: some View {
        HUDStat(label: "Trip avg", value: model.fuel.tripAverage.map { String(format: "%.1f", $0) } ?? "--",
                unit: "L/100 km", isReference: true)
    }

    private func targetText(_ target: Double) -> String { String(format: "Target %.1f L/100 km", target) }

    private func chart(_ points: [FuelTracker.Point], target: Double?) -> some View {
        Chart {
            if !palette.isHighContrast { area(points) }
            line(points)
            if let target { targetRule(target) }
        }
        .chartLegend(.hidden)
        .chartYScale(domain: 0...40)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                AxisValueLabel(format: .dateTime.hour().minute())
                    .font(HUDTheme.axisFont)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .chartYAxis {
            AxisMarks(values: [0.0, 10.0, 20.0, 30.0, 40.0]) { _ in
                AxisGridLine().foregroundStyle(palette.hairline)
                AxisValueLabel()
                    .font(HUDTheme.axisFont)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .chartYAxisLabel {
            Text("L/100 km").font(HUDTheme.axisFont).foregroundStyle(palette.textSecondary)
        }
        .frame(height: 120)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    @ChartContentBuilder
    private func area(_ points: [FuelTracker.Point]) -> some ChartContent {
        ForEach(points) { p in
            AreaMark(x: .value("Time", p.date), y: .value("L/100 km", min(p.litersPer100, 40)))
                .interpolationMethod(.monotone)
                .foregroundStyle(LinearGradient(colors: [palette.accent.opacity(0.16), palette.accent.opacity(0)],
                                                startPoint: .top, endPoint: .bottom))
        }
    }

    @ChartContentBuilder
    private func line(_ points: [FuelTracker.Point]) -> some ChartContent {
        ForEach(points) { p in
            LineMark(x: .value("Time", p.date), y: .value("L/100 km", min(p.litersPer100, 40)))
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: palette.isHighContrast ? 3 : 2, lineCap: .round, lineJoin: .round))
                .foregroundStyle(palette.accent)
        }
    }

    @ChartContentBuilder
    private func targetRule(_ target: Double) -> some ChartContent {
        RuleMark(y: .value("Target", target))
            .lineStyle(StrokeStyle(lineWidth: palette.isHighContrast ? 2 : 1, dash: [4, 4]))
            .foregroundStyle(palette.reference)
            // Below the rule when it is near the top, so the label stays inside the plot.
            .annotation(position: target > 32 ? .bottom : .top, alignment: .leading, spacing: 2) {
                Text(targetText(target))
                    .font(HUDTheme.axisFont)
                    .foregroundStyle(palette.reference)
            }
    }

    private func valueText(_ d: FuelEconomy.Display?) -> String {
        switch d {
        case .litersPer100(let v), .litersPerHour(let v): return String(format: "%.1f", v)
        case nil: return "--"
        }
    }

    private func unitText(_ d: FuelEconomy.Display?) -> String {
        switch d {
        case .litersPer100: return "L/100 km"
        case .litersPerHour: return "L/h"
        case nil: return "L/100 km"
        }
    }
}
