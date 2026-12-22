// DashboardView.swift (WP5). Upright layout, pages and shared controls. The sideways layout is in Landscape/.
import SwiftUI
import UIKit
import PIDDecoding
import ELM327
import VehicleState

struct DashboardView: View {
    /// Switches tabs from the sideways Menu, where the tab bar is hidden.
    var openTab: (AppTab) -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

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
    /// A turn was asked for with a control, so VoiceOver focus returns to the rotate button after it.
    @State private var turnRequested = false
    @AccessibilityFocusState private var rotateFocused: Bool

    var body: some View {
        let settings = model.settings
        let layout = settings.layout
        let snap = model.snapshot

        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            let margin = HUDTheme.marginPortrait
            let fit = landscape ? landscapeFit(geo, tileCount: layout.strip.count) : nil
            let message = fit.flatMap { landscapeMessage(snap, fit: $0) }
            ZStack {
                palette.bg.ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onLongPressGesture(minimumDuration: 0.6) { customise() }
                // The pager keeps its place in the tree in both directions, so page and edit state survive a turn.
                VStack(spacing: landscape ? 0 : HUDTheme.gap) {
                    if !landscape {
                        // Pinned above the scroll area.
                        VStack(spacing: 6) {
                            statusRow(width: geo.size.width - margin * 2)
                            alertBanner(snap)
                            if OrientationController.shared.notice == .refused { TurnRefusedStrip() }
                        }
                        .padding(.horizontal, margin)
                        // In the gap below the row, so nothing moves.
                        .overlay(alignment: .bottom) {
                            if model.extraPage != nil {
                                DashboardPageDots(page: isEditingPage ? .constant(.extra) : $page).offset(y: 9)
                            }
                        }
                    }
                    if model.extraPage == nil {
                        mainPage(layout: layout, size: geo.size, margin: margin, fit: fit, message: message)
                    } else {
                        DashboardPager(page: $page, isMoving: $pagesMoving, isEditing: isEditingPage,
                                       width: geo.size.width, isSideways: fit != nil) {
                            mainPage(layout: layout, size: geo.size, margin: margin, fit: fit, message: message)
                                .environment(\.heldSnapshot, heldMain)
                        } extra: {
                            WidgetPageView(isEditing: $isEditingPage, isActive: visible && (page == .extra || pagesMoving),
                                           isSettled: visible && page == .extra, size: geo.size, margin: margin,
                                           onSelect: select, onMainPage: showMainPage, onRemovePage: removePage,
                                           onOffRoadClosed: applyKeepAwake,
                                           landscape: fit.map { pageTwoLandscape($0, message: message) })
                        }
                    }
                }
                .padding(.top, landscape ? 0 : 8)
                if let fit { corners(fit) }
            }
            .toolbarVisibility(landscape ? .hidden : .automatic, for: .tabBar)
            .persistentSystemOverlays(landscape ? .hidden : .automatic)
            .onChange(of: landscape) { turned(landscape: landscape) }
        }
        // A keyboard in a sheet must not make an upright screen look sideways.
        .ignoresSafeArea(.keyboard)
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

