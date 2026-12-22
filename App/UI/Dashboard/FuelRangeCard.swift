// FuelRangeCard.swift. Approximate range, liters left and km since the last refuel, plus the refuel sheet.
// The level is counted from the refuels the user enters (see FuelTank.swift), never read from the car.
import SwiftUI
import PIDDecoding
import VehicleState

struct FuelRangeCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @State private var showRefuel = false

    var body: some View {
        let tank = model.fuelTank
        let range = tank.rangeKm(litersPer100: model.settings.fuelTargetLitersPer100)
        let level = tankLevel(tank)
        let isLow = level.map { $0 < Self.lowLevel } ?? false

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                HUDLabel("Fuel range")
                HUDTag("approx.", kind: .reference)
                Spacer(minLength: 0)
                refuelButton
            }
            VStack(alignment: .leading, spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        rangeValue(range, isLow: isLow)
                        Spacer(minLength: 0)
                        if isLow { lowMark }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        rangeValue(range, isLow: isLow)
                        if isLow { lowMark }
                    }
                }
                levelBar(level, isLow: isLow)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 24) { stats(tank) }
                    VStack(alignment: .leading, spacing: 8) { stats(tank) }
                }
            }
            .accessibilityElement(children: .combine)
            Text(tank.lastRefuel == nil
                 ? "Tap Refuel at your next fill-up to start counting."
                 : "Driving while the app is not connected is not counted. Entering the odometer when you refuel corrects the distance for the next calibration, not the liters left.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .hudCard(severity: isLow ? .warning : .normal)
        .sheet(isPresented: $showRefuel) { RefuelSheet() }
    }

    /// Below this share of the tank the bar turns amber and says "Low".
    private static let lowLevel = 0.15

    /// Liters left as a share of the tank capacity; nil until the first refuel is entered.
    private func tankLevel(_ tank: FuelTank) -> Double? {
        let capacity = model.settings.fuelTankCapacityLiters
        guard capacity > 0, let left = tank.remainingLiters else { return nil }
        return min(max(left / capacity, 0), 1)
    }

    private var refuelButton: some View {
        Button { showRefuel = true } label: {
            Text("Refuel")
                .font(.system(.subheadline, weight: .semibold))
                .foregroundStyle(palette.accent)
                .lineLimit(1)
                .padding(.horizontal, 18)
                .frame(minHeight: HUDTheme.minTouch)
                .modifier(DashboardCapsule(isInteractive: true))
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func rangeValue(_ range: Double?, isLow: Bool) -> some View {
        HUDValueText(range.map { String(format: "\u{2248} %.0f", $0) } ?? "--", unit: "km left",
                     size: HUDTheme.cardValueSize, severity: isLow ? .warning : .normal, isStale: range == nil)
    }

    private var lowMark: some View {
        HStack(spacing: 4) {
            Image(systemName: "fuelpump.fill").accessibilityHidden(true)
            Text("Low")
        }
        .font(.system(.subheadline, weight: .semibold))
        .foregroundStyle(palette.warn)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Low fuel")
    }

    private func levelBar(_ level: Double?, isLow: Bool) -> some View {
        HStack(spacing: 8) {
            Text("E")
            HUDLinearScale(fraction: level, height: 10, tint: isLow ? palette.warn : nil)
                .overlay { QuarterNotches() }
            Text("F")
        }
        .font(HUDTheme.labelFont)
        .foregroundStyle(palette.textSecondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(level.map { String(format: "Tank about %.0f percent full", $0 * 100) } ?? "Tank level not set")
    }

    @ViewBuilder
    private func stats(_ tank: FuelTank) -> some View {
        HUDStat(label: "Left in tank", value: tank.remainingLiters.map { String(format: "\u{2248} %.0f", $0) } ?? "--",
                unit: "L")
        HUDStat(label: "Since refuel", value: tank.kmSinceRefuel.map { String(format: "%.0f", $0) } ?? "--",
                unit: "km")
    }
}

/// Marks at 1/4, 1/2 and 3/4 of the level bar.
private struct QuarterNotches: View {
    @Environment(\.hudPalette) private var palette

    var body: some View {
        let color = palette.textSecondary
        Canvas { ctx, size in
            for position in [0.25, 0.5, 0.75] {
                let x = size.width * CGFloat(position) - 0.5
                ctx.fill(Path(CGRect(x: x, y: size.height - 6, width: 1, height: 4)), with: .color(color))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct RefuelSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.hudPalette) private var palette
    @State private var liters = "125"
    @State private var full = true
    @State private var odometer = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Liters added") {
                        TextField("125", text: $liters)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                    Toggle("Filled to full", isOn: $full)
                    LabeledContent("Odometer (km)") {
                        TextField("Optional", text: $odometer)
                            .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                } footer: {
                    Text("Full sets the level to your tank capacity. Otherwise the liters are added to what is left.")
                        .foregroundStyle(palette.textSecondary)
                }
                .listRowBackground(palette.surface)
            }
            .scrollContentBackground(.hidden)
            .background(palette.bg)
            .navigationTitle("Refuel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    let isValid = Self.number(liters) != nil
                    Button {
                        guard let l = Self.number(liters) else { return }
                        model.refuel(liters: l, full: full, odometerKm: Self.number(odometer))
                        dismiss()
                    } label: {
                        Text("Save")
                            .fontWeight(.semibold)
                            .foregroundStyle(isValid ? palette.onAccent : palette.textSecondary)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(!isValid)
                }
            }
        }
        .tint(palette.accent)
        .presentationDetents([.medium, .large])
    }

    /// Positive number typed with a dot, a comma or the locale's digits.
    private static func number(_ text: String) -> Double? {
        let t = text.trimmingCharacters(in: .whitespaces)
        let v = Double(t.replacingOccurrences(of: ",", with: ".")) ?? NumberFormatter().number(from: t)?.doubleValue
        return v.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }
}
