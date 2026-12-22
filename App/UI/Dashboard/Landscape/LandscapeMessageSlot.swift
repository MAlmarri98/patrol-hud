// LandscapeMessageSlot.swift (DESIGN 16.6). The one message shown sideways: vehicle alert, connection text or turn notice.
import SwiftUI
import PIDDecoding
import VehicleState

enum LandscapeMessage {
    case alert(ActiveAlert, MetricInfo)
    /// The corner capsule has room for its symbol only, so its words go here.
    case connection(ConnectionBanner.Desc)
    case turnRound
    case refused

    /// Changes only when another message takes over, so live values and countdowns do not animate.
    var id: String {
        switch self {
        case .alert: "alert"
        case .connection: "connection"
        case .turnRound: "turnRound"
        case .refused: "refused"
        }
    }
}

struct LandscapeMessageSlot: View {
    var message: LandscapeMessage
    var onMute: () -> Void
    /// Page 1: fills the fixed height its narrow column gives it, two lines at most.
    var compact = false

    @Environment(\.hudPalette) private var palette

    var body: some View {
        Group {
            if compact { compactContent } else { content }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    @ViewBuilder
    private var compactContent: some View {
        switch message {
        case .alert(let alert, let info):
            AlertBanner(alert: alert, info: info, onAcknowledge: onMute, compact: true)
        case .connection(let desc):
            compactStrip(Text(desc.text).foregroundStyle(desc.tint(palette)))
        case .turnRound:
            Button {
                OrientationController.shared.turnRound()
            } label: {
                compactStrip(VStack(alignment: .leading, spacing: 0) {
                    Text("Upside down?").foregroundStyle(palette.textPrimary)
                    Text("Turn round").foregroundStyle(palette.accent)
                })
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Turn round")
            .accessibilityHint("Use if the screen is upside down")
        case .refused:
            compactStrip(Text("Could not turn the screen").foregroundStyle(palette.textPrimary))
        }
    }

    private func compactStrip<V: View>(_ text: V) -> some View {
        text
            .font(.system(size: 14, weight: .semibold).monospacedDigit())
            .lineLimit(2)
            .minimumScaleFactor(0.6)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(palette.surfaceHi, in: .rect(cornerRadius: HUDTheme.innerRadius, style: .continuous))
    }

    @ViewBuilder
    private var content: some View {
        switch message {
        case .alert(let alert, let info):
            AlertBanner(alert: alert, info: info, onAcknowledge: onMute)
        case .connection(let desc):
            strip(minHeight: 32) { words(desc.text, color: desc.tint(palette)) }
        case .turnRound:
            strip(minHeight: 44) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        words("Upside down?", color: palette.textPrimary).fixedSize()
                        Spacer(minLength: 0)
                        turnButton
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        words("Upside down?", color: palette.textPrimary)
                        turnButton
                    }
                }
            }
        case .refused:
            TurnRefusedStrip()
        }
    }

    private var turnButton: some View {
        Button {
            OrientationController.shared.turnRound()
        } label: {
            Text("Turn round")
                .font(.system(.footnote, weight: .semibold))
                .foregroundStyle(palette.accent)
                .fixedSize()
                .frame(minHeight: HUDTheme.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Use if the screen is upside down")
    }

    private func words(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(.footnote, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func strip<V: View>(minHeight: CGFloat, @ViewBuilder _ content: () -> V) -> some View {
        content().modifier(MessageStrip(minHeight: minHeight))
    }
}

/// iOS did not turn the screen. Also shown upright, below the status row.
struct TurnRefusedStrip: View {
    @Environment(\.hudPalette) private var palette

    var body: some View {
        Text("Could not turn the screen")
            .font(.system(.footnote, weight: .semibold))
            .foregroundStyle(palette.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .modifier(MessageStrip(minHeight: 32))
    }
}

private struct MessageStrip: ViewModifier {
    var minHeight: CGFloat
    @Environment(\.hudPalette) private var palette

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 10)
            .padding(.vertical, minHeight >= HUDTheme.minTouch ? 0 : 5)
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
            .background(palette.surfaceHi, in: .rect(cornerRadius: HUDTheme.innerRadius, style: .continuous))
    }
}
