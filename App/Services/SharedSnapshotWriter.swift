// SharedSnapshotWriter.swift (WP6). WidgetSnapshot to the App Group (<= 1/60 s) + widget reloads (<= 1/15 min).
import Foundation
import WidgetKit
import VehicleState

@MainActor final class SharedSnapshotWriter: SnapshotSink {
    static let widgetKind = "LastReadingsWidget"
    static let writeInterval: TimeInterval = 60
    static let reloadInterval: TimeInterval = 15 * 60

    private var lastWrite: Date?
    private var lastReload: Date?

    init() {}

    func publish(_ snapshot: VehicleSnapshot, transitions: [AlertTransition]) {
        flush(snapshot, force: false)
    }

    /// Forces a write + reload at session end.
    func sessionEnded(_ snapshot: VehicleSnapshot) {
        flush(snapshot, force: true)
    }

    private func flush(_ snapshot: VehicleSnapshot, force: Bool) {
        let now = Date.now
        if !force, let last = lastWrite, now.timeIntervalSince(last) < Self.writeInterval { return }
        // nil = nothing fresh: keep the previous file rather than overwrite last known readings with "--".
        guard let widget = WidgetSnapshot.make(from: snapshot) else { return }
        // The group may be unavailable (sideloaded with a rewritten id): then just skip.
        guard AppGroup.writeSnapshot(widget) else { return }
        lastWrite = now
        if force || lastReload.map({ now.timeIntervalSince($0) >= Self.reloadInterval }) ?? true {
            lastReload = now
            WidgetCenter.shared.reloadTimelines(ofKind: Self.widgetKind)
        }
    }
}
