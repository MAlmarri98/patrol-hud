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

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("FUEL RANGE").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text("approx.")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(palette.accent.opacity(0.2)))
                Spacer()
                Button("Refuel") { showRefuel = true }
                    .buttonStyle(.bordered)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(range.map { String(format: "\u{2248} %.0f", $0) } ?? "--")
                    .font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                Text("km left").font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text((tank.remainingLiters.map { String(format: "\u{2248} %.0f L", $0) } ?? "-- L") + " left")
                    Text((tank.kmSinceRefuel.map { String(format: "%.0f km", $0) } ?? "-- km") + " since refuel")
                        .foregroundStyle(.secondary)
                }
                .font(.caption).monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            Text(tank.lastRefuel == nil
                 ? "Tap Refuel at your next fill-up to start counting."
                 : "Driving while the app is not connected is not counted. Entering the odometer when you refuel corrects the distance for the next calibration, not the liters left.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .hudCard()
        .sheet(isPresented: $showRefuel) { RefuelSheet() }
    }
}

struct RefuelSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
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
                }
            }
            .navigationTitle("Refuel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let l = Self.number(liters) else { return }
                        model.refuel(liters: l, full: full, odometerKm: Self.number(odometer))
                        dismiss()
                    }
                    .disabled(Self.number(liters) == nil)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// Positive number typed with a dot, a comma or the locale's digits.
    private static func number(_ text: String) -> Double? {
        let t = text.trimmingCharacters(in: .whitespaces)
        let v = Double(t.replacingOccurrences(of: ",", with: ".")) ?? NumberFormatter().number(from: t)?.doubleValue
        return v.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }
}
