// WidgetPageView.swift (DESIGN 14.2-14.7). The second dashboard page: widget grid, edit mode, add flow and Undo.
import SwiftUI
import UIKit
import PIDDecoding
import ELM327
import VehicleState

/// Sideways layout of the page (DESIGN 16.8).
struct WidgetPageLandscape {
    var fit: LandscapeFit
    var speedDriver: SpeedReadoutDriver
    /// Shown at full width between the speed and the grid.
    var message: AnyView?
}

struct WidgetPageView: View {
    @Binding var isEditing: Bool
    /// Visible, also while pages move. Hidden pages keep their last content.
    var isActive: Bool
    /// The settled page on screen: only then do phone sensors run.
    var isSettled: Bool
    var size: CGSize
    var margin: CGFloat
    var onSelect: (MetricKey) -> Void
    var onMainPage: () -> Void
    var onRemovePage: () -> Void
    var onOffRoadClosed: () -> Void
    /// nil = upright.
    var landscape: WidgetPageLandscape? = nil

    private struct Undo: Equatable {
        let id = UUID()
        var text: String
        var widgets: [DashboardWidget]
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sheet: WidgetEditorSheet.Mode?
    @State private var undo: Undo?
    @State private var asksRemovePage = false
    @State private var asksStarterSet = false
    @State private var showsOffRoad = false

    private var widgets: [DashboardWidget] { model.extraPage?.widgets ?? [] }

    private var columns: Int {
        if typeSize.isAccessibilitySize { return 1 }
        return landscape?.fit.pageTwoColumns ?? 2
    }

    private var cardFit: WidgetCardFit? { landscape.map { WidgetCardFit($0.fit) } }

