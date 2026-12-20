// DiagnosticsView.swift (WP5). Connection, protocol, performance, supported PIDs, console and custom PIDs.
import SwiftUI
import PIDDecoding
import ELM327
import VehicleState

struct DiagnosticsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @State private var showScan = false

    var body: some View {
        let d = model.diagnostics
        NavigationStack {
            List {
                Section("Connection") {
                    row("State", stateText(model.sessionState))
                    row("Adapter", d.adapterName ?? model.settings.adapter?.name ?? ReadingFormatter.placeholder)
                    row("ELM version", d.elmVersion ?? ReadingFormatter.placeholder)
                    Button { showScan = true } label: { Label("Choose adapter", systemImage: "dot.radiowaves.left.and.right") }
                    HStack {
                        Button("Start") { model.startSession() }
                        Spacer()
                        Button("Stop", role: .destructive) { model.stopSession() }
                    }
                    .buttonStyle(.bordered)
                }
                .listRowBackground(palette.surface)

                Section("Protocol") {
                    row("Active (ATDPN)", d.protocolDescription ?? ReadingFormatter.placeholder)
                    row("Remembered", model.settings.session.rememberedProtocol.map { "\($0)" } ?? ReadingFormatter.placeholder)
                    row("Voltage source", voltageSource(d.voltageSource))
                    if let e = d.lastError { row("Last error", e, tint: palette.warn) }
                    NavigationLink("Init and session log") { LogView() }
                }
                .listRowBackground(palette.surface)

                Section("Performance") {
                    HStack(alignment: .firstTextBaseline) {
                        Text(model.sessionState == .polling || model.settings.transport.isDemo
                             ? String(format: "%.1f", d.totalRateHz) : ReadingFormatter.placeholder)
                            .font(HUDTheme.numeral(size: 34)).foregroundStyle(palette.accent)
                        Text("readings / s").font(HUDTheme.unitFont).foregroundStyle(palette.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                    ForEach(d.rateHz.keys.sorted { label($0) < label($1) }, id: \.self) { k in
                        row(label(k), String(format: "%.2f Hz", d.rateHz[k] ?? 0))
                    }
                    row("Timeouts", "\(d.timeouts)")
                    row("NO DATA", "\(d.noData)")
                }
                .listRowBackground(palette.surface)

                Section {
                    if d.supported.isEmpty {
                        Text("Not read yet. Supported PIDs appear after connecting.")
                            .foregroundStyle(palette.textSecondary)
                    } else {
                        pidChips("01-20", range: 0x01...0x20, d)
                        pidChips("21-40", range: 0x21...0x40, d)
                        pidChips("41-60", range: 0x41...0x60, d)
                    }
                } header: { Text("Supported PIDs (mode 01)") }
                .listRowBackground(palette.surface)

                Section("Tools") {
                    NavigationLink("Raw console") { RawConsoleView() }
                    NavigationLink("Custom PIDs") { CustomPIDListView() }
                    NavigationLink("Nissan Consult II probe") { ConsultProbeView() }
                    NavigationLink("Nissan Consult II live") { ConsultIILiveView() }
                }
                .listRowBackground(palette.surface)
            }
            .scrollContentBackground(.hidden)
            .background(palette.bg)
            .navigationTitle("Diagnostics")
            .sheet(isPresented: $showScan) { NavigationStack { AdapterPickerView() } }
        }
    }

    private func row(_ k: String, _ v: String, tint: Color? = nil) -> some View {
        HStack {
            Text(k).foregroundStyle(palette.textSecondary)
            Spacer()
            Text(v).font(HUDTheme.consoleFont).foregroundStyle(tint ?? palette.textPrimary)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private func stateText(_ s: SessionState) -> String {
        switch s {
        case .idle: "Idle"
        case .connecting: "Connecting"
        case .initializing(let step): "Initialising (\(step))"
        case .negotiating: "Negotiating protocol"
        case .discovering: "Reading supported PIDs"
        case .polling: "Live"
        case .waitingForECU: "Waiting for ECU"
        case .reconnecting(let n, _): "Reconnecting (attempt \(n))"
        case .unavailable(let why): "Unavailable (\(why))"
        }
    }

    private func label(_ k: MetricKey) -> String { MetricInfo.info(for: k, settings: model.settings).name }

    private func voltageSource(_ s: VoltageSource) -> String {
        switch s {
        case .pid0142: "PID 0142"
        case .atrv: "ATRV (adapter pin)"
        case .none: ReadingFormatter.placeholder
        }
    }

    private func pidChips(_ title: String, range: ClosedRange<UInt8>, _ d: Diagnostics) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HUDLabel(title)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(Array(range), id: \.self) { code in
                    let on = d.supported.supports(code)
                    Text(String(format: "%02X", code))
                        .font(HUDTheme.consoleFont)
                        .frame(minWidth: 36, minHeight: 28)
                        .foregroundStyle(on ? palette.accent : palette.stale)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(on ? palette.accent : palette.hairline, lineWidth: 1))
                        .accessibilityLabel("PID \(String(format: "%02X", code)) \(on ? "supported" : "not supported")")
                }
            }
        }
    }
}

private extension TransportChoice {
    var isDemo: Bool { if case .demo = self { true } else { false } }
}

struct LogView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette

    var body: some View {
        List(Array(model.log.enumerated().reversed()), id: \.offset) { _, e in
            VStack(alignment: .leading, spacing: 2) {
                Text("\(e.date.formatted(date: .omitted, time: .standard)) \(e.category.rawValue)")
                    .font(.caption2).foregroundStyle(palette.textSecondary)
                Text(e.message).font(HUDTheme.consoleFont)
                    .foregroundStyle(e.level == .error ? palette.crit : e.level == .warning ? palette.warn : palette.textPrimary)
            }
            .listRowBackground(palette.surface)
        }
        .scrollContentBackground(.hidden)
        .background(palette.bg)
        .navigationTitle("Session log")
        .navigationBarTitleDisplayMode(.inline)
        .overlay { if model.log.isEmpty { Text("No log entries yet").foregroundStyle(palette.textSecondary) } }
    }
}
