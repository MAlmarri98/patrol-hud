// HUDControls.swift. "Ridge" buttons for settings and diagnostics (docs/DESIGN.md sec. 2, 11).
// Glass is for controls only, with an opaque fallback when the palette asks for it.
import SwiftUI

/// Primary action (Start, Send): solid accent capsule with dark text, 50 pt high.
struct HUDPrimaryButtonStyle: ButtonStyle {
    var fillsWidth = true

    func makeBody(configuration: Configuration) -> some View {
        HUDButtonFace(kind: .primary, fillsWidth: fillsWidth, isPressed: configuration.isPressed) {
            configuration.label
        }
    }
}

/// Secondary action (Copy, Cancel): opaque raised capsule.
struct HUDSecondaryButtonStyle: ButtonStyle {
    var fillsWidth = true

    func makeBody(configuration: Configuration) -> some View {
        HUDButtonFace(kind: .secondary, fillsWidth: fillsWidth, isPressed: configuration.isPressed) {
            configuration.label
        }
    }
}

/// Glass action (Stop, Refuel).
struct HUDGlassButtonStyle: ButtonStyle {
    var fillsWidth = true

    func makeBody(configuration: Configuration) -> some View {
        HUDButtonFace(kind: .glass, fillsWidth: fillsWidth, isPressed: configuration.isPressed) {
            configuration.label
        }
    }
}

private struct HUDButtonFace<Content: View>: View {
    enum Kind { case primary, secondary, glass }

    let kind: Kind
    let fillsWidth: Bool
    let isPressed: Bool
    @ViewBuilder let content: Content
    @Environment(\.hudPalette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        face
            .opacity(isEnabled ? (isPressed ? 0.8 : 1) : 0.45)
            .contentShape(.capsule)
    }

    @ViewBuilder
    private var face: some View {
        switch kind {
        case .primary:
            sized(minHeight: 50)
                .foregroundStyle(palette.onAccent)
                .background(palette.accent, in: .capsule)
        case .secondary:
            sized(minHeight: HUDTheme.minTouch)
                .foregroundStyle(palette.textPrimary)
                .background(palette.surfaceHi, in: .capsule)
                .overlay { Capsule().strokeBorder(palette.hairline, lineWidth: 1) }
        case .glass:
            sized(minHeight: HUDTheme.minTouch)
                .foregroundStyle(palette.textPrimary)
                .hudGlassControl()
        }
    }

    private func sized(minHeight: CGFloat) -> some View {
        content
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 18)
            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: minHeight)
    }
}

private struct HUDGlassControl: ViewModifier {
    @Environment(\.hudPalette) private var palette

    func body(content: Content) -> some View {
        if palette.opaqueControls {
            content
                .background(palette.surfaceHi, in: .capsule)
                .overlay { Capsule().strokeBorder(palette.hairline, lineWidth: 1) }
        } else {
            content.glassEffect(.regular.interactive(), in: .capsule)
        }
    }
}

extension View {
    /// Liquid Glass capsule for a control, or an opaque capsule when transparency is reduced.
    func hudGlassControl() -> some View { modifier(HUDGlassControl()) }
}

/// Destructive label: red symbol, readable text (small red text fails contrast).
struct HUDDestructiveLabel: View {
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
            Image(systemName: systemImage).foregroundStyle(palette.crit)
        }
    }
}
