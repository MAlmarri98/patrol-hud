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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var detail: DetailTarget?
    @State private var mutedUntil: Date?
    @State private var visible = false
    @State private var heroDidLongPress = false
    @State private var speedDriver = SpeedReadoutDriver()
    /// 0 = hero gauge fully visible, 1 = hero scrolled away and the compact header is shown.
    @State private var collapse: Double = 0
    /// Compact header shown (binary, with hysteresis) so it never rests mid-fade.
    @State private var headerShown = false
    /// Lowest scroll offset observed (content top). Nil until the first geometry report.
    @State private var scrollBaseline: Double?
    /// Settled page. Only used while a second page exists.
    @AppStorage("dashboard.lastPage") private var page = DashboardPageID.main
    @State private var pagesMoving = false
    @State private var isEditingPage = false
    /// Snapshot shown by page 1 while page 2 covers it, nil = live.
    @State private var heldMain: VehicleSnapshot?

    var body: some View {
        let settings = model.settings
        let layout = settings.layout
        let snap = model.snapshot

        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            let margin = landscape ? HUDTheme.marginLandscape : HUDTheme.marginPortrait
            let contentWidth = max(geo.size.width - margin * 2, 1)
            let wideLandscape = landscape && geo.size.width >= 640
            let heroSize = wideLandscape ? landscapeHero(geo.size) : portraitHero(geo.size, contentWidth: contentWidth)
            let collapseDistance = HeroCollapse.distance(heroSize: Double(heroSize))
            ZStack {
                palette.bg.ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onLongPressGesture(minimumDuration: 0.6) { customise() }
                VStack(spacing: HUDTheme.gap) {
                    // Pinned above the scroll area.
                    VStack(spacing: 6) {
                        statusRow
                        alertBanner(snap)
                    }
                    .padding(.horizontal, margin)
                    // In the gap below the row, so nothing moves.
                    .overlay(alignment: .bottom) {
                        if model.extraPage != nil {
                            DashboardPageDots(page: isEditingPage ? .constant(.extra) : $page).offset(y: 9)
                        }
                    }
                    if model.extraPage == nil {
                        mainPage(layout: layout, size: geo.size, contentWidth: contentWidth, margin: margin,
                                 wideLandscape: wideLandscape, collapseDistance: collapseDistance)
                    } else {
                        DashboardPager(page: $page, isMoving: $pagesMoving, isEditing: isEditingPage,
                                       width: geo.size.width) {
                            mainPage(layout: layout, size: geo.size, contentWidth: contentWidth, margin: margin,
                                     wideLandscape: wideLandscape, collapseDistance: collapseDistance)
                                .environment(\.heldSnapshot, heldMain)
                        } extra: {
                            WidgetPageView(isEditing: $isEditingPage, isActive: visible && (page == .extra || pagesMoving),
                                           isSettled: visible && page == .extra, size: geo.size, margin: margin,
                                           onSelect: select, onMainPage: showMainPage, onRemovePage: removePage,
                                           onOffRoadClosed: applyKeepAwake)
                        }
                    }
                }
                .padding(.top, 8)
            }
        }
        .startupSweep()
        .sheet(item: $detail) { GaugeDetailSheet(key: $0.key) }
        .sheet(isPresented: pickerBinding) {
            GaugePickerSheet(onOpenPage: openExtraPage)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .onAppear { visible = true; applyKeepAwake(); applySpeedLimit(); holdMainPage(); reportPage() }
        .onDisappear {
            visible = false
            UIApplication.shared.isIdleTimerDisabled = false
            applySpeedLimit()
            isEditingPage = false
            reportPage()
        }
        .onChange(of: shownPage) { holdMainPage(); reportPage() }
        .onChange(of: pagesMoving) { holdMainPage() }
        .onChange(of: model.sessionState) { applyKeepAwake(); applySpeedLimit() }
        .onChange(of: model.settings.keepAwake) { applyKeepAwake() }
        .onChange(of: model.settings.speedLimitWarningEnabled) { applySpeedLimit() }
        .onChange(of: model.settings.speedLimitToleranceKmh) { applySpeedLimit() }
        .onChange(of: scenePhase) { applySpeedLimit() }
        .onChange(of: scenePhase) { applyKeepAwake(); reportPage() }
    }

    /// Page 1: the scrolling gauges with the compact header.
    private func mainPage(layout: GaugeLayout, size: CGSize, contentWidth: CGFloat, margin: CGFloat,
                          wideLandscape: Bool, collapseDistance: Double) -> some View {
        ScrollView(.vertical) {
            Group {
                if wideLandscape {
                    landscapeBody(layout: layout, size: size, contentWidth: contentWidth)
                } else {
                    portraitBody(layout: layout, size: size, contentWidth: contentWidth)
                }
            }
            .padding(.horizontal, margin)
            .padding(.top, 4)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        // System TabView provides the bottom safe area for its bar; add a small gap after the last row.
        .contentMargins(.bottom, 16, for: .scrollContent)
        .onScrollGeometryChange(for: ScrollSample.self) { g in
            // Rounded to whole points so the state only changes when the visual result would.
            ScrollSample(offset: g.contentOffset.y.rounded(),
                         resting: (-g.contentInsets.top).rounded(),
                         overflows: g.contentSize.height > g.visibleRect.height + 1)
        } action: { _, sample in
            // Baseline = lowest offset ever seen (or the resting offset), so a wrong inset report
            // can never make the idle top look scrolled. No overflow means nothing can collapse.
            scrollBaseline = HeroCollapse.baseline(current: scrollBaseline, offset: sample.offset,
                                                   restingOffset: sample.resting)
            let p = sample.overflows
                ? HeroCollapse.progress(offset: sample.offset, baseline: scrollBaseline ?? sample.resting,
                                        distance: collapseDistance)
                : 0
            let q = p < HeroCollapse.snapBelow ? 0 : (p * 200).rounded() / 200
            if q != collapse { collapse = q }
            let shown = HeroCollapse.headerVisible(progress: p, wasVisible: headerShown)
            if shown != headerShown { headerShown = shown }
        }
        .overlay(alignment: .top) {
            CompactHeroHeader(shown: headerShown, speedDriver: speedDriver, onSelect: select)
                .padding(.horizontal, margin)
                .hudAnimation(.header, value: headerShown)
        }
        .accessibilityLabel("Dashboard gauges")
    }

    // MARK: Pages

    private var shownPage: DashboardPageID { model.extraPage == nil ? .main : page }

    /// Keeps page 1 still while it is fully hidden.
    private func holdMainPage() {
        heldMain = shownPage == .extra && !pagesMoving ? model.snapshot : nil
    }

    private func reportPage() {
        model.dashboardVisible(page: shownPage, onScreen: visible && scenePhase != .background)
    }

    private func openExtraPage() {
        model.isGaugePickerPresented = false
        if model.extraPage == nil { model.addExtraPage() }
        page = .extra
    }

    private func showMainPage() {
        isEditingPage = false
        page = .main
    }

    private func removePage() {
        isEditingPage = false
        pagesMoving = false
        page = .main
        model.removeExtraPage()
    }

    /// The customise button and the background hold act on the page on screen.
    private func customise() {
        guard shownPage == .extra else { return openPicker() }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { isEditingPage.toggle() }
    }

    // MARK: Layouts

    private func portraitBody(layout: GaugeLayout, size: CGSize, contentWidth: CGFloat) -> some View {
        let regular = size.width >= 400
        let hero = portraitHero(size, contentWidth: contentWidth)
        return VStack(spacing: HUDTheme.gap) {
            collapsingHero(RPMArcGauge(landscape: false, speedDriver: speedDriver, onSelect: heroSelect)
                .frame(width: hero, height: hero)
                .simultaneousGesture(LongPressGesture(minimumDuration: 0.6).onEnded { _ in heroLongPressed() }))
            HStack(spacing: HUDTheme.gap) {
                SideGauge(key: layout.left, style: .card, sweepDelay: 0.15, regular: regular,
                          onSelect: select, onLongPress: openPicker)
                SideGauge(key: layout.right, style: .card, sweepDelay: 0.15, regular: regular,
                          onSelect: select, onLongPress: openPicker)
            }
            .modifier(HUDParallax(reduceMotion: reduceMotion))
            SecondaryStrip(keys: Array(layout.strip.prefix(6)), columns: 3, regular: regular,
                           onSelect: select, onLongPress: openPicker)
                .modifier(HUDParallax(reduceMotion: reduceMotion))
        }
        .frame(maxWidth: .infinity)
    }

    private func landscapeBody(layout: GaugeLayout, size: CGSize, contentWidth: CGFloat) -> some View {
        let hero = landscapeHero(size)
        let wide = size.width >= 800
        let flankWidth = max(contentWidth * 0.22, 150)
        let strip = Array(layout.strip.prefix(6))
        return VStack(spacing: HUDTheme.gap) {
            HStack(alignment: .top, spacing: HUDTheme.gap) {
                SideGauge(key: layout.left, style: .card, sweepDelay: 0.15,
                          onSelect: select, onLongPress: openPicker)
                    .frame(width: flankWidth)
                collapsingHero(RPMArcGauge(landscape: true, speedDriver: speedDriver, onSelect: heroSelect)
                    .frame(width: hero, height: hero)
                    .simultaneousGesture(LongPressGesture(minimumDuration: 0.6).onEnded { _ in heroLongPressed() }))
                    .frame(maxWidth: .infinity)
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
                    .modifier(HUDParallax(reduceMotion: reduceMotion))
            }
        }
    }

    /// Hero: min(width - 32, height * 0.46), clamped 260...420, never wider than the content.
    private func portraitHero(_ size: CGSize, contentWidth: CGFloat) -> CGFloat {
        let base = min(size.width - 32, size.height * 0.46)
        return min(max(base, 260), 420, contentWidth)
    }

    private func landscapeHero(_ size: CGSize) -> CGFloat {
        max(size.height * 0.80, 220)
    }

    /// Scroll-linked collapse of the hero gauge: shrink and fade only (fade only under Reduce Motion).
    /// The compact header takes over the readout, so the clipped hero digits are never the only speed shown.
    private func collapsingHero<V: View>(_ content: V) -> some View {
        let p = collapse
        let scale: CGFloat = reduceMotion ? 1 : CGFloat(HeroCollapse.heroScale(progress: p))
        let fade: Double = HeroCollapse.heroOpacity(progress: p)
        return content
            .scaleEffect(scale, anchor: .center)
            .opacity(fade)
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
                customise()
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(model.isGaugePickerPresented || isEditingPage ? palette.accent : palette.textSecondary)
                    .frame(width: HUDTheme.minTouch, height: HUDTheme.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(shownPage == .extra ? "Edit My page" : "Customise gauges")
            .accessibilityHint(shownPage == .extra ? "Add, move or remove widgets" : "Choose which gauges appear on the dashboard")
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

    /// Speed limit lookup runs only with a live session, the dashboard on screen, the app active and the setting on.
    private func applySpeedLimit() {
        model.speedLimit.setContext(
            sessionRunning: isActive,
            dashboardVisible: visible && scenePhase == .active,
            enabled: model.settings.speedLimitWarningEnabled,
            toleranceKmh: model.settings.speedLimitToleranceKmh,
            isDemo: isDemo)
    }

    private func applyKeepAwake() {
        let polling = isActive && (isDemo || { if case .polling = model.sessionState { return true } else { return false } }())
        UIApplication.shared.isIdleTimerDisabled =
            visible && scenePhase == .active && model.settings.keepAwake && polling
    }
}

/// Scroll geometry sample for the hero collapse (Equatable so the callback only fires on real change).
private struct ScrollSample: Equatable, Sendable {
    var offset: Double
    var resting: Double
    var overflows: Bool

    init(offset: CGFloat, resting: CGFloat, overflows: Bool) {
        self.offset = Double(offset)
        self.resting = Double(resting)
        self.overflows = overflows
    }
}

/// Subtle HUD parallax for card rows: cards entering or leaving the scroll edges drift, shrink slightly and dim.
/// Reduce Motion keeps only the fade.
private struct HUDParallax: ViewModifier {
    var reduceMotion: Bool

    func body(content: Content) -> some View {
        let motion: Double = reduceMotion ? 0 : 1
        return content.scrollTransition(.interactive, axis: .vertical) { effect, phase in
            effect
                .offset(y: CGFloat(phase.value * -14 * motion))
                .scaleEffect(CGFloat(1 - abs(phase.value) * 0.04 * motion))
                .opacity(1 - abs(phase.value) * 0.4)
        }
    }
}
