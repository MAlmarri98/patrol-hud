// CarPlaySceneDelegate.swift (WP8). Only compiled with PATROL_CARPLAY=YES.
// Declared dynamically by AppDelegate (role .carTemplateApplication). The app may launch only on the CarPlay
// screen; CarPlayCoordinator.attach starts the session if it is idle.
#if CARPLAY_DRIVING_TASK
import UIKit
import CarPlay

final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        CarPlayCoordinator.shared.attach(interfaceController)
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        CarPlayCoordinator.shared.detach(interfaceController)
    }
}
#endif
