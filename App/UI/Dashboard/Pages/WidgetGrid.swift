// WidgetGrid.swift (DESIGN 14.4). Flat grid of half and full cards, drag to reorder, and the empty state.
import SwiftUI
import VehicleState

struct WidgetGrid: View {
    var widgets: [DashboardWidget]
    var columns: Int
    var isActive: Bool
    var isEditing: Bool
    var actions: (DashboardWidget) -> WidgetCard.Actions
    var onReorder: ([DashboardWidget]) -> Void
    /// Sideways card sizes; nil = upright.
    var fit: WidgetCardFit? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Order while a finger is down; saved once when it lifts.
    @State private var draft: [DashboardWidget]?
    @State private var draggedID: UUID?
    @State private var lastTarget: UUID?
    @State private var frames: [UUID: CGRect] = [:]
    @GestureState private var isDragging = false

    nonisolated private static let space = "widgetGrid"

    var body: some View {
        let shown = draft ?? widgets
        WidgetGridLayout(columns: columns, gap: fit == nil ? HUDTheme.gap : CGFloat(LandscapeFit.pageTwoGap),
                         cardHeight: fit?.height ?? 0) {
            ForEach(shown) { widget in
                let index = shown.firstIndex { $0.id == widget.id } ?? 0
                WidgetCard(widget: widget, isWide: widget.size == .full, isActive: isActive, isEditing: isEditing,
                           isLifted: draggedID == widget.id, canMoveEarlier: index > 0,
                           canMoveLater: index < shown.count - 1, actions: actions(widget),
                           drag: dragGesture(widget.id), fit: fit)
                    .zIndex(draggedID == widget.id ? 1 : 0)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { frame in
                        frames[widget.id] = frame
                    }
                    .widgetSpan(widget.size == .full ? 2 : 1)
            }
        }
        .coordinateSpace(.named(Self.space))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: shown.map(\.id))
        // Runs for a lifted finger and for a cancelled gesture alike.
        .onChange(of: isDragging) { _, down in if !down { finish() } }
        .onChange(of: isEditing) { _, editing in if !editing { finish() } }
    }

    private func dragGesture(_ id: UUID) -> AnyGesture<DragGesture.Value> {
        AnyGesture(DragGesture(minimumDistance: 2, coordinateSpace: .named(Self.space))
            .updating($isDragging) { _, state, _ in state = true }
            .onChanged { value in dragged(id, to: value.location) })
    }

    private func dragged(_ id: UUID, to point: CGPoint) {
        var order = draft ?? widgets
        draggedID = id
        let live = Set(order.map(\.id))
        let target = frames.first { live.contains($0.key) && $0.value.contains(point) }?.key
        // One move per card entered, so cards of different sizes cannot swap back and forth under a still finger.
        guard target != lastTarget else { return }
        lastTarget = target
        guard let target, target != id, let from = order.firstIndex(where: { $0.id == id }),
              let to = order.firstIndex(where: { $0.id == target }) else { return }
        order.insert(order.remove(at: from), at: to)
        draft = order
    }

    private func finish() {
        if let draft, draft.map(\.id) != widgets.map(\.id) { onReorder(draft) }
        draft = nil
        draggedID = nil
        lastTarget = nil
    }
}

private struct WidgetSpanKey: LayoutValueKey {
    static let defaultValue = 1
}

private extension View {
    func widgetSpan(_ span: Int) -> some View { layoutValue(key: WidgetSpanKey.self, value: span) }
}

/// Keeps the given order; a card that does not fit starts a new row, and a row takes its tallest height.
private struct WidgetGridLayout: Layout {
    var columns: Int
    var gap: CGFloat
    /// Least card height. A card grows past it when its content needs more, such as the edit strip.
    var cardHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 0)).width
        let frames = arrange(subviews, width: width)
        return CGSize(width: width, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, arrange(subviews, width: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
        let count = max(columns, 1)
        let column = max((width - gap * CGFloat(count - 1)) / CGFloat(count), 1)
        var frames: [CGRect] = []
        var y: CGFloat = 0
        var used = 0
        var rowStart = 0
        func closeRow() {
            guard rowStart < frames.count else { return }
            let height = frames[rowStart...].map(\.height).max() ?? 0
            for i in rowStart..<frames.count { frames[i].size.height = height }
            y += height + gap
            rowStart = frames.count
            used = 0
        }
        for view in subviews {
            let span = min(max(view[WidgetSpanKey.self], 1), count)
            if used + span > count { closeRow() }
            let w = column * CGFloat(span) + gap * CGFloat(span - 1)
            let h = max(cardHeight, view.sizeThatFits(ProposedViewSize(width: w, height: nil)).height)
            frames.append(CGRect(x: (column + gap) * CGFloat(used), y: y, width: w, height: h))
            used += span
        }
        closeRow()
        return frames
    }
}

struct WidgetEmptyState: View {
    var onStarterSet: () -> Void
    var onAdd: () -> Void
    @Environment(\.hudPalette) private var palette

    var body: some View {
        VStack(spacing: 16) {
            HUDRidge()
                .frame(maxWidth: 240)
                .accessibilityHidden(true)
            Text("Choose what to see here")
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.center)
            VStack(spacing: HUDTheme.gap) {
                Button("Use starter set", action: onStarterSet)
                    .buttonStyle(HUDPrimaryButtonStyle(fillsWidth: true))
                Button("Add widget", action: onAdd)
                    .buttonStyle(HUDSecondaryButtonStyle(fillsWidth: true))
            }
            .frame(maxWidth: 320)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }
}
