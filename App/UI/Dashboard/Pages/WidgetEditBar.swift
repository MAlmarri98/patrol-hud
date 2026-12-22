// WidgetEditBar.swift (DESIGN 14.7). Pinned bar of the page editor, and the Undo bar after a removal.
import SwiftUI
import VehicleState

struct WidgetEditBar: View {
    var count: Int
    /// Seconds for one full update of all widgets; nil = fast enough to say nothing.
    var roundSeconds: Double?
    var onAdd: () -> Void
    var onDone: () -> Void
    var onStarterSet: () -> Void
    var onMainPage: () -> Void
    var onOffRoad: () -> Void
    var onRemovePage: () -> Void
    /// Sideways: only the buttons, without notes and without the pinned background.
    var compact = false

    @Environment(\.hudPalette) private var palette
    private var isFull: Bool { count >= DashboardPage.maxWidgets }

    var body: some View {
        if compact {
            HStack(spacing: 8) {
                doneButton
                addButton(fillsWidth: false)
                optionsMenu
            }
            .lineLimit(1)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        } else {
            pinnedBar
        }
    }

    private var pinnedBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let roundSeconds {
                HUDNote("Many widgets: values update about every \(max(Int(roundSeconds.rounded()), 1)) s.",
                        systemImage: "clock", tint: palette.reference)
            }
            if isFull {
                Text("\(count) of \(DashboardPage.maxWidgets). Remove one to add another.")
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            }
            HStack(spacing: 8) {
                addButton(fillsWidth: true)
                doneButton
                optionsMenu
            }
        }
        .hudPinnedBar()
    }

    private func addButton(fillsWidth: Bool) -> some View {
        Button("Add widget", action: onAdd)
            .buttonStyle(HUDPrimaryButtonStyle(fillsWidth: fillsWidth))
            .disabled(isFull)
    }

    private var doneButton: some View {
        Button("Done", action: onDone)
            .buttonStyle(HUDGlassButtonStyle(fillsWidth: false))
    }

    private var optionsMenu: some View {
        Menu {
            Button("Use starter set", systemImage: "square.grid.2x2", action: onStarterSet)
            Button("Go to main page", systemImage: "gauge.with.dots.needle.67percent", action: onMainPage)
            Button("Off-road", systemImage: "mountain.2", action: onOffRoad)
            Button("Remove page", systemImage: "trash", role: .destructive, action: onRemovePage)
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(palette.accent)
                .frame(width: HUDTheme.minTouch, height: HUDTheme.minTouch)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Page options")
    }
}

struct WidgetUndoBar: View {
    var text: String
    var onUndo: () -> Void
    @Environment(\.hudPalette) private var palette

    var body: some View {
        HStack {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2)
            Spacer(minLength: 8)
            Button("Undo", action: onUndo)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.accent)
                .frame(minWidth: HUDTheme.minTouch, minHeight: HUDTheme.minTouch)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 14)
        .background(palette.surfaceHi, in: RoundedRectangle(cornerRadius: HUDTheme.innerRadius, style: .continuous))
        .padding(.horizontal, HUDTheme.marginPortrait)
        .padding(.bottom, 8)
    }
}
