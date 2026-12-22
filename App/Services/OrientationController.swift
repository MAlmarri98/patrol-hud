// OrientationController.swift (PLAN 12.3). Applies the Dashboard screen direction to the phone window.
// The rules are in PatrolCore (OrientationPlan). A fixed direction needs a narrow mask, which also works with
// rotation lock on. Nothing here runs when the phone simply turns.
import Observation
import UIKit
import VehicleState

@MainActor
@Observable
final class OrientationController {
    static let shared = OrientationController()

    enum Notice { case offerTurnRound, refused }

    private(set) var notice: Notice?

    /// Last applied mask; nil until the first apply.
    @ObservationIgnored private var storedMask: UIInterfaceOrientationMask?
    @ObservationIgnored private var isDashboardActive = true
    /// A narrow mask was applied and the screen has not yet been handed back to the phone's own direction.
    @ObservationIgnored private var releasing = false
    /// Put back when iOS refuses a choice.
    @ObservationIgnored private var lastWorking: DashboardOrientation
    @ObservationIgnored private var check: Task<Void, Never>?
    @ObservationIgnored private var noticeTimer: Task<Void, Never>?

    /// Why the plan is applied: decides what a success or a refusal shows.
    private enum Cause { case choice, turnRound, system }

    private init() {
        lastWorking = AppModel.shared.settings.dashboardOrientation
        // Without this `UIDevice.orientation` stays unknown.
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
    }

    var setting: DashboardOrientation { AppModel.shared.settings.dashboardOrientation }

    /// Before the first apply it follows the saved setting, so the first frame already has the right direction.
    var mask: UIInterfaceOrientationMask {
        storedMask ?? Self.mask(OrientationPlan.make(setting, dashboardActive: isDashboardActive, actual: .portrait,
                                                     deviceIsSideways: false, releasing: false).allowed)
    }

    func choose(_ mode: DashboardOrientation.Mode) {
        save(setting.choosing(mode))
        guard isDashboardActive else { return }
        setNotice(nil)
        apply(.choice)
    }

    func turnRound() {
        // Off the Dashboard the screen may show another side, so the saved one is turned.
        let actual = isDashboardActive ? activeScene.map(Self.actual) : nil
        save(setting.turnedRound(from: actual))
        guard isDashboardActive else { return }
        setNotice(nil)
        apply(.turnRound)
    }

    func setDashboardActive(_ active: Bool) {
        guard active != isDashboardActive else { return }
        isDashboardActive = active
        if !active { setNotice(nil) }
        apply(.system)
    }

    func sceneDidActivate() { apply(.system) }

    func dismissNotice() { setNotice(nil) }

    // MARK: Apply

    /// `requesting` false: only the mask, used to put a setting back without a second refusal.
    private func apply(_ cause: Cause, requesting: Bool = true) {
        check?.cancel()
        check = nil
        // Not active: nothing changes now, the next `sceneDidActivate()` applies it.
        guard let scene = activeScene else { return }
        let plan = OrientationPlan.make(setting, dashboardActive: isDashboardActive, actual: Self.actual(scene),
                                        deviceIsSideways: UIDevice.current.orientation.isLandscape,
                                        releasing: releasing)
        let isNarrow = !Self.allowsAll(plan)
        if isNarrow { releasing = true } else if plan.request == nil { releasing = false }

        storedMask = Self.mask(plan.allowed)
        updateViewControllers(of: scene)

        guard requesting else { return }
        guard let request = plan.request else {
            succeeded(cause)
            return
        }
        // A refusal is decided by the check below: the new mask alone can turn the screen, so an early error is
        // not final. The handler may run off the main actor, hence no isolation.
        let ignoreError: @Sendable (any Error) -> Void = { _ in }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: Self.mask(request)), errorHandler: ignoreError)
        check = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.verify(plan, cause: cause)
        }
    }

    private func verify(_ plan: OrientationPlan, cause: Cause) {
        check = nil
        // Left the app meanwhile: the next activation applies again.
        guard let scene = activeScene, let request = plan.request else { return }
        let actual = Self.actual(scene)
        let isNarrow = !Self.allowsAll(plan)
        if request.contains(actual) || (isNarrow && plan.allowed.contains(actual)) {
            if !isNarrow { releasing = false }
            succeeded(cause)
        } else if cause != .system, isDashboardActive {
            save(lastWorking)
            apply(.system, requesting: false)
            setNotice(.refused)
        }
    }

    private func succeeded(_ cause: Cause) {
        guard isDashboardActive else { return }
        lastWorking = setting
        if cause == .choice, setting.mode == .sideways { setNotice(.offerTurnRound) }
    }

    private func save(_ new: DashboardOrientation) {
        guard new != setting else { return }
        AppModel.shared.settings.dashboardOrientation = new
    }

    private func setNotice(_ new: Notice?) {
        noticeTimer?.cancel()
        noticeTimer = nil
        if notice != new { notice = new }
        guard let new else { return }
        if new == .offerTurnRound, UIAccessibility.isVoiceOverRunning { return }
        let seconds = new == .refused ? 4 : 6
        noticeTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    // MARK: UIKit

    /// The phone window's scene while it is in front; never the CarPlay scene.
    private var activeScene: UIWindowScene? {
        UIApplication.shared.connectedScenes.lazy
            .compactMap { $0 as? UIWindowScene }
            .first { $0.session.role == .windowApplication && $0.activationState == .foregroundActive }
    }

    private func updateViewControllers(of scene: UIWindowScene) {
        for window in scene.windows {
            var controller = window.rootViewController
            while let current = controller {
                current.setNeedsUpdateOfSupportedInterfaceOrientations()
                controller = current.presentedViewController
            }
        }
    }

    private static func actual(_ scene: UIWindowScene) -> ScreenOrientation {
        switch scene.effectiveGeometry.interfaceOrientation {
        case .landscapeLeft: .landscape(.left)
        case .landscapeRight: .landscape(.right)
        default: .portrait
        }
    }

    private static func allowsAll(_ plan: OrientationPlan) -> Bool {
        plan.allowed.contains(.portrait) && plan.allowed.contains(where: \.isLandscape)
    }

    private static func mask(_ orientations: Set<ScreenOrientation>) -> UIInterfaceOrientationMask {
        var mask: UIInterfaceOrientationMask = []
        for orientation in orientations {
            switch orientation {
            case .portrait: mask.insert(.portrait)
            case .landscape(.left): mask.insert(.landscapeLeft)
            case .landscape(.right): mask.insert(.landscapeRight)
            }
        }
        return mask
    }
}
