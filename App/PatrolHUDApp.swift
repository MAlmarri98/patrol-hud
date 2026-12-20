// PatrolHUDApp.swift (WP6). @main entry, root scene, scenePhase handling.
import SwiftUI

@main
struct PatrolHUDApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(AppModel.shared)
                .task { AppModel.shared.applyLaunchOptions(LaunchOptions.current) }
        }
        .onChange(of: scenePhase) { _, phase in
            Task { @MainActor in AppModel.shared.setForeground(phase == .active) }
        }
    }
}
