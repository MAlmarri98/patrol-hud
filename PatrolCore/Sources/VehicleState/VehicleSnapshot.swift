// VehicleSnapshot.swift (WP3). Snapshot of everything the UI shows, and the reducer that builds it.
import Foundation
import PIDDecoding
import ELM327

public struct VehicleSnapshot: Sendable, Equatable, Codable {
    public var readings: [MetricKey: Reading]
    public var engine: EngineStatus
    public var connection: ConnectionStatus
    public var alerts: [ActiveAlert]
    public var maxAlert: AlertLevel
    public var updated: Date

    /// `updated` defaults to `.distantPast` so an empty placeholder snapshot can be built without a clock.
    public init(readings: [MetricKey: Reading] = [:], engine: EngineStatus = .unknown,
                connection: ConnectionStatus = .disconnected, alerts: [ActiveAlert] = [],
                maxAlert: AlertLevel = .none, updated: Date = .distantPast) {
        self.readings = readings
        self.engine = engine
        self.connection = connection
        self.alerts = alerts
        self.maxAlert = maxAlert
        self.updated = updated
    }

    /// `.missing` if absent.
    public func reading(_ k: MetricKey) -> Reading {
        readings[k] ?? .missing
    }
}

/// Builds `VehicleSnapshot`s from `SessionEvent`s. Never invents a value: a reading is `.fresh` only while
/// its last real sample is younger than the poll class's stale limit and the session is polling.
public struct VehicleStateReducer: Sendable {
    /// Engine counts as running at or above this rpm (fresh sample only).
    public static let runningRPM: Double = 300
    /// Used when `staleAfter` has no entry for a poll class.
    public static let fallbackStaleAfter: Duration = .seconds(10)

    private enum Entry: Sendable, Equatable {
        /// Last real sample, still eligible to be fresh.
        case value(Double, Date)
        /// The value was invalidated (session left `.polling`); only the date is kept.
        case invalidated(Date)
        case unsupported
    }

    private let staleAfter: [PollClass: Duration]
    private var entries: [MetricKey: Entry] = [:]
    private var state: SessionState = .idle
    private var customPollClasses: [UUID: PollClass] = [:]
    /// Last barometric reading (kPa); nil until PID 0133 has answered. Used to derive boost.
    private var lastBaroKPa: Double?

    /// When true, `.polling` is reported as `ConnectionStatus.demo` (simulated transport).
    public var isDemo: Bool = false
    /// Consult II mode: while polling, a value keeps its last good reading (shown as `.fresh`) however old it
    /// is, so late / round-robin values never flicker to "--". It still becomes "--" when the session leaves
    /// `.polling` (stop / disconnect), and keys never sampled stay missing. Standard OBD keeps `false`.
    public var holdsLastValue: Bool = false
    /// Replaces the stale limit of coolant only, while it is read less often (acceleration test). nil = class limit.
    public var coolantStaleAfter: Duration?

    public init(staleAfter: [PollClass: Duration] = [
        .fast: .seconds(2), .medium: .seconds(3), .slow: .seconds(10), .verySlow: .seconds(15),
    ]) {
        self.staleAfter = staleAfter
    }

    /// Tells the reducer the poll class of each custom PID (unknown custom keys default to `.slow`).
    public mutating func update(customPIDs: [CustomPID]) {
        var map: [UUID: PollClass] = [:]
        for c in customPIDs { map[c.id] = c.pollClass }
        customPollClasses = map
    }

    /// The current session state as last applied.
    public var sessionState: SessionState { state }

    /// Samples, unsupported, state.
    public mutating func apply(_ e: SessionEvent) {
        switch e {
        case .sample(let s):
            guard s.value.isFinite else { return }
            entries[s.key] = .value(s.value, s.date)
            if s.key == .standard(.baro) { lastBaroKPa = s.value }
        case .unsupported(let key):
            entries[key] = .unsupported
        case .state(let newState):
            state = newState
            if newState != .polling {
                // No values survive a disconnect / reconnect: everything becomes stale ("--").
                for (key, entry) in entries {
                    if case .value(_, let date) = entry { entries[key] = .invalidated(date) }
                }
            }
            if newState == .discovering {
                // A new discovery decides support again.
                entries = entries.filter { $0.value != .unsupported }
            }
        case .diagnostics, .protocolLearned, .log:
            break
        }
    }

    /// Recomputes staleness at `now`.
    public func snapshot(now: Date, alerts: [ActiveAlert]) -> VehicleSnapshot {
        let polling = state == .polling
        var readings: [MetricKey: Reading] = [:]
        for (key, entry) in entries {
            switch entry {
            case .unsupported:
                readings[key] = Reading(value: nil, date: nil, status: .unsupported)
            case .invalidated(let date):
                readings[key] = Reading(value: nil, date: date, status: .stale)
            case .value(let raw, let date):
                // Boost arrives as raw MAP kPa (PID 010B); convert to bar relative to the barometric reading.
                let v: Double
                if key == .standard(.boost) {
                    guard let bar = BoostCalculator.boostBar(mapKPa: raw, baroKPa: lastBaroKPa) else { continue }
                    v = bar
                } else {
                    v = raw
                }
                if polling && (holdsLastValue || isFresh(date: date, key: key, now: now)) {
                    readings[key] = Reading(value: v, date: date, status: .fresh)
                } else {
                    readings[key] = Reading(value: nil, date: date, status: .stale)
                }
            }
        }
        return VehicleSnapshot(
            readings: readings,
            engine: Self.engineStatus(readings[.standard(.rpm)] ?? .missing),
            connection: connectionStatus,
            alerts: alerts,
            maxAlert: alerts.map(\.level).max() ?? .none,
            updated: now)
    }

    /// Connection status derived from the session state.
    public var connectionStatus: ConnectionStatus {
        switch state {
        case .idle, .unavailable:
            return .disconnected
        case .connecting, .initializing, .negotiating, .discovering, .reconnecting:
            return .connecting
        case .waitingForECU:
            return .connected
        case .polling:
            return isDemo ? .demo : .polling
        }
    }

    /// running: fresh rpm >= 300; off: fresh rpm < 300; otherwise unknown.
    public static func engineStatus(_ rpm: Reading) -> EngineStatus {
        guard rpm.status == .fresh, let v = rpm.value, v.isFinite else { return .unknown }
        return v >= runningRPM ? .running : .off
    }

    public func pollClass(for key: MetricKey) -> PollClass {
        switch key {
        case .standard(let id): return StandardPIDs.spec(id).pollClass
        case .custom(let id): return customPollClasses[id] ?? .slow
        }
    }

    private func isFresh(date: Date, key: MetricKey, now: Date) -> Bool {
        let override = key == .standard(.coolant) ? coolantStaleAfter : nil
        let limit = (override ?? staleAfter[pollClass(for: key)] ?? Self.fallbackStaleAfter).timeInterval
        return now.timeIntervalSince(date) < limit
    }
}
