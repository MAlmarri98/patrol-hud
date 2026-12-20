// AlertTests.swift (WP3). Editable thresholds, N-sample debounce, hysteresis.
import Foundation
import Testing
import PIDDecoding
@testable import VehicleState

@Suite struct AlertDefaultsTests {
    @Test func genericDefaultsMatchTheBrief() throws {
        let d = AlertSettings.defaults
        #expect(d.consecutiveSamples == 3)
        #expect(d.renotifyAfter == .seconds(300))
        let cool = try #require(d.rules.first { $0.metric == coolantKey })
        #expect(cool.warnAbove == 105)
        #expect(cool.critAbove == 112)
        #expect(cool.warnBelow == nil)
        #expect(cool.requiresEngineRunning == false)
        #expect(cool.isGenericDefault)
        #expect(cool.id == AlertSettings.coolantRuleID)
        let volt = try #require(d.rules.first { $0.metric == voltageKey })
        #expect(volt.warnBelow == 13.0)
        #expect(volt.warnAbove == 15.0)
        #expect(volt.requiresEngineRunning)
        #expect(volt.isGenericDefault)
        #expect(volt.id == AlertSettings.voltageRuleID)
    }

    @Test func settingsAreCodable() throws {
        let data = try JSONEncoder().encode(AlertSettings.defaults)
        #expect(try JSONDecoder().decode(AlertSettings.self, from: data) == AlertSettings.defaults)
    }
}

@Suite struct AlertEngineTests {
    private func engine(n: Int = 3) -> AlertBox {
        var s = AlertSettings.defaults
        s.consecutiveSamples = n
        return AlertBox(s)
    }

    @Test func needsConsecutiveSamplesToRaise() {
        let e = engine()
        #expect(e.feed(coolantKey, [106, 106]).isEmpty)
        #expect(e.active.isEmpty)
        let out = e.evaluate(sample(coolantKey, 106, 2), engine: .running)
        #expect(out.count == 1 && isRaised(out[0]))
        #expect(e.active.first?.level == .warning)
        #expect(e.active.first?.id == AlertSettings.coolantRuleID)
        #expect(e.maxLevel == .warning)
    }

    @Test func aBreakInTheRunResetsTheCounter() {
        let e = engine()
        #expect(e.feed(coolantKey, [106, 106, 100, 106, 106]).isEmpty)
        #expect(e.active.isEmpty)
        #expect(e.feed(coolantKey, [106], from: 10).count == 1)
    }

    @Test func thresholdsAreStrict() {
        let e = engine(n: 1)
        #expect(e.feed(coolantKey, [105]).isEmpty)
        #expect(e.feed(coolantKey, [105.1], from: 5).count == 1)
    }

    @Test func criticalRaisedDirectly() {
        let e = engine()
        let out = e.feed(coolantKey, [113, 113, 113])
        #expect(out.count == 1 && isRaised(out[0]))
        #expect(e.active.first?.level == .critical)
        #expect(e.maxLevel == .critical)
    }

    @Test func warningEscalatesToCriticalAfterNSamples() {
        let e = engine()
        e.feed(coolantKey, [106, 106, 106])
        #expect(e.active.first?.level == .warning)
        let out = e.feed(coolantKey, [113, 113, 113], from: 10)
        #expect(out.count == 1 && isEscalated(out[0]))
        #expect(e.active.first?.level == .critical)
        #expect(e.active.count == 1)
    }

    @Test func clearsOnlyInsideHysteresisBandForNSamples() {
        let e = engine()
        e.feed(coolantKey, [106, 106, 106])
        // 104 is below the threshold but inside the 2 degree hysteresis band: stays active.
        #expect(e.feed(coolantKey, [104, 104, 104, 104], from: 10).isEmpty)
        #expect(e.active.count == 1)
        // 103 or lower: clears after 3 consecutive.
        #expect(e.feed(coolantKey, [103, 103], from: 20).isEmpty)
        let out = e.evaluate(sample(coolantKey, 103, 22), engine: .running)
        #expect(out.count == 1 && isCleared(out[0]))
        #expect(e.active.isEmpty)
        #expect(e.maxLevel == AlertLevel.none)
    }

