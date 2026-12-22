// HUDList.swift. "Ridge" grouped lists for settings and diagnostics (docs/DESIGN.md sec. 11).
// Rows stack at accessibility text sizes instead of using fixed widths.
import SwiftUI

private struct HUDListStyling: ViewModifier {
    @Environment(\.hudPalette) private var palette

    func body(content: Content) -> some View {
        content
            .foregroundStyle(palette.textPrimary)
            .scrollContentBackground(.hidden)
            .background(palette.bg)
    }
}

private struct HUDRowStyling: ViewModifier {
    @Environment(\.hudPalette) private var palette

    func body(content: Content) -> some View {
        content
            .listRowBackground(palette.surface)
            .listRowSeparatorTint(palette.hairline)
    }
}

extension View {
    /// Dark page behind a `List` or `Form`.
    func hudList() -> some View { modifier(HUDListStyling()) }

    /// Surface fill and hairline separators. Use on a row, a `Section` or a `Group` of sections.
    func hudRow() -> some View { modifier(HUDRowStyling()) }
}

struct HUDListHeader: View {
    var title: String

    init(_ title: String) { self.title = title }

    var body: some View { HUDSectionHeader(title).textCase(nil) }
}

struct HUDListFooter: View {
    var text: String
    @Environment(\.hudPalette) private var palette

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.footnote).foregroundStyle(palette.textSecondary)
    }
}

/// Row label with a quiet symbol (all symbols share one colour).
struct HUDRowLabel: View {
    var title: String
    var systemImage: String
    @Environment(\.hudPalette) private var palette

    init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        Label {
            Text(title).foregroundStyle(palette.textPrimary)
        } icon: {
            Image(systemName: systemImage).foregroundStyle(palette.textSecondary)
        }
    }
}

/// Side by side normally, stacked at accessibility text sizes.
struct HUDAdaptiveStack<Content: View>: View {
    var spacing: CGFloat = HUDTheme.gap
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
            : AnyLayout(HStackLayout(alignment: .center, spacing: spacing))
        layout { content }
    }
}

/// Name on the left, value on the right; stacked at accessibility text sizes.
/// `tint` colours the symbol only when there is one, so the state is never colour alone.
struct HUDValueRow: View {
    var title: String
    var value: String
    var isMono = false
    var symbol: String?
    var tint: Color?
    @Environment(\.hudPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                valueView.multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: HUDTheme.gap) {
                Text(title)
                Spacer(minLength: 0)
                valueView.multilineTextAlignment(.trailing)
            }
        }
    }

    private var valueView: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let symbol {
                Image(systemName: symbol)
                    .foregroundStyle(tint ?? palette.textSecondary)
                    .accessibilityHidden(true)
            }
            Text(value)
                .font(isMono ? HUDTheme.consoleFont : .body)
                .foregroundStyle(isMono || symbol != nil ? palette.textPrimary : palette.textSecondary)
        }
    }
}

/// Name plus an editable field that takes the remaining width (no fixed field width).
struct HUDFieldRow<Field: View>: View {
    var title: String
    @ViewBuilder var field: Field
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ title: String, @ViewBuilder field: () -> Field) {
        self.title = title
        self.field = field()
    }

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).accessibilityHidden(true)
                field.multilineTextAlignment(.leading)
            }
        } else {
            HStack(spacing: HUDTheme.gap) {
                Text(title).layoutPriority(1).accessibilityHidden(true)
                field.multilineTextAlignment(.trailing).frame(minWidth: 72)
            }
        }
    }
}

/// Choice row with a checkmark and the selected trait.
struct HUDSelectRow: View {
    var title: String
    var isSelected: Bool
    var action: () -> Void
    @Environment(\.hudPalette) private var palette

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(palette.textPrimary)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark").fontWeight(.semibold)
                        .foregroundStyle(palette.accent)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: HUDTheme.minTouch)
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Note with a symbol. Read-only notes use the sand lock.
struct HUDNote: View {
    var text: String
    var systemImage: String
    var tint: Color?
    @Environment(\.hudPalette) private var palette

    init(_ text: String, systemImage: String = "lock.fill", tint: Color? = nil) {
        self.text = text
        self.systemImage = systemImage
        self.tint = tint
    }

    var body: some View {
        Label {
            Text(text).foregroundStyle(palette.textPrimary)
        } icon: {
            Image(systemName: systemImage).foregroundStyle(tint ?? palette.reference)
        }
        .font(.footnote)
    }
}

private struct HUDPinnedBar: ViewModifier {
    @Environment(\.hudPalette) private var palette

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, HUDTheme.marginPortrait)
            .padding(.vertical, HUDTheme.gap)
            .background(palette.surface)
            // Pinned above or below a log: stop the largest sizes from hiding the log itself.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

extension View {
    /// Surface bar pinned above or below a scrolling log.
    func hudPinnedBar() -> some View { modifier(HUDPinnedBar()) }
}
