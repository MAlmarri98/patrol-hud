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

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("FUEL ECONOMY").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text("approx.")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(palette.accent.opacity(0.2)))
                Spacer()
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(valueText(display)).font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(unitText(display)).font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Trip avg " + (model.fuel.tripAverage.map { String(format: "%.1f L/100", $0) } ?? "--"))
                    if let target { Text(String(format: "Target %.1f L/100", target)).foregroundStyle(.secondary) }
                }
                .font(.caption).monospacedDigit()
            }
            if points.count >= 2 {
                Chart {
                    ForEach(points) { p in
                        LineMark(x: .value("Time", p.date), y: .value("L/100 km", min(p.litersPer100, 40)))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(palette.accent)
                    }
                    if let target {
                        RuleMark(y: .value("Target", target))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .foregroundStyle(.secondary)
                    }
                }
                .chartYScale(domain: 0...40)
                .chartYAxisLabel("L/100 km")
                .frame(height: 120)
            } else {
                Text("Drive to build the graph")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
        }
        .hudCard()
        .accessibilityElement(children: .combine)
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
