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
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab: AppTab = .dashboard
    @State private var screenDark = RootView.isScreenDark()

    var body: some View {
        let night = isNight
        let palette = HUDPalette.make(
            night: night, highContrast: highContrast || contrast == .increased,
            reduceTransparency: reduceTransparency)

        TabView(selection: $tab) {
            Tab("Dashboard", systemImage: "gauge.with.dots.needle.67percent", value: AppTab.dashboard) {
                DashboardView(openTab: { tab = $0 })
            }
            Tab("Trips", systemImage: "road.lanes", value: AppTab.trips) { TripListView() }
            Tab("Faults", systemImage: "exclamationmark.triangle", value: AppTab.faults) { FaultCodesView() }
            Tab("Diagnostics", systemImage: "waveform.path.ecg", value: AppTab.diagnostics) { DiagnosticsView() }
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) { SettingsView() }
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
        // Not onDisappear: sheets and covers can trigger it too.
        .onChange(of: tab) { OrientationController.shared.setDashboardActive(tab == .dashboard) }
        .onChange(of: scenePhase, initial: true) {
            if scenePhase == .active { OrientationController.shared.sceneDidActivate() }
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
