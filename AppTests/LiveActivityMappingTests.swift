// LiveActivityMappingTests.swift (WP7). Snapshot -> ContentState / WidgetSnapshot, "--" when nil.
import Foundation
import Testing
import PIDDecoding
import VehicleState
@testable import PatrolHUD

@MainActor
struct LiveActivityMappingTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func snap(_ readings: [MetricID: Reading] = [:], engine: EngineStatus = .unknown,
                      connection: ConnectionStatus = .polling, alerts: [ActiveAlert] = [],
                      maxAlert: AlertLevel = .none) -> VehicleSnapshot {
        VehicleSnapshot(readings: Dictionary(uniqueKeysWithValues: readings.map { (MetricKey.standard($0.key), $0.value) }),
                        engine: engine, connection: connection, alerts: alerts, maxAlert: maxAlert, updated: t0)
    }

    private func fresh(_ v: Double, at d: Date? = nil) -> Reading { Reading(value: v, date: d ?? t0, status: .fresh) }

    // MARK: ContentState

    @Test func emptySnapshotMapsToNilValues() {
        let state = LiveActivityController.contentState(for: VehicleSnapshot(updated: t0), profile: .petrol48)
        #expect(state.coolant == nil)
        #expect(state.voltage == nil)
        #expect(state.rpmBand == nil)
        #expect(state.alertLevel == .none)
        #expect(state.alertText == nil)
        #expect(state.connection == .disconnected)
        #expect(state.engine == .unknown)
        #expect(state.updated == t0)
        #expect(ActivityDisplay.coolantText(state.coolant) == "--")
        #expect(ActivityDisplay.voltageText(state.voltage) == "--")
    }

    @Test func freshValuesPassThrough() {
        let s = snap([.coolant: fresh(91.4), .voltage: fresh(13.84)], engine: .running, connection: .polling)
        let state = LiveActivityController.contentState(for: s, profile: .petrol48)
        #expect(state.coolant == 91.4)
        #expect(state.voltage == 13.84)
        #expect(state.engine == .running)
        #expect(state.connection == .polling)
        #expect(ActivityDisplay.coolantText(state.coolant) == "91")
        #expect(ActivityDisplay.voltageText(state.voltage) == "13.8")
    }

    @Test func staleAndUnsupportedReadingsBecomeNil() {
        let s = snap([.coolant: Reading(value: 95, date: t0, status: .stale),
                      .voltage: Reading(value: nil, date: nil, status: .unsupported)])
        let state = LiveActivityController.contentState(for: s, profile: .petrol48)
        #expect(state.coolant == nil)
        #expect(state.voltage == nil)
    }

    @Test func alertTextAndLevelsComeFromHighestAlert() {
        let warnV = ActiveAlert(id: AlertSettings.voltageRuleID, metric: .standard(.voltage), level: .warning,
                                value: 12.4, since: t0)
        let critC = ActiveAlert(id: AlertSettings.coolantRuleID, metric: .standard(.coolant), level: .critical,
                                value: 113, since: t0.addingTimeInterval(5))
        let s = snap([.coolant: fresh(113), .voltage: fresh(12.4)], engine: .running,
                     alerts: [warnV, critC], maxAlert: .critical)
        let state = LiveActivityController.contentState(for: s, profile: .petrol48)
        #expect(state.alertLevel == .critical)
        #expect(state.alertText == "Coolant high 113 °C")
        #expect(state.coolantLevel == .critical)
        #expect(state.voltageLevel == .warning)
    }

    @Test func voltageAlertWording() {
        let low = ActiveAlert(id: AlertSettings.voltageRuleID, metric: .standard(.voltage), level: .warning, value: 12.4, since: t0)
        let high = ActiveAlert(id: AlertSettings.voltageRuleID, metric: .standard(.voltage), level: .warning, value: 15.3, since: t0)
        #expect(ActivityDisplay.alertText(low) == "Voltage low 12.4 V")
        #expect(ActivityDisplay.alertText(high) == "Voltage high 15.3 V")
    }

    @Test func alertLevelUsesMaxOfSnapshotAndList() {
        let s = snap(maxAlert: .warning)
        #expect(LiveActivityController.contentState(for: s, profile: .petrol48).alertLevel == .warning)
    }

    // MARK: Display helpers

    @Test func fractionsClampAndNil() {
        #expect(ActivityDisplay.coolantFraction(nil) == nil)
        #expect(ActivityDisplay.coolantFraction(40) == 0)
        #expect(ActivityDisplay.coolantFraction(130) == 1)
        #expect(ActivityDisplay.coolantFraction(10) == 0)
        #expect(ActivityDisplay.coolantFraction(200) == 1)
        #expect(ActivityDisplay.voltageFraction(12.5) == 0.5)
        #expect(ActivityDisplay.voltageText(Double.nan) == "--")
    }

    @Test func engineText() {
        #expect(ActivityDisplay.engineText(engine: .running, rpmBand: .idle, connection: .polling) == "IDLE")
        #expect(ActivityDisplay.engineText(engine: .running, rpmBand: .cruise, connection: .polling) == "RUN")
        #expect(ActivityDisplay.engineText(engine: .running, rpmBand: nil, connection: .demo) == "RUN")
        #expect(ActivityDisplay.engineText(engine: .off, rpmBand: nil, connection: .connected) == "OFF")
        #expect(ActivityDisplay.engineText(engine: .unknown, rpmBand: nil, connection: .polling) == "--")
        #expect(ActivityDisplay.engineText(engine: .running, rpmBand: .idle, connection: .disconnected) == "OFFLINE")
        #expect(ActivityDisplay.connectionTag(.demo) == "DEMO")
        #expect(ActivityDisplay.connectionTag(.polling) == nil)
    }

    // MARK: Change gating

    @Test func structuralChangeDetection() {
        let base = LiveActivityController.contentState(
            for: snap([.coolant: fresh(90), .voltage: fresh(13.8)], engine: .running), profile: .petrol48)
        #expect(PatrolActivityAttributes.ContentState.isStructuralChange(from: nil, to: base))

        var drift = base
        drift.coolant = 90.5
        drift.updated = t0.addingTimeInterval(1)
        #expect(!PatrolActivityAttributes.ContentState.isStructuralChange(from: base, to: drift))

        var lost = base
        lost.voltage = nil
        #expect(PatrolActivityAttributes.ContentState.isStructuralChange(from: base, to: lost))

        var off = base
        off.engine = .off
        #expect(PatrolActivityAttributes.ContentState.isStructuralChange(from: base, to: off))

        var warned = base
        warned.alertLevel = .warning
        warned.coolantLevel = .warning
        #expect(PatrolActivityAttributes.ContentState.isStructuralChange(from: base, to: warned))
    }

    // MARK: WidgetSnapshot

    @Test func widgetSnapshotNilWhenNothingFresh() {
        #expect(WidgetSnapshot.make(from: VehicleSnapshot(updated: t0)) == nil)
        #expect(WidgetSnapshot.make(from: snap([.coolant: Reading(value: 90, date: t0, status: .stale)])) == nil)
    }

    @Test func widgetSnapshotUsesFreshValuesAndNewestSampleDate() {
        let later = t0.addingTimeInterval(-3)
        let s = snap([.coolant: fresh(92, at: later), .voltage: fresh(14.1, at: t0.addingTimeInterval(-10)),
                      .rpm: Reading(value: 800, date: t0, status: .stale)], engine: .running)
        let w = WidgetSnapshot.make(from: s)
        #expect(w?.coolant == 92)
        #expect(w?.voltage == 14.1)
        #expect(w?.rpm == nil)
        #expect(w?.updated == later)
        #expect(w?.engine == .running)
        #expect(w?.isOld(at: later.addingTimeInterval(599)) == false)
        #expect(w?.isOld(at: later.addingTimeInterval(601)) == true)
    }

    @Test func widgetSnapshotRoundTripsAndDecodesLegacyJSON() throws {
        let w = WidgetSnapshot(coolant: 90, voltage: nil, rpm: nil, speed: nil, alertLevel: .warning, updated: t0,
                               engine: .off, coolantLevel: .warning, voltageLevel: nil)
        #expect(WidgetSnapshot.decode(try w.encoded()) == w)

        // Written before the WP7 fields existed: the new keys are missing.
        let legacy = try JSONEncoder().encode(
            WidgetSnapshot(coolant: 88, voltage: 13.9, rpm: nil, speed: nil, alertLevel: .none, updated: t0))
        var obj = try #require(JSONSerialization.jsonObject(with: legacy) as? [String: Any])
        obj.removeValue(forKey: "engine")
        obj.removeValue(forKey: "coolantLevel")
        obj.removeValue(forKey: "voltageLevel")
        let decoded = try #require(WidgetSnapshot.decode(try JSONSerialization.data(withJSONObject: obj)))
        #expect(decoded.coolant == 88)
        #expect(decoded.engine == nil)
        #expect(WidgetSnapshot.decode(Data("garbage".utf8)) == nil)
    }
}
