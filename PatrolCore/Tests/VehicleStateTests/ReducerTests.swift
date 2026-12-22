// ReducerTests.swift (WP3). Stale -> nil, never invent.
import Foundation
import Testing
import PIDDecoding
import ELM327
@testable import VehicleState

@Suite struct ReducerTests {
    private func polling() -> VehicleStateReducer {
        var r = VehicleStateReducer()
        r.apply(.state(.polling))
        return r
    }

    @Test func freshSampleIsShown() {
        var r = polling()
        r.apply(.sample(sample(rpmKey, 750, 0)))
        let s = r.snapshot(now: at(0.5), alerts: [])
        #expect(s.reading(rpmKey).status == .fresh)
        #expect(s.reading(rpmKey).value == 750)
        #expect(ReadingFormatter.string(s.reading(rpmKey), decimals: 0) == "750")
    }

    @Test func absentMetricIsMissingAndNeverInvented() {
        let r = polling()
        let s = r.snapshot(now: at(0), alerts: [])
        #expect(s.reading(coolantKey) == .missing)
        #expect(ReadingFormatter.string(s.reading(coolantKey), decimals: 0) == "--")
        #expect(s.engine == .unknown)
    }

    @Test func staleAfterClassLimit() {
        var r = polling()
        r.apply(.sample(sample(rpmKey, 2000, 0)))       // fast: 2 s
        r.apply(.sample(sample(speedKey, 50, 0)))       // medium: 3 s
        r.apply(.sample(sample(coolantKey, 90, 0)))     // slow: 10 s
        r.apply(.sample(sample(voltageKey, 14.1, 0)))   // slow: 10 s (voltage is slow in the spec table)
        #expect(r.pollClass(for: voltageKey) == .slow)
        #expect(r.pollClass(for: coolantKey) == .slow)

        let s1 = r.snapshot(now: at(1.9), alerts: [])
        #expect(s1.reading(rpmKey).status == .fresh)
        let s2 = r.snapshot(now: at(2.1), alerts: [])
        #expect(s2.reading(rpmKey).status == .stale)
        #expect(s2.reading(rpmKey).value == nil)
        #expect(s2.reading(rpmKey).date == at(0))
        #expect(ReadingFormatter.string(s2.reading(rpmKey), decimals: 0) == "--")
        #expect(s2.reading(speedKey).status == .fresh)
        #expect(s2.reading(coolantKey).status == .fresh)
        let s3 = r.snapshot(now: at(3.5), alerts: [])
        #expect(s3.reading(speedKey).status == .stale)
        let s4 = r.snapshot(now: at(16), alerts: [])
        #expect(s4.reading(coolantKey).status == .stale)
        #expect(s4.reading(coolantKey).value == nil)
    }

    @Test func coolantStaleOverrideAppliesToCoolantOnly() {
        var r = polling()
        r.apply(.sample(sample(coolantKey, 110, 0)))
        r.apply(.sample(sample(voltageKey, 14.1, 0)))
        r.coolantStaleAfter = .seconds(15)
        let during = r.snapshot(now: at(12), alerts: [])
        #expect(during.reading(coolantKey).value == 110)
        #expect(during.reading(voltageKey).status == .stale)
        let late = r.snapshot(now: at(15), alerts: [])
        #expect(late.reading(coolantKey).status == .stale)
        r.coolantStaleAfter = nil
        let after = r.snapshot(now: at(12), alerts: [])
        #expect(after.reading(coolantKey).status == .stale)
    }

    @Test func newSampleMakesItFreshAgain() {
        var r = polling()
        r.apply(.sample(sample(rpmKey, 2000, 0)))
        #expect(r.snapshot(now: at(5), alerts: []).reading(rpmKey).status == .stale)
        r.apply(.sample(sample(rpmKey, 2100, 5)))
        let s = r.snapshot(now: at(5.1), alerts: [])
        #expect(s.reading(rpmKey).value == 2100)
    }

    @Test func leavingPollingInvalidatesEverything() {
        var r = polling()
        r.apply(.sample(sample(rpmKey, 2000, 0)))
        r.apply(.state(.reconnecting(attempt: 1, retryIn: .seconds(2))))
        let s = r.snapshot(now: at(0.1), alerts: [])
        #expect(s.reading(rpmKey).status == .stale)
        #expect(s.reading(rpmKey).value == nil)
        #expect(s.connection == .connecting)
        // Back to polling: the old value must not come back.
        r.apply(.state(.polling))
        let s2 = r.snapshot(now: at(0.2), alerts: [])
        #expect(s2.reading(rpmKey).status == .stale)
        #expect(s2.reading(rpmKey).value == nil)
        r.apply(.sample(sample(rpmKey, 900, 0.3)))
        #expect(r.snapshot(now: at(0.4), alerts: []).reading(rpmKey).value == 900)
    }

    @Test func unsupportedIsReportedAndSurvivesStateChangesUntilDiscovery() {
        var r = polling()
        r.apply(.unsupported(.standard(.maf)))
        #expect(r.snapshot(now: at(0), alerts: []).reading(.standard(.maf)).status == .unsupported)
        r.apply(.state(.reconnecting(attempt: 1, retryIn: .seconds(1))))
        #expect(r.snapshot(now: at(0), alerts: []).reading(.standard(.maf)).status == .unsupported)
        r.apply(.state(.discovering))
        #expect(r.snapshot(now: at(0), alerts: []).reading(.standard(.maf)) == .missing)
    }

    @Test func unsupportedReadingFormatsAsDashes() {
        var r = polling()
        r.apply(.unsupported(.standard(.timing)))
        let s = r.snapshot(now: at(0), alerts: [])
        #expect(ReadingFormatter.string(s.reading(.standard(.timing)), decimals: 1) == "--")
    }