    var body: some View {
        let needs = isSettled && !showsOffRoad ? phoneNeeds : []
        VStack(spacing: 0) {
            // Outside the scroll view, so cards never pass under the speed or the corner controls.
            if let landscape { landscapeHeader(landscape) }
            grid
        }
        .sheet(item: $sheet) { mode in WidgetEditorSheet(mode: mode, onSave: save) }
        .fullScreenCover(isPresented: $showsOffRoad, onDismiss: onOffRoadClosed) {
            NavigationStack {
                OffRoadView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Close") { showsOffRoad = false } }
                    }
            }
        }
        .confirmationDialog("Remove My page?", isPresented: $asksRemovePage, titleVisibility: .visible) {
            Button("Remove page", role: .destructive) {
                undo = nil
                onRemovePage()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its \(widgets.count) \(widgets.count == 1 ? "widget" : "widgets") will be deleted. Main page stays.")
        }
        .confirmationDialog("Use starter set?", isPresented: $asksStarterSet, titleVisibility: .visible) {
            Button("Replace widgets", role: .destructive) { applyStarterSet() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It replaces the widgets on this page.")
        }
        .onChange(of: isEditing) { _, editing in
            guard !editing else { return }
            undo = nil
            model.endEditingExtraPage()
        }
        // Outside edit mode (VoiceOver actions) there is no Done, so Undo ends by itself.
        .task(id: undo?.id) {
            guard undo != nil, !isEditing else { return }
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled, !isEditing else { return }
            undo = nil
            model.endEditingExtraPage()
        }
        .task(id: needs.rawValue) { await runPhoneSensors(needs) }
        .onDisappear { model.phone.stop(.widgets) }
    }

    private var grid: some View {
        ScrollView(.vertical) {
            Group {
                if widgets.isEmpty {
                    WidgetEmptyState(onStarterSet: useStarterSet, onAdd: { sheet = .add })
                } else {
                    WidgetGrid(widgets: widgets, columns: columns, isActive: isActive, isEditing: isEditing,
                               actions: actions, onReorder: { order in change { $0.widgets = order } }, fit: cardFit)
                }
            }
            .padding(.leading, landscape.map { CGFloat($0.fit.leadingMargin) } ?? margin)
            .padding(.trailing, landscape.map { CGFloat($0.fit.trailingMargin) } ?? margin)
            .padding(.top, landscape == nil ? 4 : 0)
            .frame(maxWidth: .infinity, minHeight: size.height * (landscape == nil ? 0.7 : 0.5), alignment: .top)
            .background {
                Color.clear
                    .contentShape(Rectangle())
                    .onLongPressGesture(minimumDuration: 0.6) { beginEditing() }
                    .accessibilityHidden(true)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        // Sideways the scroll view may still reserve or blur the place of the hidden tab bar: only the top may cut.
        .scrollEdgeEffectHidden(landscape != nil, for: .all)
        .scrollClipDisabled(landscape != nil)
        .clipShape(TopClip(isOn: landscape != nil))
        .contentMargins(.bottom, landscape.map { CGFloat($0.fit.bottomMargin) } ?? 16, for: .scrollContent)
        .accessibilityLabel("My page")
        .safeAreaInset(edge: .bottom, spacing: 0) { bars }
    }

    /// Live speed between the corner controls, or the edit buttons in place of it and the leading corner.
    private func landscapeHeader(_ landscape: WidgetPageLandscape) -> some View {
        let fit = landscape.fit
        return VStack(spacing: 0) {
            Group {
                if isEditing {
                    editBar(compact: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.trailing, fit.corner + LandscapeFit.gap)
                } else {
                    WidgetPageSpeed(isActive: isActive, speedDriver: landscape.speedDriver)
                        .padding(.horizontal, fit.corner)
                }
            }
            .frame(height: LandscapeFit.cornerHeight)
            .frame(maxWidth: .infinity)
            .padding(.bottom, LandscapeFit.pageTwoTop - LandscapeFit.cornerHeight)
            if let message = landscape.message {
                message
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, LandscapeFit.gap)
            }
        }
        .padding(.top, fit.topMargin)
        .padding(.leading, fit.leadingMargin)
        .padding(.trailing, fit.trailingMargin)
    }

    private func editBar(compact: Bool) -> WidgetEditBar {
        WidgetEditBar(count: widgets.count,
                      roundSeconds: model.widgetRoundSeconds.flatMap { $0 > 1 ? $0 : nil },
                      onAdd: { sheet = .add },
                      onDone: { setEditing(false) },
                      onStarterSet: useStarterSet,
                      onMainPage: onMainPage,
                      onOffRoad: { showsOffRoad = true },
                      onRemovePage: { asksRemovePage = true },
                      compact: compact)
    }

    @ViewBuilder
    private var bars: some View {
        VStack(spacing: 0) {
            if let undo {
                WidgetUndoBar(text: undo.text) {
                    editPage { $0.widgets = undo.widgets }
                    self.undo = nil
                }
            }
            if isEditing, landscape == nil { editBar(compact: false) }
        }
    }

    // MARK: Editing

    private func actions(_ widget: DashboardWidget) -> WidgetCard.Actions {
        WidgetCard.Actions(
            select: onSelect,
            beginEditing: beginEditing,
            edit: { sheet = .edit(widget, startsWithData: false) },
            changeData: { sheet = .edit(widget, startsWithData: true) },
            remove: { remove(widget) },
            toggleSize: {
                change { page in
                    guard let i = page.widgets.firstIndex(where: { $0.id == widget.id }) else { return }
                    page.widgets[i].size = page.widgets[i].size == .full ? .half : .full
                }
            },
            move: { step in
                change { page in
                    guard let i = page.widgets.firstIndex(where: { $0.id == widget.id }),
                          page.widgets.indices.contains(i + step) else { return }
                    page.widgets.swapAt(i, i + step)
                }
            })
    }

    private func beginEditing() {
        guard !isEditing else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        setEditing(true)
    }

    private func setEditing(_ on: Bool) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { isEditing = on }
    }

    private func editPage(_ edit: (inout DashboardPage) -> Void) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { model.editExtraPage(edit) }
    }