    @Test func clearCounterResetsWhenValueBouncesBack() {
        let e = engine()
        e.feed(coolantKey, [106, 106, 106])
        #expect(e.feed(coolantKey, [100, 100, 104, 100, 100], from: 10).isEmpty)
        #expect(e.active.count == 1)
    }

    @Test func criticalAlertKeepsHighestLevelUntilCleared() {
        let e = engine()
        e.feed(coolantKey, [113, 113, 113])
        e.feed(coolantKey, [107, 107, 107], from: 10)   // below critical, above the clear band
        #expect(e.active.first?.level == .critical)
    }

    @Test func activeAlertTracksLatestValue() {
        let e = engine()
        e.feed(coolantKey, [106, 106, 106])
        e.feed(coolantKey, [108], from: 10)
        #expect(e.active.first?.value == 108)
    }

    @Test func reRaisesAfterClear() {
        let e = engine()
        e.feed(coolantKey, [106, 106, 106])
        e.feed(coolantKey, [90, 90, 90], from: 10)
        #expect(e.active.isEmpty)
        let out = e.feed(coolantKey, [106, 106, 106], from: 20)
        #expect(out.count == 1 && isRaised(out[0]))
    }

    @Test func lowVoltageOnlyWhileEngineRunning() {
        let e = engine()
        #expect(e.feed(voltageKey, [12.0, 12.0, 12.0, 12.0], engine: .off).isEmpty)
        #expect(e.feed(voltageKey, [12.0, 12.0, 12.0, 12.0], engine: .unknown, from: 10).isEmpty)
        let out = e.feed(voltageKey, [12.4, 12.4, 12.4], engine: .running, from: 20)
        #expect(out.count == 1 && isRaised(out[0]))
        #expect(e.active.first?.id == AlertSettings.voltageRuleID)
    }

    @Test func highVoltageRaises() {
        let e = engine()
        let out = e.feed(voltageKey, [15.2, 15.2, 15.2])
        #expect(out.count == 1 && isRaised(out[0]))
        #expect(e.active.first?.level == .warning)
    }

    @Test func voltageBoundariesAreStrict() {
        let e = engine(n: 1)
        #expect(e.feed(voltageKey, [13.0, 15.0, 14.0]).isEmpty)
    }

    @Test func voltageHysteresis() {
        let e = engine()
        e.feed(voltageKey, [12.5, 12.5, 12.5])
        #expect(e.feed(voltageKey, [13.1, 13.1, 13.1, 13.1], from: 10).isEmpty)   // inside band edge: 13.0 + 0.2
        #expect(e.active.count == 1)
        let out = e.feed(voltageKey, [13.3, 13.3, 13.3], from: 20)
        #expect(out.count == 1 && isCleared(out[0]))
    }

    @Test func engineStopClearsRunningOnlyAlertWithoutSample() {
        let e = engine()
        e.feed(voltageKey, [12.5, 12.5, 12.5])
        #expect(e.engineChanged(.running).isEmpty)
        let out = e.engineChanged(.off)
        #expect(out.count == 1 && isCleared(out[0]))
        #expect(e.active.isEmpty)
        #expect(e.engineChanged(.off).isEmpty)
    }

    @Test func engineStopDoesNotClearCoolantAlert() {
        let e = engine()
        e.feed(coolantKey, [113, 113, 113])
        #expect(e.engineChanged(.off).isEmpty)
        #expect(e.active.count == 1)
    }

    @Test func sampleWithEngineOffClearsRunningOnlyAlert() {
        let e = engine()
        e.feed(voltageKey, [12.5, 12.5, 12.5])
        let out = e.evaluate(sample(voltageKey, 12.5, 10), engine: .off)
        #expect(out.count == 1 && isCleared(out[0]))
    }

    @Test func otherMetricsAreIgnoredAndNonFiniteIsIgnored() {
        let e = engine(n: 1)
        #expect(e.feed(rpmKey, [9000]).isEmpty)
        #expect(e.feed(coolantKey, [.nan, .infinity]).isEmpty)
        #expect(e.active.isEmpty)
    }

    @Test func consecutiveSamplesOfZeroOrNegativeBehavesAsOne() {
        let e = engine(n: 0)
        #expect(e.feed(coolantKey, [106]).count == 1)
    }

