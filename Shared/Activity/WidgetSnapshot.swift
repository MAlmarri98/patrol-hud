// WidgetSnapshot.swift (WP7). Written by the app (SharedSnapshotWriter), read by LastReadingsWidget.
import Foundation
import PIDDecoding
import VehicleState

struct WidgetSnapshot: Codable, Sendable, Equatable {
    var coolant: Double?
    var voltage: Double?
    var rpm: Double?
    var speed: Double?
    var alertLevel: AlertLevel
    /// Time of the newest real sample in this snapshot (shown as an absolute "As of HH:mm").
    var updated: Date
    // WP7 additions. Optional with defaults so the memberwise init and older files stay compatible.
    var engine: EngineStatus? = nil
    var coolantLevel: AlertLevel? = nil
    var voltageLevel: AlertLevel? = nil
}

extension WidgetSnapshot {
    /// Builds a snapshot from fresh readings only (never stale or invented values).
    /// Returns nil when nothing is fresh: the caller should keep the previous file instead of
    /// overwriting the last known readings with "--" (e.g. at session end after values went stale).
    static func make(from s: VehicleSnapshot) -> WidgetSnapshot? {
        let keys: [MetricID] = [.coolant, .voltage, .rpm, .speed]
        let fresh = keys.map { s.reading(.standard($0)) }.filter { $0.status == .fresh && $0.value != nil }
        guard !fresh.isEmpty else { return nil }
        let newest = fresh.compactMap(\.date).max() ?? s.updated
        return WidgetSnapshot(
            coolant: ActivityDisplay.freshValue(s, .coolant),
            voltage: ActivityDisplay.freshValue(s, .voltage),
            rpm: ActivityDisplay.freshValue(s, .rpm),
            speed: ActivityDisplay.freshValue(s, .speed),
            alertLevel: ActivityDisplay.maxLevel(s),
            updated: newest,
            engine: s.engine,
            coolantLevel: ActivityDisplay.level(for: .standard(.coolant), in: s.alerts),
            voltageLevel: ActivityDisplay.level(for: .standard(.voltage), in: s.alerts))
    }

    /// Readings older than this are dimmed with a "Stale" tag in the widget (DESIGN 13).
    static let staleAfter: TimeInterval = 10 * 60

    func isOld(at now: Date) -> Bool { now.timeIntervalSince(updated) > Self.staleAfter }

    /// Default JSON strategies on purpose, so a plain JSONEncoder/JSONDecoder elsewhere stays compatible.
    func encoded() throws -> Data { try JSONEncoder().encode(self) }
    static func decode(_ data: Data) -> WidgetSnapshot? { try? JSONDecoder().decode(WidgetSnapshot.self, from: data) }
}