    /// Any new change ends the previous Undo.
    private func change(_ edit: (inout DashboardPage) -> Void) {
        undo = nil
        editPage(edit)
        if !isEditing { model.endEditingExtraPage() }
    }

    private func save(_ widget: DashboardWidget) {
        change { page in
            if let i = page.widgets.firstIndex(where: { $0.id == widget.id }) {
                page.widgets[i] = widget
            } else {
                page.widgets.append(widget)
            }
        }
    }

    private func remove(_ widget: DashboardWidget) {
        let before = widgets
        let name = WidgetSourceInfo.info(for: widget.source, settings: model.settings).label
        editPage { page in page.widgets.removeAll { $0.id == widget.id } }
        offerUndo("\(name) removed", restoring: before)
    }

    private func useStarterSet() {
        if widgets.isEmpty { applyStarterSet() } else { asksStarterSet = true }
    }

    private func applyStarterSet() {
        let before = widgets
        let set = WidgetCatalogue.starterSet { model.availability($0) != .unavailable }
        editPage { $0.widgets = set }
        if before.isEmpty { undo = nil } else { offerUndo("Starter set added", restoring: before) }
    }

    private func offerUndo(_ text: String, restoring widgets: [DashboardWidget]) {
        undo = Undo(text: text, widgets: widgets)
        AccessibilityNotification.Announcement(text).post()
    }

    // MARK: Phone sensors

    private var phoneNeeds: PhoneSensors.Needs {
        var needs: PhoneSensors.Needs = []
        for widget in widgets {
            guard case .phone(let value) = widget.source else { continue }
            switch value {
            case .speed, .altitude: needs.insert(.location)
            case .heading: needs.formUnion([.compass, .location])
            case .roll, .pitch: needs.insert(.motion)
            }
        }
        return needs
    }

    private func runPhoneSensors(_ needs: PhoneSensors.Needs) async {
        guard !needs.isEmpty else {
            model.phone.stop(.widgets)
            return
        }
        updateOrientation()
        model.phone.start(.widgets, needs: needs)
        // A flip between the two landscape sides does not change the layout, so it is polled.
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { updateOrientation() }
        }
    }

    private func updateOrientation() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return }
        model.phone.setOrientation(scene.effectiveGeometry.interfaceOrientation)
    }
}

/// Speed of the sideways page: same digits, colour and over-limit rule as the dial.
private struct WidgetPageSpeed: View {
    /// False while the page is hidden: the model is not read and nothing is drawn.
    var isActive: Bool
    var speedDriver: SpeedReadoutDriver

    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette

    var body: some View {
        if isActive {
            let snap = model.snapshot
            let speed = snap.reading(.standard(.speed))
            let isOver = model.speedLimit.isOver
            let gps = model.speedLimit.gpsFix
            TimelineView(.animation) { tl in
                let digitColor = speedDriver.color(speed, isOver: isOver, now: tl.date, palette: palette)
                HStack(spacing: 6) {
                    // Both sides are always laid out, so the digits stay centred and going over moves nothing.
                    warning.opacity(0)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(speedDriver.text(speed, snapshot: snap, gps: gps, now: tl.date))
                            .font(HUDTheme.numeral(size: 40))
                            .foregroundStyle(digitColor)
                        Text("km/h")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    warning.opacity(digitColor == palette.crit ? 1 : 0)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Speed")
            .accessibilityValue("\(ReadingFormatter.string(speed, decimals: 0)) km/h\(isOver ? ", over the limit" : "")")
        } else {
            Color.clear
        }
    }

    private var warning: some View {
        Image(systemName: "exclamationmark.triangle.fill")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(palette.crit)
    }
}

/// Cuts scrolled cards below the page header and nowhere else. Off = cuts nothing (upright).
private struct TopClip: Shape {
    var isOn: Bool
    func path(in rect: CGRect) -> Path {
        var r = rect.insetBy(dx: -500, dy: -500)
        if isOn { r = CGRect(x: r.minX, y: rect.minY, width: r.width, height: r.maxY - rect.minY) }
        return Path(r)
    }
}