    @Test func userEditedThresholds() {
        let e = engine()
        var settings = AlertSettings.defaults
        settings.rules[0].warnAbove = 95
        settings.rules[0].critAbove = 100
        settings.rules[0].isGenericDefault = false
        #expect(e.update(settings: settings).isEmpty)
        #expect(e.feed(coolantKey, [96, 96, 96]).count == 1)
        #expect(e.active.first?.level == .warning)
        #expect(e.currentSettings.rules[0].warnAbove == 95)
    }

    @Test func editingThresholdsRestartsDebounce() {
        let e = engine()
        e.feed(coolantKey, [106, 106])
        var settings = AlertSettings.defaults
        settings.rules[0].warnAbove = 104
        _ = e.update(settings: settings)
        #expect(e.feed(coolantKey, [106], from: 10).isEmpty)   // counter restarted, so this is sample 1
    }

    @Test func removingARuleClearsItsAlert() {
        let e = engine()
        e.feed(coolantKey, [113, 113, 113])
        var settings = AlertSettings.defaults
        settings.rules.removeAll { $0.metric == coolantKey }
        let out = e.update(settings: settings)
        #expect(out.count == 1 && isCleared(out[0]))
        #expect(e.active.isEmpty)
    }

    @Test func customMetricRule() {
        let id = UUID()
        let rule = ThresholdRule(metric: .custom(id), warnAbove: 50, critAbove: 80, hysteresis: 5)
        let e = AlertBox(AlertSettings(rules: [rule], consecutiveSamples: 2))
        let key = MetricKey.custom(id)
        #expect(e.feed(key, [60]).isEmpty)
        #expect(e.feed(key, [60], from: 5).count == 1)
        #expect(e.active.first?.metric == key)
        #expect(e.feed(key, [46, 46], from: 10).isEmpty)   // 45 is the clear edge
        #expect(e.feed(key, [45, 45], from: 20).count == 1)
    }

    @Test func levelAndBandHelpers() {
        let r = AlertSettings.defaults.rules[0]
        #expect(AlertEngine.level(of: 100, rule: r) == AlertLevel.none)
        #expect(AlertEngine.level(of: 106, rule: r) == .warning)
        #expect(AlertEngine.level(of: 113, rule: r) == .critical)
        #expect(AlertEngine.isInsideClearBand(103, rule: r))
        #expect(!AlertEngine.isInsideClearBand(103.5, rule: r))
        let v = AlertSettings.defaults.rules[1]
        #expect(AlertEngine.isInsideClearBand(14.0, rule: v))
        #expect(!AlertEngine.isInsideClearBand(13.1, rule: v))
        #expect(!AlertEngine.isInsideClearBand(14.9, rule: v))
    }

    @Test func alertLevelOrdering() {
        #expect(AlertLevel.none < .warning)
        #expect(AlertLevel.warning < .critical)
        #expect([AlertLevel.warning, .critical, .none].max() == .critical)
    }
}

@Suite struct RenotifyGateTests {
    private func alert(_ id: UUID = AlertSettings.coolantRuleID) -> ActiveAlert {
        ActiveAlert(id: id, metric: coolantKey, level: .warning, value: 106, since: at(0))
    }

    @Test func firstRaiseNotifiesFlappingWithinCooldownDoesNot() {
        let g = NotifyBox(cooldown: .seconds(300))
        #expect(g.shouldNotify(.raised(alert()), now: at(0)))
        #expect(!g.shouldNotify(.raised(alert()), now: at(60)))
        #expect(!g.shouldNotify(.raised(alert()), now: at(299)))
        #expect(g.shouldNotify(.raised(alert()), now: at(300)))
    }

    @Test func escalationAlwaysNotifies() {
        let g = NotifyBox(cooldown: .seconds(300))
        #expect(g.shouldNotify(.raised(alert()), now: at(0)))
        #expect(g.shouldNotify(.escalated(alert()), now: at(10)))
        #expect(!g.shouldNotify(.raised(alert()), now: at(20)))   // escalation restarted the cooldown
    }

    @Test func clearedNeverNotifiesAndRulesAreIndependent() {
        let g = NotifyBox(cooldown: .seconds(300))
        #expect(!g.shouldNotify(.cleared(AlertSettings.coolantRuleID), now: at(0)))
        #expect(g.shouldNotify(.raised(alert()), now: at(1)))
        #expect(g.shouldNotify(.raised(alert(AlertSettings.voltageRuleID)), now: at(2)))
    }
}
