// ScreenAwakeController.swift (WP6). isIdleTimerDisabled = keepAwake && polling && foreground.
import UIKit

@MainActor final class ScreenAwakeController {
    init() {}

    func update(keepAwake: Bool, polling: Bool, foreground: Bool) {
        let want = keepAwake && polling && foreground
        if UIApplication.shared.isIdleTimerDisabled != want {
            UIApplication.shared.isIdleTimerDisabled = want
        }
    }
}
