// AppDelegate.swift (WP6). BLE state restoration launch, notification delegate, CarPlay scene config (flagged).
import UIKit
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        if launchOptions?[.bluetoothCentrals] != nil {
            // Relaunched by iOS for a Bluetooth event: recreate the session so CoreBluetooth can restore state.
            // startSession is gated (nothing starts while diagnostics own the adapter) and picks the
            // read-only Consult II session when the vehicle protocol is Nissan Consult II.
            Task { @MainActor in
                if AppModel.shared.settings.transport == .bluetooth { AppModel.shared.startSession() }
            }
        }
        return true
    }

    /// Fixed Dashboard direction (PLAN 12.3). Windows of other scenes, such as CarPlay, are never narrowed.
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        if let role = window?.windowScene?.session.role, role != .windowApplication { return .allButUpsideDown }
        return OrientationController.shared.mask
    }

    #if CARPLAY_DRIVING_TASK
    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if connectingSceneSession.role == .carTemplateApplication {
            let config = UISceneConfiguration(name: "CarPlay", sessionRole: connectingSceneSession.role)
            config.delegateClass = CarPlaySceneDelegate.self
            return config
        }
        return UISceneConfiguration(name: "Default", sessionRole: connectingSceneSession.role)
    }
    #endif

    // Show alerts while the app is in the foreground too.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        // AlertNotifier plays its own beep in the foreground; avoid a duplicate system sound.
        [.banner, .list]
    }
}
