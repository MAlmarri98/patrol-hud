// DashboardView.swift (WP5). Portrait + landscape layouts, TimelineView(.animation) for 60 fps.
import SwiftUI
import UIKit
import PIDDecoding
import ELM327
import VehicleState

struct DashboardView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @Environment(\.scenePhase) private var scenePhase

    @State private var detail: DetailTarget?
    @State private var showEditor = false
    @State private var mutedUntil: Date?
    @State private var visible = false

    var body: some View {
        let settings = model.settings
        let layout = settings.layout
        let snap = model.snapshot

        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            ZStack {
                palette.bg.ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onLongPressGesture(minimumDuration: 0.6) { showEditor = true }
                Group {
                    if landscape {
                        landscapeBody(layout: layout, snap: snap, size: geo.size)
                    } else {
                        portraitBody(layout: layout, snap: snap)
                    }
                }
                .padding(.horizontal, landscape ? HUDTheme.marginLandscape : HUDTheme.marginPortrait)
                .padding(.vertical, 8)
            }
        }
        .startupSweep()
        .sheet(item: $detail) { GaugeDetailSheet(key: $0.key) }
        .sheet(isPresented: $showEditor) {
            NavigationStack { GaugeLayoutEditor() }
        }
        .onAppear { visible = true; applyKeepAwake() }
        .onDisappear { visible = false; UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: model.sessionState) { applyKeepAwake() }
        .onChange(of: model.settings.keepAwake) { applyKeepAwake() }
        .onChange(of: scenePhase) { applyKeepAwake() }
    }

    // MARK: Layouts

    private func portraitBody(layout: GaugeLayout, snap: VehicleSnapshot) -> some View {
        VStack(spacing: HUDTheme.gap) {
            statusRow
            alertBanner(snap)
            RPMArcGauge(maxSpeedFont: 88, onSelect: select)
                .frame(maxWidth: .infinity)
                .layoutPriority(1)
            HStack(spacing: HUDTheme.gap) {
                SideGauge(key: layout.left, style: .mini, sweepDelay: 0.15, onSelect: select).hudCard(padding: 8)
                SideGauge(key: layout.right, style: .mini, sweepDelay: 0.15, onSelect: select).hudCard(padding: 8)
            }
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.6).onEnded { _ in showEditor = true })
            SecondaryStrip(keys: Array(layout.strip.prefix(6)), columns: 3, onSelect: select)
                .simultaneousGesture(LongPressGesture(minimumDuration: 0.6).onEnded { _ in showEditor = true })
        }
    }

    private func landscapeBody(layout: GaugeLayout, snap: VehicleSnapshot, size: CGSize) -> some View {
        VStack(spacing: 6) {
            statusRow
            alertBanner(snap)
            HStack(spacing: HUDTheme.gap) {
                VStack(spacing: HUDTheme.gap) {
                    SideGauge(key: layout.left, style: .mini, sweepDelay: 0.15, onSelect: select).hudCard(padding: 8)
                    SideGauge(key: layout.right, style: .mini, sweepDelay: 0.15, onSelect: select).hudCard(padding: 8)
                }
                .frame(width: size.width * 0.22)
                RPMArcGauge(maxSpeedFont: 104, onSelect: select)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                SecondaryStrip(keys: Array(layout.strip.prefix(6)), columns: 2, onSelect: select)
                    .frame(width: size.width * 0.26)
            }
        }
    }

    // MARK: Chrome

    private var statusRow: some View {
        HStack(spacing: 8) {
            ConnectionBanner(state: model.sessionState, isDemo: isDemo)
            Spacer(minLength: 0)
            Button(isActive ? "Stop" : "Start") {
                if isActive { model.stopSession() } else { model.startSession() }
            }
            .buttonStyle(.bordered)
            .tint(isActive ? palette.textSecondary : palette.accent)
            .frame(minHeight: HUDTheme.minTouch)
        }
    }

    @ViewBuilder
    private func alertBanner(_ snap: VehicleSnapshot) -> some View {
        if let top = snap.alerts.max(by: { $0.level < $1.level }), top.level != .none,
           mutedUntil.map({ $0 < .now }) ?? true {
            AlertBanner(alert: top, info: MetricInfo.info(for: top.metric, settings: model.settings)) {
                mutedUntil = Date.now.addingTimeInterval(60)
                Task {
                    try? await Task.sleep(for: .seconds(61))
                    mutedUntil = nil
                }
            }
        }
    }

    private func select(_ key: MetricKey) { detail = DetailTarget(key: key) }

    // MARK: State helpers

    private var isDemo: Bool {
        if case .demo = model.settings.transport { return true }
        return false
    }

    private var isActive: Bool {
        switch model.sessionState {
        case .idle, .unavailable: false
        default: true
        }
    }

    private func applyKeepAwake() {
        let polling = isActive && (isDemo || { if case .polling = model.sessionState { return true } else { return false } }())
        UIApplication.shared.isIdleTimerDisabled =
            visible && scenePhase == .active && model.settings.keepAwake && polling
    }
}
