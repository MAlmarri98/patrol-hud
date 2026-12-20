// ThrottleTests.swift (WP3). ChangeThrottle (Live Activity / widget) and RefreshGate (CarPlay).
import Foundation
import Testing
import PIDDecoding
@testable import VehicleState

@Suite struct ChangeThrottleTests {
    private func throttle() -> ThrottleBox {
        ThrottleBox(ChangeThrottle(minInterval: .seconds(5), heartbeat: .seconds(60),
                                   deltas: [coolantKey: 2, voltageKey: 0.2]))
    }

    @Test func firstSnapshotPublishes() {
        let t = throttle()
        #expect(t.shouldPublish(snapshot(coolant: 90, voltage: 14, now: 0), now: at(0)))
    }

    @Test func nothingBeforeMinIntervalExceptStructuralChange() {
        let t = throttle()
        _ = t.shouldPublish(snapshot(coolant: 90, voltage: 14), now: at(0))
        #expect(!t.shouldPublish(snapshot(coolant: 95, voltage: 12, now: 1), now: at(1)))
        #expect(!t.shouldPublish(snapshot(coolant: 95, voltage: 12, now: 4.9), now: at(4.9)))
    }

    @Test func deltaPublishesAfterMinInterval() {
        let t = throttle()
        _ = t.shouldPublish(snapshot(coolant: 90, voltage: 14), now: at(0))
        #expect(!t.shouldPublish(snapshot(coolant: 91, voltage: 14.1, now: 6), now: at(6)))
        #expect(t.shouldPublish(snapshot(coolant: 92, voltage: 14, now: 7), now: at(7)))
        // Reference is the last published snapshot (coolant 92), not the previous sample.
        #expect(!t.shouldPublish(snapshot(coolant: 93, voltage: 14, now: 13), now: at(13)))
        #expect(t.shouldPublish(snapshot(coolant: 93, voltage: 14.3, now: 14), now: at(14)))
    }

    @Test func slowDriftAccumulatesAgainstLastPublished() {
        let t = throttle()
        _ = t.shouldPublish(snapshot(coolant: 90, voltage: 14), now: at(0))
        #expect(!t.shouldPublish(snapshot(coolant: 91, voltage: 14, now: 10), now: at(10)))
        #expect(!t.shouldPublish(snapshot(coolant: 91.9, voltage: 14, now: 20), now: at(20)))
        #expect(t.shouldPublish(snapshot(coolant: 92, voltage: 14, now: 30), now: at(30)))
    }

    @Test func heartbeatPublishesUnchangedSnapshot() {
        let t = throttle()
        _ = t.shouldPublish(snapshot(coolant: 90, voltage: 14), now: at(0))
        #expect(!t.shouldPublish(snapshot(coolant: 90, voltage: 14, now: 59), now: at(59)))
        #expect(t.shouldPublish(snapshot(coolant: 90, voltage: 14, now: 60), now: at(60)))
        #expect(!t.shouldPublish(snapshot(coolant: 90, voltage: 14, now: 100), now: at(100)))
    }

    @Test func alertChangeBypassesMinInterval() {
        let t = throttle()
        _ = t.shouldPublish(snapshot(coolant: 90, voltage: 14), now: at(0))
        let a = ActiveAlert(id: AlertSettings.coolantRuleID, metric: coolantKey, level: .warning, value: 106, since: at(1))
        #expect(t.shouldPublish(snapshot(coolant: 106, voltage: 14, alerts: [a], now: 1), now: at(1)))
        #expect(!t.shouldPublish(snapshot(coolant: 106, voltage: 14, alerts: [a], now: 2), now: at(2)))
        let c = ActiveAlert(id: a.id, metric: coolantKey, level: .critical, value: 113, since: at(1))
        #expect(t.shouldPublish(snapshot(coolant: 113, voltage: 14, alerts: [c], now: 3), now: at(3)))
        #expect(t.shouldPublish(snapshot(coolant: 100, voltage: 14, alerts: [], now: 4), now: at(4)))   // cleared
    }

    @Test func engineAndConnectionChangeBypassMinInterval() {
        let t = throttle()
        _ = t.shouldPublish(snapshot(coolant: 90, voltage: 14), now: at(0))
        #expect(t.shouldPublish(snapshot(coolant: 90, voltage: 14, engine: .off, now: 1), now: at(1)))
        #expect(t.shouldPublish(snapshot(coolant: 90, voltage: 14, engine: .off, connection: .connecting, now: 2),
                                now: at(2)))
    }

    @Test func freshnessChangeOfWatchedMetricPublishes() {
        let t = throttle()
        _ = t.shouldPublish(snapshot(coolant: 90, voltage: 14), now: at(0))
        // Coolant became stale ("--"): must be published once the min interval has passed.
        let stale = VehicleSnapshot(readings: [coolantKey: Reading(value: nil, date: at(0), status: .stale),
                                               voltageKey: Reading(value: 14, date: at(6), status: .fresh)],
                                    engine: .running, connection: .polling, updated: at(6))
        #expect(!t.shouldPublish(stale, now: at(3)))
        #expect(t.shouldPublish(stale, now: at(6)))
    }

    @Test func unwatchedMetricDoesNotPublish() {
        let t = throttle()
        var s = snapshot(coolant: 90, voltage: 14)
        _ = t.shouldPublish(s, now: at(0))
        s.readings[rpmKey] = Reading(value: 3000, date: at(10), status: .fresh)
        #expect(!t.shouldPublish(s, now: at(10)))
    }

    @Test func resetRepublishes() {
        let t = throttle()
        _ = t.shouldPublish(snapshot(coolant: 90, voltage: 14), now: at(0))
        t.reset()
        #expect(t.shouldPublish(snapshot(coolant: 90, voltage: 14, now: 1), now: at(1)))
    }
}

@Suite struct RefreshGateTests {
    @Test func tenSecondGateIsNeverBypassed() {
        let g = GateBox(minInterval: .seconds(10))
        #expect(g.allow(now: at(0)))
        #expect(!g.allow(now: at(1)))
        #expect(!g.allow(now: at(9.99)))
        #expect(g.allow(now: at(10)))
        #expect(!g.allow(now: at(19)))
        #expect(g.allow(now: at(20.5)))
    }

    @Test func rejectedCallsDoNotPostponeTheNextSlot() {
        let g = GateBox(minInterval: .seconds(10))
        _ = g.allow(now: at(0))
        for s in stride(from: 1.0, to: 10.0, by: 1.0) { #expect(!g.allow(now: at(s))) }
        #expect(g.allow(now: at(10)))
    }

    @Test func clockGoingBackwardsRearms() {
        let g = GateBox(minInterval: .seconds(10))
        _ = g.allow(now: at(100))
        #expect(!g.allow(now: at(50)))
        #expect(!g.allow(now: at(55)))
        #expect(g.allow(now: at(60)))
    }
}
