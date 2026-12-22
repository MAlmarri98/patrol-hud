// WidgetPageView.swift (DESIGN 14.2-14.7). The second dashboard page: widget grid, edit mode, add flow and Undo.
import SwiftUI
import UIKit
import PIDDecoding
import ELM327
import VehicleState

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
        guard size.width > size.height, size.width >= 640 else { return 2 }
        return size.width >= 800 ? 4 : 3
    }

    var body: some View {
        let needs = isSettled && !showsOffRoad ? phoneNeeds : []
        ScrollView(.vertical) {
            Group {
                if widgets.isEmpty {
                    WidgetEmptyState(onStarterSet: useStarterSet, onAdd: { sheet = .add })
                } else {
                    WidgetGrid(widgets: widgets, columns: columns, isActive: isActive, isEditing: isEditing,
                               actions: actions, onReorder: { order in change { $0.widgets = order } })
                }
            }
            .padding(.horizontal, margin)
            .padding(.top, 4)
            .frame(maxWidth: .infinity, minHeight: size.height * 0.7, alignment: .top)
            .background {
                Color.clear
                    .contentShape(Rectangle())
                    .onLongPressGesture(minimumDuration: 0.6) { beginEditing() }
                    .accessibilityHidden(true)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .contentMargins(.bottom, 16, for: .scrollContent)
        .accessibilityLabel("My page")
        .safeAreaInset(edge: .bottom, spacing: 0) { bars }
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

    @ViewBuilder
    private var bars: some View {
        VStack(spacing: 0) {
            if let undo {
                WidgetUndoBar(text: undo.text) {
                    editPage { $0.widgets = undo.widgets }
                    self.undo = nil
                }
            }
            if isEditing {
                WidgetEditBar(count: widgets.count,
                              roundSeconds: model.widgetRoundSeconds.flatMap { $0 > 1 ? $0 : nil },
                              onAdd: { sheet = .add },
                              onDone: { setEditing(false) },
                              onStarterSet: useStarterSet,
                              onMainPage: onMainPage,
                              onOffRoad: { showsOffRoad = true },
                              onRemovePage: { asksRemovePage = true })
            }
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
