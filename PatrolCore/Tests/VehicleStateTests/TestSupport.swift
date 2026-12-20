// TestSupport.swift (WP3 tests). Shared helpers.
import Foundation
import Testing
import PIDDecoding
import ELM327
@testable import VehicleState

let t0 = Date(timeIntervalSince1970: 1_800_000_000)   // 2027-01-15T08:00:00Z, whole second

func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }

let rpmKey = MetricKey.standard(.rpm)
let speedKey = MetricKey.standard(.speed)
let coolantKey = MetricKey.standard(.coolant)
let voltageKey = MetricKey.standard(.voltage)

func sample(_ key: MetricKey, _ value: Double, _ seconds: Double) -> Sample {
    Sample(key: key, value: value, date: at(seconds))
}

func snapshot(coolant: Double? = nil, voltage: Double? = nil, engine: EngineStatus = .running,
              connection: ConnectionStatus = .polling, alerts: [ActiveAlert] = [],
              now seconds: Double = 0) -> VehicleSnapshot {
    var readings: [MetricKey: Reading] = [:]
    if let coolant { readings[coolantKey] = Reading(value: coolant, date: at(seconds), status: .fresh) }
    if let voltage { readings[voltageKey] = Reading(value: voltage, date: at(seconds), status: .fresh) }
    return VehicleSnapshot(readings: readings, engine: engine, connection: connection, alerts: alerts,
                           maxAlert: alerts.map(\.level).max() ?? .none, updated: at(seconds))
}

func isRaised(_ t: AlertTransition) -> Bool { if case .raised = t { return true } else { return false } }
func isEscalated(_ t: AlertTransition) -> Bool { if case .escalated = t { return true } else { return false } }
func isCleared(_ t: AlertTransition) -> Bool { if case .cleared = t { return true } else { return false } }

// MARK: - Reference-type wrappers
// Swift Testing's #expect does not reliably accept calls to mutating methods on local values, so the
// stateful value types under test are driven through these small reference wrappers.

final class AlertBox {
    var inner: AlertEngine
    init(_ settings: AlertSettings) { inner = AlertEngine(settings: settings) }

    func evaluate(_ s: Sample, engine: EngineStatus) -> [AlertTransition] { inner.evaluate(s, engine: engine) }
    func update(settings: AlertSettings) -> [AlertTransition] { inner.update(settings: settings) }
    func engineChanged(_ e: EngineStatus) -> [AlertTransition] { inner.engineChanged(e) }
    var active: [ActiveAlert] { inner.active }
    var maxLevel: AlertLevel { inner.maxLevel }
    var currentSettings: AlertSettings { inner.currentSettings }

    /// Feeds `values` as consecutive one-second samples starting at `start`; returns every transition.
    @discardableResult
    func feed(_ key: MetricKey, _ values: [Double], engine st: EngineStatus = .running,
              from start: Double = 0) -> [AlertTransition] {
        var out: [AlertTransition] = []
        for (i, v) in values.enumerated() {
            out += inner.evaluate(sample(key, v, start + Double(i)), engine: st)
        }
        return out
    }
}

final class RecorderBox {
    var inner = TripRecorder()
    func apply(_ s: Sample, engine: EngineStatus, now: Date) -> TripEvent? { inner.apply(s, engine: engine, now: now) }
    func tick(engine: EngineStatus, now: Date) -> TripEvent? { inner.tick(engine: engine, now: now) }
    func forceEnd(now: Date) -> Trip? { inner.forceEnd(now: now) }
    var currentTrip: Trip? { inner.currentTrip }
}

final class ThrottleBox {
    var inner: ChangeThrottle
    init(_ t: ChangeThrottle) { inner = t }
    func shouldPublish(_ s: VehicleSnapshot, now: Date) -> Bool { inner.shouldPublish(s, now: now) }
    func reset() { inner.reset() }
}

final class GateBox {
    var inner: RefreshGate
    init(minInterval: Duration) { inner = RefreshGate(minInterval: minInterval) }
    func allow(now: Date) -> Bool { inner.allow(now: now) }
}

final class NotifyBox {
    var inner: RenotifyGate
    init(cooldown: Duration) { inner = RenotifyGate(cooldown: cooldown) }
    func shouldNotify(_ t: AlertTransition, now: Date) -> Bool { inner.shouldNotify(t, now: now) }
}
