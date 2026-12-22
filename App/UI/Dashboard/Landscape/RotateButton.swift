// RotateButton.swift (DESIGN 16.5). Turns the dashboard on tap; touch and hold offers the three directions.
import SwiftUI
import VehicleState

struct RotateButton: View {
    /// How the dashboard is shown now.
    var landscape: Bool
    /// Called before each turn asked for with the button.
    var onTurn: () -> Void = {}

    @Environment(\.hudPalette) private var palette

    var body: some View {
        let setting = OrientationController.shared.setting
        Menu {
            Picker("Direction", selection: Binding(get: { setting.mode }, set: { choose($0) })) {
                ForEach(DashboardOrientation.Mode.allCases, id: \.self) { mode in
                    Text(Self.name(mode)).tag(mode)
                }
            }
            .pickerStyle(.inline)
        } label: {
            face(isFixed: setting.mode != .automatic)
        } primaryAction: {
            turn()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(landscape ? "Turn screen upright" : "Turn screen sideways")
        .accessibilityValue(setting.mode == .automatic ? "Direction: Automatic" : "\(Self.name(setting.mode)), fixed")
        .accessibilityAction { turn() }
        .accessibilityAction(named: "Automatic") { choose(.automatic) }
        .accessibilityAction(named: "Upright") { choose(.upright) }
        .accessibilityAction(named: "Sideways") { choose(.sideways) }
        .accessibilityShowsLargeContentViewer {
            Label(landscape ? "Turn upright" : "Turn sideways", systemImage: symbol)
        }
    }

    private var symbol: String { landscape ? "iphone" : "iphone.landscape" }

    @ViewBuilder
    private func face(isFixed: Bool) -> some View {
        let icon = Image(systemName: symbol)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(palette.textSecondary)
            .frame(width: HUDTheme.minTouch, height: HUDTheme.minTouch)
            .overlay(alignment: .bottomTrailing) {
                if isFixed {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(palette.accent)
                        .padding(8)
                }
            }
            .contentShape(Rectangle())
        if landscape { icon.hudGlassControl() } else { icon }
    }

    private func turn() { choose(landscape ? .upright : .sideways) }

    private func choose(_ mode: DashboardOrientation.Mode) {
        onTurn()
        OrientationController.shared.choose(mode)
    }

    private static func name(_ mode: DashboardOrientation.Mode) -> String {
        switch mode {
        case .automatic: "Automatic"
        case .upright: "Upright"
        case .sideways: "Sideways"
        }
    }
}
