// RootView.swift (WP5). Tab shell: Dashboard | Trips | Faults | Diagnostics | Settings.
// Resolves the palette (night / high contrast / reduce transparency) and applies the brightness dim overlay.
import SwiftUI
import UIKit
import VehicleState

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @AppStorage("hud.dim") private var dim: Double = 1.0
    @AppStorage("hud.highContrast") private var highContrast = false
    @State private var screenDark = RootView.isScreenDark()

    var body: some View {
        let night = isNight
        let palette = HUDPalette.make(
            night: night, highContrast: highContrast || contrast == .increased,
            reduceTransparency: reduceTransparency)

        TabView {
            Tab("Dashboard", systemImage: "gauge.with.dots.needle.67percent") { DashboardView() }
            Tab("Trips", systemImage: "road.lanes") { TripListView() }
            Tab("Faults", systemImage: "exclamationmark.triangle") { FaultCodesView() }
            Tab("Diagnostics", systemImage: "waveform.path.ecg") { DiagnosticsView() }
            Tab("Settings", systemImage: "gearshape") { SettingsView() }
        }
        .environment(\.hudPalette, palette)
        .tint(palette.accent)
        .preferredColorScheme(.dark)
        .overlay {
            // Brightness dim (20-100%). Black overlay, never blocks touches.
            Color.black
                .opacity(1 - min(max(dim, 0.2), 1))
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIScreen.brightnessDidChangeNotification)) { _ in
            screenDark = RootView.isScreenDark()
        }
    }

    /// Night: forced on, or auto when the screen brightness is low (the app is always dark, so system
    /// appearance carries no signal).
    private var isNight: Bool {
        switch model.settings.nightMode {
        case .on: true
        case .off: false
        case .auto: screenDark
        }
    }

    private static func isScreenDark() -> Bool {
        UIScreen.main.brightness < 0.25
    }
}
