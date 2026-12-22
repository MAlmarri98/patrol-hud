// ThresholdsView.swift (WP5). Alert thresholds, labelled "generic defaults, not Nissan specs".
import SwiftUI
import PIDDecoding
import VehicleState

struct ThresholdsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @State private var confirmReset = false
    /// Keeps the units in one column and grows with the text size.
    @ScaledMetric(relativeTo: .body) private var unitWidth: CGFloat = 32

    var body: some View {
        Form {
            Section {
                HUDNote("Generic defaults, not Nissan specs. Check your workshop manual and set values for your vehicle.",
                        systemImage: "info.circle")
            }
            .hudRow()
            ForEach(model.settings.alerts.rules) { rule in
                ruleSection(rule).hudRow()
            }
            Section {
                Stepper("Consecutive samples: \(model.settings.alerts.consecutiveSamples)",
                        value: Binding(get: { model.settings.alerts.consecutiveSamples },
                                       set: { var s = model.settings; s.alerts.consecutiveSamples = $0; model.settings = s }),
                        in: 2...10)
            } footer: {
                HUDListFooter("An alert is raised only after this many readings in a row beyond the limit.")
            }
            .hudRow()
            Section {
                Button(role: .destructive) { confirmReset = true } label: {
                    HUDDestructiveLabel("Reset to generic defaults", systemImage: "arrow.counterclockwise")
                }
            }
            .hudRow()
        }
        .hudList()
        .navigationTitle("Thresholds")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Reset thresholds to generic defaults?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset", role: .destructive) {
                var s = model.settings; s.alerts = .defaults; model.settings = s
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder
    private func ruleSection(_ rule: ThresholdRule) -> some View {
        let info = MetricInfo.info(for: rule.metric, settings: model.settings)
        Section {
            limitRow("Warn above", rule, \.warnAbove, info.unit)
            limitRow("Critical above", rule, \.critAbove, info.unit)
            limitRow("Warn below", rule, \.warnBelow, info.unit)
            limitRow("Critical below", rule, \.critBelow, info.unit)
            Toggle("Only with engine running", isOn: update(rule, \.requiresEngineRunning))
        } header: {
            HUDListHeader(info.name)
        } footer: {
            if rule.isGenericDefault { HUDListFooter("Generic default, not a Nissan specification. Leave a field empty to disable it.") }
            else { HUDListFooter("Leave a field empty to disable it.") }
        }
    }

    private func limitRow(_ title: String, _ rule: ThresholdRule, _ kp: WritableKeyPath<ThresholdRule, Double?>,
                          _ unit: String) -> some View {
        HUDFieldRow(title) {
            HStack(spacing: 8) {
                TextField("Off", text: Binding(
                    get: { rule[keyPath: kp].map { Self.format($0) } ?? "" },
                    set: { text in
                        let v = Double(text.replacingOccurrences(of: ",", with: "."))
                        write(rule.id) { r in
                            r[keyPath: kp] = text.trimmingCharacters(in: .whitespaces).isEmpty ? nil : v ?? r[keyPath: kp]
                            r.isGenericDefault = false
                        }
                    }))
                    .keyboardType(.numbersAndPunctuation)
                    .monospacedDigit()
                    .accessibilityLabel(unit.isEmpty ? title : "\(title), \(unit)")
                Text(unit).font(HUDTheme.unitFont).foregroundStyle(palette.textSecondary)
                    .fixedSize()
                    .frame(minWidth: unitWidth, alignment: .leading)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: HUDTheme.minTouch)
    }

    private func update(_ rule: ThresholdRule, _ kp: WritableKeyPath<ThresholdRule, Bool>) -> Binding<Bool> {
        Binding(get: { rule[keyPath: kp] }, set: { v in write(rule.id) { $0[keyPath: kp] = v } })
    }

    private func write(_ id: UUID, _ change: (inout ThresholdRule) -> Void) {
        var s = model.settings
        guard let i = s.alerts.rules.firstIndex(where: { $0.id == id }) else { return }
        change(&s.alerts.rules[i])
        model.settings = s
    }

    private static func format(_ v: Double) -> String {
        v == v.rounded() ? String(format: "%.0f", v) : String(format: "%.1f", v)
    }
}
