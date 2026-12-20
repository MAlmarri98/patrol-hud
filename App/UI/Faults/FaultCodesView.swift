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
                                Text("Could not read codes").font(.headline)
                                Text(errorText).font(.footnote)
                            }
                        } icon: { Image(systemName: HUDSeverity.warning.symbol ?? "exclamationmark.triangle.fill") }
                        .foregroundStyle(palette.warn)
                        .listRowBackground(palette.surface)
                    }
                }
                let shown = codes.filter { $0.kind == (tab == .stored ? .stored : .pending) }
                if hasRead && shown.isEmpty && errorText == nil {
                    Section {
                        VStack(spacing: 8) {
                            Image(systemName: "checkmark.circle").font(.system(size: 40)).foregroundStyle(palette.accent)
                            Text(tab == .stored ? "No codes stored" : "No pending codes")
                                .foregroundStyle(palette.textPrimary)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 24)
                        .listRowBackground(Color.clear)
                    }
                } else if !hasRead && errorText == nil && !consultMode {
                    Section {
                        Text("Tap Read Codes to ask the ECU. Connect or start Demo first.")
                            .foregroundStyle(palette.textSecondary)
                            .listRowBackground(Color.clear)
                    }
                }
                if !shown.isEmpty {
                    Section {
                        ForEach(shown, id: \.code) { dtc in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(dtc.code).font(HUDTheme.numeral(size: 20)).foregroundStyle(palette.textPrimary)
                                Text("Description not available").font(.footnote)
                                    .foregroundStyle(palette.textSecondary)
                            }
                            .accessibilityElement(children: .combine)
                            .listRowBackground(palette.surface)
                        }
                    }
                }
                Section {
                    Button { Task { await read() } } label: {
                        HStack { Label("Read Codes", systemImage: "arrow.clockwise"); Spacer(); if isReading { ProgressView() } }
                    }
                    .disabled(isReading || consultMode)
                    Button(role: .destructive) {
                        engineOffConfirmed = false
                        showConfirm = true
                    } label: { Label("Clear Codes", systemImage: "trash") }
                    .disabled(!engineOff || isReading || consultMode)
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if engineRunning {
                            Text("Turn the engine off (ignition on) to clear codes.").foregroundStyle(palette.warn)
                        } else if !engineOff {
                            Text("Engine state unknown. Clearing is available once the app sees the engine off with the ignition on.")
                        }
                        if let clearResult { Text(clearResult) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.bg)
            .navigationTitle("Fault Codes")
            .refreshable { if !consultMode { await read() } }
            .sheet(isPresented: $showConfirm) { confirmSheet }
        }
    }

    private var confirmSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Clear fault codes?").font(.title2.bold()).foregroundStyle(palette.textPrimary)
                Text("This erases stored codes and freeze-frame data. Readiness monitors reset. This cannot be undone.")
                    .foregroundStyle(palette.textSecondary)
                Toggle("Engine is off", isOn: $engineOffConfirmed)
                    .frame(minHeight: HUDTheme.minTouch)
                Spacer()
                Button(role: .destructive) {
                    showConfirm = false
                    Task { await clear() }
                } label: { Text("Clear Codes").frame(maxWidth: .infinity, minHeight: HUDTheme.minTouch) }
                .buttonStyle(.borderedProminent).tint(palette.crit)
                .disabled(!engineOffConfirmed || !engineOff)
                Button("Cancel", role: .cancel) { showConfirm = false }
                    .frame(maxWidth: .infinity, minHeight: HUDTheme.minTouch)
            }
            .padding(HUDTheme.marginPortrait)
            .background(palette.bg)
        }
        .presentationDetents([.medium])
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
