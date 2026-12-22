// FaultCodesView.swift (WP5). Stored (03) and pending (07) codes; clearing needs engine off + explicit confirmation.
import SwiftUI
import PIDDecoding
import ELM327
import VehicleState

struct FaultCodesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette

    private enum Tab: String, CaseIterable, Identifiable {
        case stored = "Stored", pending = "Pending"
        var id: String { rawValue }
    }

    @State private var tab: Tab = .stored
    @State private var codes: [DTC] = []
    @State private var hasRead = false
    @State private var isReading = false
    @State private var errorText: String?
    @State private var showConfirm = false
    @State private var engineOffConfirmed = false
    @State private var clearResult: String?

    private var engineRunning: Bool { model.snapshot.engine == .running }
    private var engineOff: Bool { model.snapshot.engine == .off }
    /// Consult II mode is read-only: no service 03/07/04 is ever sent, so Read/Clear are disabled.
    private var consultMode: Bool { model.settings.usesConsultSession }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Type", selection: $tab) {
                        ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                }
                if consultMode {
                    Section {
                        Label("Not available in Consult II mode yet", systemImage: "info.circle")
                            .foregroundStyle(palette.textSecondary)
                            .listRowBackground(palette.surface)
                    }
                }
                if let errorText {
                    Section {
                        Label {
                            VStack(alignment: .leading) {
                                Text("Could not read codes").font(.headline).foregroundStyle(palette.textPrimary)
                                Text(errorText).font(.footnote).foregroundStyle(palette.textSecondary)
                            }
                        } icon: {
                            Image(systemName: HUDSeverity.warning.symbol ?? "exclamationmark.triangle.fill")
                                .foregroundStyle(palette.warn)
                        }
                        .listRowBackground(palette.surface)
                    }
                }
                let shown = codes.filter { $0.kind == (tab == .stored ? .stored : .pending) }
                if hasRead && errorText == nil {
                    Section {
                        summary(count: shown.count, other: codes.count - shown.count)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                } else if !hasRead && errorText == nil && !consultMode {
                    Section {
                        Text("Tap Read codes to ask the ECU. Connect or start Demo first.")
                            .foregroundStyle(palette.textSecondary)
                            .listRowBackground(Color.clear)
                    }
                }
                if !shown.isEmpty {
                    Section {
                        ForEach(shown, id: \.code) { dtc in
                            codeRow(dtc)
                                .listRowBackground(palette.surface)
                                .listRowSeparatorTint(palette.hairline)
                        }
                    }
                }
                Section {
                    Button { Task { await read() } } label: {
                        HStack { Label("Read codes", systemImage: "arrow.clockwise"); Spacer(); if isReading { ProgressView() } }
                    }
                    .disabled(isReading || consultMode)
                    .listRowBackground(palette.surface)
                    Button(role: .destructive) {
                        engineOffConfirmed = false
                        showConfirm = true
                    } label: { Label("Clear codes", systemImage: "trash") }
                    .disabled(!engineOff || isReading || consultMode)
                    .listRowBackground(palette.surface)
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if engineRunning {
                            Label {
                                Text("Turn the engine off (ignition on) to clear codes.").foregroundStyle(palette.textPrimary)
                            } icon: {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(palette.warn)
                            }
                        } else if !engineOff {
                            Text("Engine state unknown. Clearing is available once the app sees the engine off with the ignition on.")
                        }
                        if let clearResult { Text(clearResult) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.bg)
            .navigationTitle("Fault codes")
            .refreshable { if !consultMode { await read() } }
            .sheet(isPresented: $showConfirm) { confirmSheet }
        }
    }

    private func summary(count: Int, other: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: count == 0 ? "checkmark.circle" : "exclamationmark.triangle.fill")
                .font(.title)
                .foregroundStyle(count == 0 ? palette.accent : palette.warn)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(summaryTitle(count: count))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                Text(summaryDetail(count: count, other: other))
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .hudCard()
        .accessibilityElement(children: .combine)
    }

    private func summaryTitle(count: Int) -> String {
        if count == 0 { return tab == .stored ? "No codes stored" : "No pending codes" }
        return count == 1 ? "1 fault" : "\(count) faults"
    }

    /// Points to the other tab when it has codes, so an empty tab never reads as "all clear".
    private func summaryDetail(count: Int, other: Int) -> String {
        if other > 0 { return tab == .stored ? "Pending codes: \(other)" : "Stored codes: \(other)" }
        return count == 0 ? "No faults" : tab == .stored ? "Stored in the ECU" : "Not confirmed yet"
    }

    private func codeRow(_ dtc: DTC) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(dtc.code)
                    .font(.system(.title3, design: .monospaced, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                Text("Description not available")
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if tab == .stored { HUDTag("Stored", kind: .warn) } else { HUDTag("Pending", kind: .neutral) }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var confirmSheet: some View {
        let canClear = engineOffConfirmed && engineOff
        return NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Clear fault codes?").font(.title2.bold()).foregroundStyle(palette.textPrimary)
                        Text("This erases stored codes and freeze-frame data. Readiness monitors reset. This cannot be undone.")
                            .foregroundStyle(palette.textSecondary)
                        Toggle("Engine is off", isOn: $engineOffConfirmed)
                            .frame(minHeight: HUDTheme.minTouch)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
                Button(role: .destructive) {
                    showConfirm = false
                    Task { await clear() }
                } label: {
                    Text("Clear codes")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(canClear ? Color.white : palette.stale)
                        .frame(maxWidth: .infinity, minHeight: HUDTheme.minTouch)
                }
                .buttonStyle(.borderedProminent).tint(palette.critFill)
                .disabled(!canClear)
                Button("Cancel", role: .cancel) { showConfirm = false }
                    .frame(maxWidth: .infinity, minHeight: HUDTheme.minTouch)
            }
            .padding(HUDTheme.marginPortrait)
            .background(palette.bg)
        }
        .presentationDetents([.medium, .large])
    }

    private func read() async {
        guard !consultMode else { return }
        isReading = true
        defer { isReading = false }
        do {
            codes = try await model.readDTCs()
            hasRead = true
            errorText = nil
        } catch SessionError.notReady {
            errorText = "Not connected. Connect an adapter or start Demo, then try again."
        } catch {
            errorText = "\(error)"
        }
    }

    private func clear() async {
        guard !consultMode else { return }
        do {
            try await model.clearDTCs(confirmed: true)
            clearResult = "Codes cleared."
            await read()
        } catch {
            switch error {
            case .engineRunning: clearResult = "Engine is running. Codes were not cleared."
            case .engineStateUnknown: clearResult = "Engine state unknown. Codes were not cleared."
            case .notConfirmed: clearResult = "Not confirmed. Codes were not cleared."
            case .failed(let why): clearResult = "Clearing failed: \(why)"
            }
        }
    }
}
