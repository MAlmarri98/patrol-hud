// CarPlayCoordinator.swift (WP8). SnapshotSink; RefreshGate(10 s) for every template update (never bypassed).
// Long-lived singleton: AppModel holds sinks strongly and has no removal API, so the coordinator is registered
// once and attaches / detaches the CPInterfaceController as CarPlay connects and disconnects.
// Also marks the alert notification category `.allowInCarPlay` (flag-on builds only).
#if CARPLAY_DRIVING_TASK
import CarPlay
import UserNotifications
import PIDDecoding
import ELM327
import VehicleState

@MainActor final class CarPlayCoordinator: SnapshotSink {
    static let shared = CarPlayCoordinator()

    private var gate = RefreshGate(minInterval: .seconds(10))
    private weak var interfaceController: CPInterfaceController?
    private var root: CPTabBarTemplate?
    private var detail: (id: CarPlayGridID, template: CPListTemplate)?
    private var latest: VehicleSnapshot?
    private var dtcs: [DTC]?
    private var dtcReadStarted = false
    private var isRegistered = false

    private init() {}

    private var model: AppModel { AppModel.shared }
    private var profile: EngineProfile { model.settings.engine }
    private var scale: CGFloat {
        let s = interfaceController?.carTraitCollection.displayScale ?? 2
        return s > 0 ? s : 2
    }

    // MARK: Scene lifecycle

    func attach(_ controller: CPInterfaceController) {
        interfaceController = controller
        if !isRegistered {
            model.addSink(self)
            isRegistered = true
            registerCarPlayNotificationCategory()
        }
        // The app may launch only on the CarPlay screen: start the session if nothing is running.
        // startSession is gated (Consult II mode / diagnostics owning the adapter: no start).
        if model.sessionState == .idle {
            model.startSession()
        }
        let snapshot = latest ?? model.snapshot
        let tabBar = CarPlayTemplateBuilder.root(for: snapshot, profile: profile, dtcs: dtcs, scale: scale,
                                                 onSelect: { [weak self] id in self?.showDetail(id) })
        root = tabBar
        detail = nil
        controller.setRootTemplate(tabBar, animated: false, completion: nil)
        // The initial build counts as an update: the next refresh is at least 10 s away.
        _ = gate.allow(now: Date())
    }

    func detach(_ controller: CPInterfaceController) {
        guard interfaceController === controller || interfaceController == nil else { return }
        interfaceController = nil
        root = nil
        detail = nil
        dtcReadStarted = false
        // The phone session keeps running (the driver may still use the HUD); nothing else to tear down.
    }

    // MARK: SnapshotSink

    func publish(_ snapshot: VehicleSnapshot, transitions: [AlertTransition]) {
        latest = snapshot
        guard interfaceController != nil, root != nil else { return }
        readFaultCodesOnceIfConnected(snapshot)
        // 10 s refresh floor for every template update. Alerts do not bypass it (notifications cover urgency).
        guard gate.allow(now: Date()) else { return }
        refresh(with: snapshot)
    }

    // MARK: Updates (in place, no root replacement)

    private func refresh(with s: VehicleSnapshot) {
        guard let root else { return }
        let profile = profile
        let scale = scale
        for template in root.templates {
            switch (template.userInfo as? String) ?? "" {
            case CarPlayTemplateBuilder.engineTag:
                (template as? CPGridTemplate)?.updateGridButtons(
                    CarPlayTemplateBuilder.gridButtons(for: s, profile: profile, scale: scale,
                                                       onSelect: { [weak self] id in self?.showDetail(id) }))
            case CarPlayTemplateBuilder.statusTag:
                (template as? CPListTemplate)?.updateSections(
                    CarPlayTemplateBuilder.statusSections(for: s, profile: profile, scale: scale))
            case CarPlayTemplateBuilder.faultsTag:
                (template as? CPListTemplate)?.updateSections(
                    CarPlayTemplateBuilder.faultSections(for: s, dtcs: dtcs,
                                                         consultMode: model.settings.usesConsultSession))
            default:
                break
            }
        }
        if let detail {
            if interfaceController?.topTemplate === detail.template {
                detail.template.updateSections(CarPlayTemplateBuilder.detailSections(detail.id, for: s, profile: profile))
            } else {
                self.detail = nil
            }
        }
    }

    /// Grid tap: push one detail list. Depth stays <= 2 (never push from a pushed template).
    private func showDetail(_ id: CarPlayGridID) {
        guard let controller = interfaceController else { return }
        guard controller.templates.count <= 1 else { return }
        let s = latest ?? model.snapshot
        let template = CarPlayTemplateBuilder.detailTemplate(id, for: s, profile: profile)
        detail = (id, template)
        controller.pushTemplate(template, animated: true, completion: nil)
    }

    // MARK: Faults (read-only)

    /// One read-only DTC read (modes 03 / 07) per CarPlay connection once the adapter is up. Never clears.
    private func readFaultCodesOnceIfConnected(_ s: VehicleSnapshot) {
        // Consult II mode never sends service 03/07 (readDTCs would refuse anyway).
        guard !model.settings.usesConsultSession else { return }
        guard !dtcReadStarted, s.connection == .connected || s.connection == .polling else { return }
        dtcReadStarted = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                self.dtcs = try await self.model.readDTCs()
            } catch {
                self.dtcs = nil // stays "not read"; retried on the next CarPlay connection
            }
            // Shown on the next gated refresh; no out-of-band template update.
        }
    }

    // MARK: Notifications

    /// Adds `.allowInCarPlay` to the alert category (AlertNotifier.categoryID), keeping other categories.
    private func registerCarPlayNotificationCategory() {
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            var categories = await center.notificationCategories()
            let existing = categories.first { $0.identifier == AlertNotifier.categoryID }
            if let existing { categories.remove(existing) }
            let category = UNNotificationCategory(
                identifier: AlertNotifier.categoryID,
                actions: existing?.actions ?? [],
                intentIdentifiers: existing?.intentIdentifiers ?? [],
                options: (existing?.options ?? []).union(.allowInCarPlay))
            categories.insert(category)
            center.setNotificationCategories(categories)
        }
    }
}
#endif