    /// Page 1. `fit` is nil when upright.
    @ViewBuilder
    private func mainPage(layout: GaugeLayout, size: CGSize, margin: CGFloat, fit: LandscapeFit?,
                          message: LandscapeMessage?) -> some View {
        if let fit {
            LandscapeMainPage(fit: fit, layout: layout, message: message, onMute: muteAlerts,
                              onSelect: select, onLongPress: openPicker) {
                RPMArcGauge(landscape: true,
                            sizes: HeroTypeSizes(speed: fit.speedSize, unit: fit.speedUnitSize,
                                                 rpm: fit.rpmSize, numeral: fit.numeralSize),
                            speedDriver: speedDriver, onSelect: heroSelect)
                    .simultaneousGesture(LongPressGesture(minimumDuration: 0.6).onEnded { _ in heroLongPressed() })
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Dashboard gauges")
        } else {
            uprightPage(layout: layout, size: size, margin: margin)
        }
    }

    /// The scrolling gauges with the compact header.
    private func uprightPage(layout: GaugeLayout, size: CGSize, margin: CGFloat) -> some View {
        let contentWidth = max(size.width - margin * 2, 1)
        let collapseDistance = HeroCollapse.distance(heroSize: Double(portraitHero(size, contentWidth: contentWidth)))
        return ScrollView(.vertical) {
            portraitBody(layout: layout, size: size, contentWidth: contentWidth)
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

    // MARK: Sideways

    private func landscapeFit(_ geo: GeometryProxy, tileCount: Int) -> LandscapeFit {
        let insets = geo.safeAreaInsets
        return LandscapeFit(safeWidth: Double(geo.size.width), safeHeight: Double(geo.size.height),
                            leadingInset: Double(insets.leading), trailingInset: Double(insets.trailing),
                            bottomInset: Double(insets.bottom), tileCount: tileCount,
                            largeText: typeSize.isAccessibilitySize)
    }

    /// The most important message only: vehicle alert, connection words that do not fit the corner, turn notice.
    private func landscapeMessage(_ snap: VehicleSnapshot, fit: LandscapeFit) -> LandscapeMessage? {
        if let alert = topAlert(snap) {
            return .alert(alert, MetricInfo.info(for: alert.metric, settings: model.settings))
        }
        let desc = LandscapeCorners.connection(model.sessionState, isDemo: isDemo)
        if !LandscapeCorners.showsWords(desc, fit: fit) { return .connection(desc) }
        switch OrientationController.shared.notice {
        case .offerTurnRound: return .turnRound
        case .refused: return .refused
        case nil: return nil
        }
    }

    private func pageTwoLandscape(_ fit: LandscapeFit, message: LandscapeMessage?) -> WidgetPageLandscape {
        WidgetPageLandscape(fit: fit, speedDriver: speedDriver,
                            message: message.map { AnyView(LandscapeMessageSlot(message: $0, onMute: muteAlerts)) })
    }

    private func corners(_ fit: LandscapeFit) -> some View {
        LandscapeCorners(fit: fit, pages: model.extraPage == nil ? 1 : 2, page: shownPage, isEditing: isEditingPage,
                         state: model.sessionState, isDemo: isDemo, isActive: isActive,
                         isCustomising: model.isGaugePickerPresented || isEditingPage,
                         rotateFocus: $rotateFocused, openTab: openTab,
                         onPage: { if shownPage == .extra { showMainPage() } else { page = .extra } },
                         onCustomise: customise, onStartStop: startStop, onTurn: { turnRequested = true })
    }

    /// The upright scroll view is rebuilt after a turn, so its collapse starts again from the top.
    private func turned(landscape: Bool) {
        collapse = 0
        headerShown = false
        scrollBaseline = nil
        guard visible else { return }
        let returnFocus = turnRequested
        turnRequested = false
        Task {
            // After the new controls are in place.
            try? await Task.sleep(for: .milliseconds(400))
            if returnFocus { rotateFocused = true }
            UIAccessibility.post(notification: .announcement, argument: landscape ? "Sideways view" : "Upright view")
        }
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

    /// Hero: min(width - 32, height * 0.46), clamped 260...420, never wider than the content.
    private func portraitHero(_ size: CGSize, contentWidth: CGFloat) -> CGFloat {
        let base = min(size.width - 32, size.height * 0.46)
        return min(max(base, 260), 420, contentWidth)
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

    private func startStop() {
        if isActive { model.stopSession() } else { model.startSession() }
    }

    private func statusRow(width: CGFloat) -> some View {
        HStack(spacing: 8) {
            ConnectionBanner(state: model.sessionState, isDemo: isDemo, showsSymbol: width >= 300)
            Spacer(minLength: 0)
            HStack(spacing: width < 350 ? 0 : 8) {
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
                RotateButton(landscape: false) { turnRequested = true }
                    .accessibilityFocused($rotateFocused)
                Button(isActive ? "Stop" : "Start", action: startStop)
                    .buttonStyle(.bordered)
                    .tint(isActive ? palette.textSecondary : palette.accent)
                    .frame(minHeight: HUDTheme.minTouch)
            }
        }
    }

    private func topAlert(_ snap: VehicleSnapshot) -> ActiveAlert? {
        guard let top = snap.alerts.max(by: { $0.level < $1.level }), top.level != .none,
              mutedUntil.map({ $0 < .now }) ?? true else { return nil }
        return top
    }

    @ViewBuilder
    private func alertBanner(_ snap: VehicleSnapshot) -> some View {
        if let top = topAlert(snap) {
            AlertBanner(alert: top, info: MetricInfo.info(for: top.metric, settings: model.settings),
                        onAcknowledge: muteAlerts)
        }
    }

    private func muteAlerts() {
        mutedUntil = Date.now.addingTimeInterval(60)
        Task {
            try? await Task.sleep(for: .seconds(61))
            mutedUntil = nil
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
