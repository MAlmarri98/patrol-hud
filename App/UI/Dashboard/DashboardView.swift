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
    @State private var mutedUntil: Date?
    @State private var visible = false
    @State private var heroDidLongPress = false

    var body: some View {
        let settings = model.settings
        let layout = settings.layout
        let snap = model.snapshot

        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            let margin = landscape ? HUDTheme.marginLandscape : HUDTheme.marginPortrait
            let contentWidth = max(geo.size.width - margin * 2, 1)
            ZStack {
                palette.bg.ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onLongPressGesture(minimumDuration: 0.6) { openPicker() }
                VStack(spacing: HUDTheme.gap) {
                    // Pinned above the scroll area.
                    VStack(spacing: 6) {
                        statusRow
                        alertBanner(snap)
                    }
                    .padding(.horizontal, margin)
                    ScrollView(.vertical) {
                        Group {
                            if landscape && geo.size.width >= 640 {
                                landscapeBody(layout: layout, size: geo.size, contentWidth: contentWidth)
                            } else {
                                portraitBody(layout: layout, size: geo.size, contentWidth: contentWidth)
                            }
                        }
                        .padding(.horizontal, margin)
                        .padding(.top, 4)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(.hidden)
                    // System TabView provides the bottom safe area for its bar; add a small gap after the last row.
                    .contentMargins(.bottom, 16, for: .scrollContent)
                    .accessibilityLabel("Dashboard gauges")
                }
                .padding(.top, 8)
            }
        }
        .startupSweep()
        .sheet(item: $detail) { GaugeDetailSheet(key: $0.key) }
        .sheet(isPresented: pickerBinding) {
            GaugePickerSheet()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .onAppear { visible = true; applyKeepAwake() }
        .onDisappear { visible = false; UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: model.sessionState) { applyKeepAwake() }
        .onChange(of: model.settings.keepAwake) { applyKeepAwake() }
        .onChange(of: scenePhase) { applyKeepAwake() }
    }

    // MARK: Layouts

    private func portraitBody(layout: GaugeLayout, size: CGSize, contentWidth: CGFloat) -> some View {
        let regular = size.width >= 400
        // Hero: min(width - 32, height * 0.46), clamped 260...420, never wider than the content.
        let hero = min(max(min(size.width - 32, size.height * 0.46), 260), 420, contentWidth)
        return VStack(spacing: HUDTheme.gap) {
            RPMArcGauge(maxSpeedFont: 88, onSelect: heroSelect)
                .frame(width: hero, height: hero)
                .simultaneousGesture(LongPressGesture(minimumDuration: 0.6).onEnded { _ in heroLongPressed() })
            HStack(spacing: HUDTheme.gap) {
                SideGauge(key: layout.left, style: .card, sweepDelay: 0.15, regular: regular,
                          onSelect: select, onLongPress: openPicker)
                SideGauge(key: layout.right, style: .card, sweepDelay: 0.15, regular: regular,
                          onSelect: select, onLongPress: openPicker)
            }
            SecondaryStrip(keys: Array(layout.strip.prefix(6)), columns: 3, regular: regular,
                           onSelect: select, onLongPress: openPicker)
        }
        .frame(maxWidth: .infinity)
    }

    private func landscapeBody(layout: GaugeLayout, size: CGSize, contentWidth: CGFloat) -> some View {
        let hero = max(size.height * 0.80, 220)
        let wide = size.width >= 800
        let flankWidth = max(contentWidth * 0.22, 150)
        let strip = Array(layout.strip.prefix(6))
        return VStack(spacing: HUDTheme.gap) {
            HStack(alignment: .top, spacing: HUDTheme.gap) {
                SideGauge(key: layout.left, style: .card, sweepDelay: 0.15,
                          onSelect: select, onLongPress: openPicker)
                    .frame(width: flankWidth)
                RPMArcGauge(maxSpeedFont: 104, onSelect: heroSelect)
                    .frame(width: hero, height: hero)
                    .frame(maxWidth: .infinity)
                    .simultaneousGesture(LongPressGesture(minimumDuration: 0.6).onEnded { _ in heroLongPressed() })
                VStack(spacing: HUDTheme.gap) {
                    SideGauge(key: layout.right, style: .card, sweepDelay: 0.15,
                              onSelect: select, onLongPress: openPicker)
                    if wide {
                        SecondaryStrip(keys: strip, columns: 2, onSelect: select, onLongPress: openPicker)
                    }
                }
                .frame(width: wide ? max(flankWidth, contentWidth * 0.26) : flankWidth)
            }
            if !wide {
                SecondaryStrip(keys: strip, columns: 3, onSelect: select, onLongPress: openPicker)
            }
        }
    }

    // MARK: Chrome

    private var pickerBinding: Binding<Bool> {
        Binding(get: { model.isGaugePickerPresented }, set: { model.isGaugePickerPresented = $0 })
    }

    private func openPicker() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        model.isGaugePickerPresented = true
    }

    private var statusRow: some View {
        HStack(spacing: 8) {
            ConnectionBanner(state: model.sessionState, isDemo: isDemo)
            Spacer(minLength: 0)
            Button {
                openPicker()
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(model.isGaugePickerPresented ? palette.accent : palette.textSecondary)
                    .frame(width: HUDTheme.minTouch, height: HUDTheme.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Customise gauges")
            .accessibilityHint("Choose which gauges appear on the dashboard")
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

    /// Hero tap that ignores the tap released after a completed long press.
    private func heroSelect(_ key: MetricKey) {
        if heroDidLongPress { heroDidLongPress = false; return }
        select(key)
    }

    private func heroLongPressed() {
        heroDidLongPress = true
        openPicker()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { heroDidLongPress = false }
    }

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
