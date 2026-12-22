// WidgetCard.swift (DESIGN 14.4, 14.7). One widget on the second dashboard page, in normal and edit mode.
import SwiftUI
import PIDDecoding
import ELM327
import VehicleState

/// Sizes of one card on the sideways page (DESIGN 16.8).
struct WidgetCardFit: Equatable {
    let height: CGFloat
    let valueSize: CGFloat
    /// Side of the square round-gauge arc; 0.92 of it plus the padding is the card height.
    let arc: CGFloat

    init(_ fit: LandscapeFit) {
        height = fit.pageTwoCardHeight
        valueSize = fit.pageTwoValueSize
        arc = CGFloat(max(LandscapeFit.arc(width: fit.pageTwoCardWidth, height: fit.pageTwoCardHeight), 0))
    }
}

struct WidgetCard: View {
    var widget: DashboardWidget
    var isWide: Bool
    /// False while the page is hidden: the card keeps its last content and stops drawing.
    var isActive: Bool
    var isEditing: Bool
    var isLifted: Bool
    var canMoveEarlier: Bool
    var canMoveLater: Bool
    var actions: Actions
    var drag: AnyGesture<DragGesture.Value>
    var fit: WidgetCardFit? = nil

    struct Actions {
        var select: (MetricKey) -> Void
        var beginEditing: () -> Void
        var edit: () -> Void
        var changeData: () -> Void
        var remove: () -> Void
        var toggleSize: () -> Void
        /// -1 = earlier, 1 = later.
        var move: (Int) -> Void
    }

    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var held = HeldSample()
    @State private var graphSummary = ""
    @State private var asksUnavailable = false
    @State private var didLongPress = false

    private var padding: CGFloat {
        guard fit != nil else { return HUDTheme.cardPadding }
        return widget.style == .gauge ? 6 : 10
    }

    var body: some View {
        let sample = held.sample(for: widget.source, isActive: isActive) { WidgetSample.read(widget.source, model: model) }
        VStack(alignment: .leading, spacing: 4) {
            if isEditing { editStrip(sample) }
            WidgetContent(widget: widget, sample: sample, isActive: isActive, isWide: isWide, fit: fit) { text in
                if graphSummary != text { graphSummary = text }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .hudCard(padding: padding, severity: sample.severity)
        .overlay {
            if isEditing {
                RoundedRectangle(cornerRadius: HUDTheme.cardRadius, style: .continuous)
                    .strokeBorder(palette.accent, lineWidth: isLifted ? 2 : 1)
                    .allowsHitTesting(false)
            }
        }
        .scaleEffect(isLifted && !reduceMotion ? 1.03 : 1)
        .contentShape(Rectangle())
        .onTapGesture { tapped(sample) }
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.6).onEnded { _ in longPressed() })
        .confirmationDialog("\(sample.info.name) is not available on this vehicle", isPresented: $asksUnavailable,
                            titleVisibility: .visible) {
            Button("Change data") { actions.changeData() }
            Button("Remove", role: .destructive) { actions.remove() }
            Button("Cancel", role: .cancel) {}
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sample.info.name)
        .accessibilityValue(spoken(sample))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(isEditing ? "Opens the widget editor" : "Opens details")
        .accessibilityAction { tapped(sample) }
        .accessibilityActions {
            Button("Edit") { actions.edit() }
            if canMoveEarlier { Button("Move earlier") { actions.move(-1) } }
            if canMoveLater { Button("Move later") { actions.move(1) } }
            Button(widget.size == .full ? "Make half width" : "Make full width") { actions.toggleSize() }
            Button("Remove") { actions.remove() }
        }
    }

    private func editStrip(_ sample: WidgetSample) -> some View {
        HStack {
            Button { actions.remove() } label: {
                Image(systemName: "minus.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(palette.crit)
                    .frame(width: HUDTheme.minTouch, height: HUDTheme.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(palette.textSecondary)
                .frame(width: HUDTheme.minTouch, height: HUDTheme.minTouch)
                .contentShape(Rectangle())
                .highPriorityGesture(drag)
        }
        .padding(.horizontal, 4 - padding)
        .padding(.top, 4 - padding)
    }

    private func spoken(_ sample: WidgetSample) -> String {
        guard widget.style == .graph, !graphSummary.isEmpty, sample.availability != .unavailable else { return sample.spoken }
        return sample.spoken + ", " + graphSummary
    }

    private func tapped(_ sample: WidgetSample) {
        // The release that ends a long press is not a tap.
        if didLongPress { didLongPress = false; return }
        if isEditing {
            actions.edit()
        } else if sample.availability == .unavailable {
            asksUnavailable = true
        } else if let key = widget.source.metricKey {
            actions.select(key)
        }
    }

    private func longPressed() {
        guard !isEditing else { return }
        didLongPress = true
        actions.beginEditing()
        Task {
            try? await Task.sleep(for: .seconds(1))
            didLongPress = false
        }
    }
}

/// Last sample drawn. A hidden card returns it without touching the model, so it is not redrawn by new data.
@MainActor
private final class HeldSample {
    private var last: WidgetSample?

    func sample(for source: WidgetSource, isActive: Bool, read: () -> WidgetSample) -> WidgetSample {
        if !isActive, let last, last.info.source == source { return last }
        let fresh = read()
        last = fresh
        return fresh
    }
}
