// Throttles.swift (WP3). Publish gates for Live Activity / widget (ChangeThrottle) and CarPlay (RefreshGate).
import Foundation
import PIDDecoding

/// Publish only on meaningful change. LA: min 5 s, heartbeat 60 s, coolant 2 °C, voltage 0.2 V;
/// an alert / engine / connection change bypasses minInterval.
///
/// Rules, in order: the first snapshot publishes. A change of connection, engine, maxAlert or the set of
/// active alerts (rule id + level) publishes immediately. Otherwise nothing publishes before `minInterval`;
/// after it, a snapshot publishes when `heartbeat` has elapsed, when a `deltas` metric changed freshness
/// (fresh <-> not fresh), or when a fresh `deltas` metric moved by at least its delta since the last
/// *published* snapshot.
public struct ChangeThrottle: Sendable {
    private let minInterval: Duration
    private let heartbeat: Duration
    private let deltas: [MetricKey: Double]
    private var lastPublished: (snapshot: VehicleSnapshot, at: Date)?

    public init(minInterval: Duration, heartbeat: Duration, deltas: [MetricKey: Double]) {
        self.minInterval = minInterval
        self.heartbeat = heartbeat
        self.deltas = deltas
    }

    public mutating func shouldPublish(_ s: VehicleSnapshot, now: Date) -> Bool {
        guard let last = lastPublished else { return publish(s, now) }
        if Self.structuralChange(last.snapshot, s) { return publish(s, now) }
        let elapsed = now.timeIntervalSince(last.at)
        guard elapsed >= minInterval.timeInterval else { return false }
        if elapsed >= heartbeat.timeInterval { return publish(s, now) }
        for (key, delta) in deltas {
            let old = last.snapshot.reading(key)
            let new = s.reading(key)
            let oldFresh = old.status == .fresh && old.value != nil
            let newFresh = new.status == .fresh && new.value != nil
            if oldFresh != newFresh { return publish(s, now) }
            if let a = old.value, let b = new.value, oldFresh, abs(b - a) >= delta { return publish(s, now) }
        }
        return false
    }

    /// Forgets the last published snapshot (next call publishes).
    public mutating func reset() {
        lastPublished = nil
    }

    private mutating func publish(_ s: VehicleSnapshot, _ now: Date) -> Bool {
        lastPublished = (s, now)
        return true
    }

    private static func structuralChange(_ a: VehicleSnapshot, _ b: VehicleSnapshot) -> Bool {
        if a.connection != b.connection || a.engine != b.engine || a.maxAlert != b.maxAlert { return true }
        let ka = a.alerts.map { "\($0.id.uuidString):\($0.level.rawValue)" }.sorted()
        let kb = b.alerts.map { "\($0.id.uuidString):\($0.level.rawValue)" }.sorted()
        return ka != kb
    }
}

/// CarPlay: 10 s, never bypassed. If the clock moves backwards the gate re-arms from the new time.
public struct RefreshGate: Sendable {
    private let minInterval: Duration
    private var last: Date?

    public init(minInterval: Duration) {
        self.minInterval = minInterval
    }

    public mutating func allow(now: Date) -> Bool {
        guard let last else {
            self.last = now
            return true
        }
        let elapsed = now.timeIntervalSince(last)
        if elapsed < 0 {
            self.last = now
            return false
        }
        guard elapsed >= minInterval.timeInterval else { return false }
        self.last = now
        return true
    }
}