    @Test func nonFiniteSamplesAreIgnored() {
        var r = polling()
        r.apply(.sample(sample(rpmKey, .nan, 0)))
        r.apply(.sample(sample(rpmKey, .infinity, 0)))
        #expect(r.snapshot(now: at(0), alerts: []).reading(rpmKey) == .missing)
    }

    @Test func engineStatusFromFreshRPM() {
        var r = polling()
        r.apply(.sample(sample(rpmKey, 299, 0)))
        #expect(r.snapshot(now: at(0.1), alerts: []).engine == .off)
        r.apply(.sample(sample(rpmKey, 300, 1)))
        #expect(r.snapshot(now: at(1.1), alerts: []).engine == .running)
        #expect(r.snapshot(now: at(4), alerts: []).engine == .unknown)   // stale rpm: unknown, not running
    }

    @Test func engineStatusHelper() {
        #expect(VehicleStateReducer.engineStatus(.missing) == .unknown)
        #expect(VehicleStateReducer.engineStatus(Reading(value: 800, date: at(0), status: .stale)) == .unknown)
        #expect(VehicleStateReducer.engineStatus(Reading(value: 800, date: at(0), status: .fresh)) == .running)
    }

    @Test func connectionStatusMapping() {
        var r = VehicleStateReducer()
        #expect(r.connectionStatus == .disconnected)
        r.apply(.state(.connecting))
        #expect(r.connectionStatus == .connecting)
        r.apply(.state(.initializing("ATZ")))
        #expect(r.connectionStatus == .connecting)
        r.apply(.state(.negotiating(nil)))
        #expect(r.connectionStatus == .connecting)
        r.apply(.state(.waitingForECU(retryIn: .seconds(3))))
        #expect(r.connectionStatus == .connected)
        r.apply(.state(.polling))
        #expect(r.connectionStatus == .polling)
        r.isDemo = true
        #expect(r.connectionStatus == .demo)
        r.apply(.state(.idle))
        #expect(r.connectionStatus == .disconnected)
    }

    @Test func alertsAndMaxAlertPassThrough() {
        var r = polling()
        r.apply(.sample(sample(coolantKey, 113, 0)))
        let a = ActiveAlert(id: UUID(), metric: coolantKey, level: .critical, value: 113, since: at(0))
        let w = ActiveAlert(id: UUID(), metric: voltageKey, level: .warning, value: 12, since: at(0))
        let s = r.snapshot(now: at(1), alerts: [w, a])
        #expect(s.maxAlert == .critical)
        #expect(s.alerts.count == 2)
        #expect(r.snapshot(now: at(1), alerts: []).maxAlert == .none)
    }

    @Test func customPIDUsesItsOwnPollClassAndDefaultsToSlow() throws {
        let id = UUID()
        var r = polling()
        #expect(r.pollClass(for: .custom(id)) == .slow)
        let pid = CustomPID(id: id, name: "X", unit: "u", command: "2101", dataOffset: 0,
                            formula: try FormulaExpression(parsing: "A"), range: 0...255, pollClass: .verySlow)
        r.update(customPIDs: [pid])
        #expect(r.pollClass(for: .custom(id)) == .verySlow)
        r.apply(.sample(Sample(key: .custom(id), value: 5, date: at(0))))
        #expect(r.snapshot(now: at(14), alerts: []).reading(.custom(id)).status == .fresh)
        #expect(r.snapshot(now: at(16), alerts: []).reading(.custom(id)).status == .stale)
    }

    @Test func snapshotCodableRoundTrip() throws {
        var r = polling()
        r.apply(.sample(sample(rpmKey, 1500, 0)))
        r.apply(.sample(Sample(key: .custom(UUID()), value: 1, date: at(0))))
        let snap = r.snapshot(now: at(0.5), alerts: [])
        let data = try JSONEncoder().encode(snap)
        let back = try JSONDecoder().decode(VehicleSnapshot.self, from: data)
        #expect(back == snap)
    }

    @Test func boostCalculatorValues() {
        #expect(abs(BoostCalculator.boostBar(mapKPa: 201.3, baroKPa: 101.3)! - 1.0) < 1e-9)
        #expect(abs(BoostCalculator.boostBar(mapKPa: 150, baroKPa: nil)! - 0.487) < 1e-9)
        #expect(abs(BoostCalculator.boostBar(mapKPa: 40, baroKPa: 100)! - -0.6) < 1e-9)
        #expect(BoostCalculator.boostBar(mapKPa: .nan, baroKPa: 100) == nil)
        #expect(abs(BoostCalculator.boostBar(mapKPa: 101.3, baroKPa: 0)!) < 1e-9)
    }

    @Test func boostSnapshotUsesBaroOrBaseline() {
        let t0 = Date(timeIntervalSince1970: 1000)
        var r = VehicleStateReducer()
        r.apply(.state(.polling))
        r.apply(.sample(Sample(key: .standard(.boost), value: 150, date: t0)))
        var snap = r.snapshot(now: t0.addingTimeInterval(0.2), alerts: [])
        #expect(abs((snap.reading(.standard(.boost)).value ?? 99) - 0.487) < 1e-9)
        #expect(BoostCalculator.label(baro: snap.reading(.standard(.baro))) == "Boost (est.)")

        r.apply(.sample(Sample(key: .standard(.baro), value: 100, date: t0)))
        r.apply(.sample(Sample(key: .standard(.boost), value: 150, date: t0)))
        snap = r.snapshot(now: t0.addingTimeInterval(0.2), alerts: [])
        #expect(abs((snap.reading(.standard(.boost)).value ?? 99) - 0.5) < 1e-9)
        #expect(BoostCalculator.label(baro: snap.reading(.standard(.baro))) == "Boost")
    }
}
