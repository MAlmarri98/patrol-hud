// DiagnosticsView.swift (WP5). Connection, protocol, performance, supported PIDs, console and custom PIDs.
import SwiftUI
import UIKit
import PIDDecoding
import ELM327
import VehicleState

struct DiagnosticsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @State private var showScan = false
    @State private var shown = false
    @ScaledMetric(relativeTo: .footnote) private var chipWidth: CGFloat = 40

    var body: some View {
        let d = model.diagnostics
        NavigationStack {
            List {
                Section {
                    HUDValueRow(title: "State", value: stateText(model.sessionState),
                                symbol: stateIcon(model.sessionState).symbol, tint: stateIcon(model.sessionState).color)
                        .accessibilityElement(children: .combine)
                    row("Adapter", d.adapterName ?? model.settings.adapter?.name ?? ReadingFormatter.placeholder)
                    row("ELM version", d.elmVersion ?? ReadingFormatter.placeholder)
                    Button { showScan = true } label: {
                        HUDRowLabel("Choose adapter", systemImage: "dot.radiowaves.left.and.right")
                    }
                    HUDAdaptiveStack {
                        Button("Start") { model.startSession() }
                            .buttonStyle(HUDPrimaryButtonStyle())
                        Button(role: .destructive) { model.stopSession() } label: {
                            HUDDestructiveLabel("Stop", systemImage: "stop.fill")
                        }
                        .buttonStyle(HUDGlassButtonStyle())
                    }
                } header: { HUDListHeader("Connection") }
                .hudRow()

                Section {
                    row("Active (ATDPN)", d.protocolDescription ?? ReadingFormatter.placeholder)
                    row("Remembered", model.settings.session.rememberedProtocol.map { "\($0)" } ?? ReadingFormatter.placeholder)
                    row("Voltage source", voltageSource(d.voltageSource))
                    if let e = d.lastError { row("Last error", e, symbol: "exclamationmark.triangle.fill", tint: palette.warn) }
                    navRow("Init and session log", "list.bullet.rectangle") { LogView() }
                } header: { HUDListHeader("Protocol") }
                .hudRow()

                Section {
                    HStack(alignment: .firstTextBaseline) {
                        let live = model.sessionState == .polling || model.settings.transport.isDemo
                        Text(live ? String(format: "%.1f", d.totalRateHz) : ReadingFormatter.placeholder)
                            .font(HUDTheme.numeral(size: HUDTheme.cardValueSize))
                            .foregroundStyle(live ? palette.accent : palette.stale)
                        Text("readings / s").font(HUDTheme.unitFont).foregroundStyle(palette.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                    ForEach(d.rateHz.keys.sorted { label($0) < label($1) }, id: \.self) { k in
                        row(label(k), String(format: "%.2f Hz", d.rateHz[k] ?? 0))
                    }
                    row("Timeouts", "\(d.timeouts)")
                    row("NO DATA", "\(d.noData)")
                } header: { HUDListHeader("Performance") }
                .hudRow()

                Section {
                    if d.supported.isEmpty {
                        Text("Not read yet. Supported PIDs appear after connecting.")
                            .foregroundStyle(palette.textSecondary)
                    } else {
                        pidChips("01-20", range: 0x01...0x20, d)
                        pidChips("21-40", range: 0x21...0x40, d)
                        pidChips("41-60", range: 0x41...0x60, d)
                    }
                } header: { HUDListHeader("Supported PIDs (mode 01)") }
                .hudRow()

                SpeedLimitStatusSection()
                    .hudRow()

                Section {
                    let target = model.settings.fuelTargetLitersPer100
                    let method = model.fuel.method
                    row("Method", method == .injector ? "Injector pulse" : method == .maf ? "MAF fallback" : ReadingFormatter.placeholder)
                    row("Km learned", String(format: "%.1f km", model.fuel.totals.injectorKm))
                    row("k (L per injector-ms)", model.fuel.currentK(target: target).map { String(format: "%.3e", $0) } ?? ReadingFormatter.placeholder)
                    row("Calibrated vs raw", String(format: "x%.3f", model.fuel.calibrationVsRaw(target: target)))
                } header: { HUDListHeader("Fuel model") }
                .hudRow()

                Section {
                    navRow("Raw console", "terminal") { RawConsoleView() }
                    navRow("Custom PIDs", "function") { CustomPIDListView() }
                    navRow("Nissan Consult II probe", "magnifyingglass") { ConsultProbeView() }
                    navRow("Nissan Consult II live", "waveform.path.ecg") { ConsultIILiveView() }
                } header: { HUDListHeader("Tools") }
                .hudRow()
            }
            .hudList()
            .navigationTitle("Diagnostics")
            .sheet(isPresented: $showScan) { NavigationStack { AdapterPickerView() } }
        }
        .onAppear { shown = true; applySpeedLimit() }
        .onDisappear { shown = false; applySpeedLimit() }
        .onChange(of: model.sessionState) { applySpeedLimit() }
        .onChange(of: scenePhase) { applySpeedLimit() }
        .onChange(of: model.settings.speedLimitWarningEnabled) { applySpeedLimit() }
        .onChange(of: model.settings.speedLimitToleranceKmh) { applySpeedLimit() }
    }

    /// Keeps the speed limit lookup running while Diagnostics is on screen during a session.
    private func applySpeedLimit() {
        let active: Bool
        switch model.sessionState {
        case .idle, .unavailable: active = false
        default: active = true
        }
        model.speedLimit.setDiagnosticsVisible(
            shown && scenePhase == .active, sessionRunning: active,
            enabled: model.settings.speedLimitWarningEnabled,
            toleranceKmh: model.settings.speedLimitToleranceKmh,
            isDemo: model.settings.transport.isDemo)
    }

    private func row(_ k: String, _ v: String, symbol: String? = nil, tint: Color? = nil) -> some View {
        HUDValueRow(title: k, value: v, isMono: true, symbol: symbol, tint: tint)
            .accessibilityElement(children: .combine)
    }

    private func navRow<D: View>(_ title: String, _ symbol: String,
                                 @ViewBuilder destination: () -> D) -> some View {
        NavigationLink(destination: destination) { HUDRowLabel(title, systemImage: symbol) }
    }

    private func stateIcon(_ s: SessionState) -> (symbol: String, color: Color) {
        switch s {
        case .idle: ("pause.circle", palette.textSecondary)
        case .connecting, .initializing, .negotiating, .discovering: ("ellipsis.circle", palette.textSecondary)
        case .polling: ("checkmark.circle.fill", palette.accent)
        case .waitingForECU: ("clock.fill", palette.warn)
        case .reconnecting: ("arrow.clockwise", palette.warn)
        case .unavailable: ("exclamationmark.triangle.fill", palette.crit)
        }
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
            LazyVGrid(columns: [GridItem(.adaptive(minimum: chipWidth), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(Array(range), id: \.self) { code in
                    let on = d.supported.supports(code)
                    Text(String(format: "%02X", code))
                        .font(HUDTheme.consoleFont.weight(on ? .bold : .regular))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: chipWidth * 0.7)
                        .foregroundStyle(on ? palette.textPrimary : palette.textSecondary)
                        // Supported = filled with an accent edge; not supported = empty.
                        .background(on ? palette.surfaceHi : .clear, in: .rect(cornerRadius: 6, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(on ? palette.accent : palette.hairline, lineWidth: on ? 1.5 : 1)
                        }
                        .accessibilityLabel("PID \(String(format: "%02X", code)) \(on ? "supported" : "not supported")")
                }
            }
        }
    }
}

private extension TransportChoice {
    var isDemo: Bool { if case .demo = self { true } else { false } }
}

/// Live speed-limit status (debugging why no limit shows) with a Copy button.
struct SpeedLimitStatusSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette

    var body: some View {
        let status = model.speedLimit.status
        Section {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let lines = SpeedLimitStatusFormatter.lines(status, now: ctx.date)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        HUDValueRow(title: line.0, value: line.1, isMono: true)
                            .accessibilityElement(children: .combine)
                    }
                }
            }
            Button {
                UIPasteboard.general.string = SpeedLimitStatusFormatter.copyText(status)
            } label: { HUDRowLabel("Copy status", systemImage: "doc.on.doc") }
        } header: { HUDListHeader("Speed limit") }
    }
}

struct LogView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette

    var body: some View {
        List(Array(model.log.enumerated().reversed()), id: \.offset) { _, e in
            VStack(alignment: .leading, spacing: 2) {
                Text("\(e.date.formatted(date: .omitted, time: .standard)) \(e.category.rawValue)")
                    .font(HUDTheme.axisFont).foregroundStyle(palette.textSecondary)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if e.level == .error {
                        Image(systemName: "xmark.octagon.fill").foregroundStyle(palette.crit)
                            .accessibilityLabel("Error")
                    } else if e.level == .warning {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(palette.warn)
                            .accessibilityLabel("Warning")
                    }
                    Text(e.message).foregroundStyle(palette.textPrimary)
                }
                .font(HUDTheme.consoleFont)
            }
            .hudRow()
        }
        .hudList()
        .navigationTitle("Session log")
        .navigationBarTitleDisplayMode(.inline)
        .overlay { if model.log.isEmpty { Text("No log entries yet").foregroundStyle(palette.textSecondary) } }
    }
}
