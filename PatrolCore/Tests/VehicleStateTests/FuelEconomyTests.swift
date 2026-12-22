// FuelEconomyTests.swift. HP estimate, fuel rate, calibration factor, display mode, layout migration MAF -> HP.
import Foundation
import Testing
import PIDDecoding
import ELM327
@testable import VehicleState

@Suite struct FuelEconomyTests {
    private let hpKey = ConsultIIMetrics.horsepower.key

    @Test func hpFromMAF() {
        #expect(HorsepowerEstimator.hpPerGramPerSecond == 1.25)
        #expect(abs((HorsepowerEstimator.hp(mafGramsPerSecond: 80) ?? 0) - 100) < 1e-9)
        #expect(HorsepowerEstimator.hp(mafGramsPerSecond: -5) == 0)
        #expect(HorsepowerEstimator.hp(mafGramsPerSecond: .nan) == nil)
    }

    @Test func fuelRateFormula() {
        // 14.7 g/s of air at stoich = 1 g/s fuel = 3600 g/h / 745 g/L = 4.832 L/h.
        let lph = FuelEconomy.rawLitersPerHour(mafGramsPerSecond: 14.7) ?? 0
        #expect(abs(lph - 3600.0 / 745.0) < 1e-9)
        #expect(FuelEconomy.rawLitersPerHour(mafGramsPerSecond: -1) == 0)
        let target = FuelEconomy.targetLitersPer100(liters: 125, km: 620) ?? 0
        #expect(abs(target - 20.1613) < 0.001)
        #expect(FuelEconomy.targetLitersPer100(liters: 0, km: 620) == nil)
    }

    @Test func factorIsOneUnderTwentyKm() {
        let t = FuelTotals(rawLiters: 5, km: 19.9)
        #expect(FuelEconomy.calibrationFactor(totals: t, targetLitersPer100: 20.16) == 1)
        #expect(FuelEconomy.calibrationFactor(totals: FuelTotals(), targetLitersPer100: 20.16) == 1)
    }

    @Test func factorMakesAverageMatchTarget() {
        let target = FuelEconomy.targetLitersPer100(liters: 125, km: 620) ?? 0
        let t = FuelTotals(rawLiters: 30, km: 200)           // raw avg 15 L/100 km
        let f = FuelEconomy.calibrationFactor(totals: t, targetLitersPer100: target)
        #expect(abs(t.rawLiters / t.km * 100 * f - target) < 1e-9)
    }

    @Test func displayModeByspeed() {
        #expect(FuelEconomy.display(litersPerHour: 10, speedKmh: 100) == .litersPer100(10))
        #expect(FuelEconomy.display(litersPerHour: 10, speedKmh: 5) == .litersPerHour(10))
        #expect(FuelEconomy.display(litersPerHour: 10, speedKmh: nil) == .litersPerHour(10))
    }

    private let t0 = Date(timeIntervalSince1970: 1_000_000)
    private let target = 125.0 / 620 * 100

    @Test func injectorFormula() {
        // 3 ms x 3000 rpm / 2 x 6 cylinders = 27000 injector-ms per minute.
        #expect(abs(FuelEconomy.injectorMsPerMinute(pulseMs: 3, rpm: 3000) - 27000) < 1e-9)
        #expect(abs(FuelEconomy.litersPerHour(k: 1e-5, injectorMsPerMinute: 27000) - 16.2) < 1e-9)
    }

    /// One synthetic second-long step: speed km/h, pulse ms, rpm, maf g/s.
    private func drive(_ tr: inout FuelTracker, km: Double, speed: Double, pw: Double, rpm: Double, maf: Double,
                       from start: Date, stft: Double? = nil, ltft: Double? = nil) -> Date {
        let steps = Int(km / speed * 3600 / 0.5)
        var d = start
        for _ in 0..<steps {
            d = d.addingTimeInterval(0.5)
            tr.advance(maf: maf, speed: speed, rpm: rpm, pulseMs: pw, stft: stft, ltft: ltft, now: d, target: target)
        }
        return d
    }

    @Test func learningConvergesToTarget() {
        var tr = FuelTracker()
        var d = t0
        // Mixed drive: cruise, town, with a coast (fuel cut). True consumption is far from 20.16.
        for _ in 0..<12 {
            d = drive(&tr, km: 4, speed: 100, pw: 4, rpm: 2500, maf: 40, from: d)
            d = drive(&tr, km: 2, speed: 50, pw: 3, rpm: 1800, maf: 20, from: d)
            d = drive(&tr, km: 1, speed: 80, pw: 0, rpm: 2200, maf: 8, from: d)
        }
        let usedBefore = tr.usedLiters, kmBefore = tr.totals.injectorKm
        #expect(kmBefore > FuelEconomy.minCalibrationKm)
        for _ in 0..<10 {
            d = drive(&tr, km: 4, speed: 100, pw: 4, rpm: 2500, maf: 40, from: d)
            d = drive(&tr, km: 2, speed: 50, pw: 3, rpm: 1800, maf: 20, from: d)
            d = drive(&tr, km: 1, speed: 80, pw: 0, rpm: 2200, maf: 8, from: d)
        }
        let avg = (tr.usedLiters - usedBefore) / (tr.totals.injectorKm - kmBefore) * 100
        #expect(abs(avg - target) < 0.4)
        #expect(abs(tr.totals.injectorMs * (FuelEconomy.learnedK(totals: tr.totals, targetLitersPer100: target) ?? 0)
                    / tr.totals.injectorKm * 100 - target) < 1e-6)
        #expect(tr.method == .injector)
    }

    @Test func fuelCutGivesZero() {
        #expect(FuelEconomy.isFuelCut(pulseMs: 0.1, rpm: 800, speedKmh: 0))
        #expect(FuelEconomy.isFuelCut(pulseMs: 0.5, rpm: 2000, speedKmh: 60))
        #expect(!FuelEconomy.isFuelCut(pulseMs: 0.5, rpm: 800, speedKmh: 0))
        var tr = FuelTracker()
        var d = drive(&tr, km: 1, speed: 80, pw: 3, rpm: 2000, maf: 20, from: t0)
        d = drive(&tr, km: 0.5, speed: 80, pw: 0, rpm: 2500, maf: 10, from: d)
        #expect((tr.smoothedLitersPerHour ?? 1) < 0.01)
        #expect(tr.instantLitersPer100 ?? 1 < 0.01)
    }

    @Test func mafFallbackWithTrims() {
        var tr = FuelTracker()
        tr.advance(maf: 14.7, speed: 50, rpm: 2000, pulseMs: nil, stft: 5, ltft: 5, now: t0, target: nil)
        #expect(tr.method == .maf)
        #expect(abs((tr.smoothedLitersPerHour ?? 0) - 3600.0 / 745 * 1.10) < 1e-9)
    }

    @Test func noPulseWidthFallsBackToMAF() {
        var tr = FuelTracker()
        for i in 0..<20 { tr.advance(maf: 20, speed: 60, rpm: 2000, now: t0.addingTimeInterval(Double(i) * 0.5), target: target) }
        #expect(tr.method == .maf)
        #expect(tr.smoothedLitersPerHour != nil)
        #expect(tr.totals.injectorMs == 0)
    }

    @Test func seedMatchesMAFBeforeTwentyKm() {
        var tr = FuelTracker()
        _ = drive(&tr, km: 2, speed: 90, pw: 3.5, rpm: 2400, maf: 30, from: t0)
        #expect(tr.totals.injectorKm < FuelEconomy.minCalibrationKm)
        #expect(tr.method == .injector)
        let maf = 30 * 3600 / (14.7 * 745)
        #expect(abs((tr.smoothedLitersPerHour ?? 0) - maf) < 1e-6)
        #expect(FuelEconomy.learnedK(totals: tr.totals, targetLitersPer100: target) == nil)
    }

    @Test func fuelUsedIntegrates() {
        var tr = FuelTracker()
        let maf = 10 * 14.7 * 745 / 3600   // 10 L/h
        for i in 0...720 { tr.advance(maf: maf, speed: nil, now: t0.addingTimeInterval(Double(i) * 0.5), target: nil) }
        #expect(abs(tr.usedLiters - 1.0) < 1e-6)
    }

    @Test func persistenceRoundTrip() throws {
        var tr = FuelTracker()
        _ = drive(&tr, km: 3, speed: 90, pw: 3.5, rpm: 2400, maf: 30, from: t0)
        var s = AppSettings.defaults
        s.fuelTotals = tr.totals
        let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))
        #expect(back.fuelTotals == tr.totals && back.fuelTotals.injectorMs > 0 && back.fuelTotals.seedMs > 0)
        // Old totals (two keys only) still decode.
        let old = try JSONDecoder().decode(FuelTotals.self, from: Data(#"{"rawLiters":1,"km":2}"#.utf8))
        #expect(old == FuelTotals(rawLiters: 1, km: 2))
    }

    @Test func trackerAccumulatesAndResets() {
        var tr = FuelTracker()
        for i in 0...1800 { tr.advance(maf: 29.4, speed: 100, now: t0.addingTimeInterval(Double(i) * 2), target: nil) }
        #expect(abs(tr.totals.km - 100) < 0.1)
        #expect(abs(tr.totals.rawLiters / tr.totals.km * 100 - 9.66) < 0.05)
        #expect(tr.display() != nil && !tr.history.isEmpty)
        #expect(tr.history.allSatisfy { $0.date >= t0.addingTimeInterval(3600 - FuelTracker.window) })
        tr.resetLearning()
        #expect(tr.totals == FuelTotals())
        tr.resetTrip()
        #expect(tr.tripAverage == nil && tr.history.isEmpty)
    }

    @Test func stationaryShowsLitersPerHour() {
        var tr = FuelTracker()
        for i in 0..<10 { tr.advance(maf: 3, speed: 0, now: t0.addingTimeInterval(Double(i) * 0.5), target: nil) }
        guard case .litersPerHour(let v)? = tr.display() else { Issue.record("expected L/h"); return }
        #expect(abs(v - 3 * 3600 / (14.7 * 745)) < 1e-6)
        #expect(tr.history.isEmpty && tr.totals.km == 0)
    }

    @Test func hpIsSmoothedAndClamped() {
        var tr = FuelTracker()
        tr.advance(maf: 40, speed: nil, now: t0, target: nil)
        #expect(tr.hp == 50)
        tr.advance(maf: 80, speed: nil, now: t0.addingTimeInterval(0.5), target: nil)
        let h = tr.hp ?? 0
        #expect(h > 50 && h < 100)
        tr.advance(maf: nil, speed: nil, now: t0.addingTimeInterval(1), target: nil)
        #expect(tr.hp == nil)
    }

    @Test func settingsDefaultsAndOldFilesLoad() throws {
        let s = AppSettings.defaults
        #expect(s.fuelCalibrationLiters == 125 && s.fuelCalibrationKm == 620)
        #expect(abs((s.fuelTargetLitersPer100 ?? 0) - 20.1613) < 0.001)
        // An older file without the new keys decodes to the defaults.
        let data = try JSONEncoder().encode(s)
        var obj = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for k in ["fuelCalibrationLiters", "fuelCalibrationKm", "fuelTotals", "hpMigrationDone"] { obj[k] = nil }
        let old = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: obj))
        #expect(old.fuelCalibrationLiters == 125 && old.fuelTotals == FuelTotals() && !old.hpMigrationDone)
        let round = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))
        #expect(round == s)
    }

    @Test func injectionPulseFastOnlyWithFuelUI() {
        for k in [ConsultIIMetrics.fuelEconomy.key, ConsultIIMetrics.instFuel.key, ConsultIIMetrics.fuelUsed.key,
                  ConsultIIMetrics.fuelRange.key] {
            let p = ConsultIIMetrics.pollPlan(layoutKeys: [.standard(.coolant), k])
            #expect(p.fast == [0x1201, 0x1102, 0x1206])
            #expect(!p.slow.contains(0x1206))
        }
        let hidden = ConsultIIMetrics.pollPlan(layoutKeys: [hpKey, .standard(.coolant)])
        #expect(hidden.fast == [0x1201, 0x1102])
        #expect(!hidden.slow.contains(0x1206))
        #expect(ConsultIIMetrics.pollPlan(layoutKeys: []).fast == [0x1201, 0x1102])
    }

    @Test func pollPlanPullsMAFForDerivedKeys() {
        let hp = ConsultIIMetrics.pollPlan(layoutKeys: [hpKey])
        #expect(hp.slow == [0x1209])
        let fuel = ConsultIIMetrics.pollPlan(layoutKeys: [ConsultIIMetrics.fuelEconomy.key, hpKey])
        #expect(fuel.slow == [0x1209])
        #expect(ConsultIIMetrics.pollPlan(layoutKeys: [ConsultIIMetrics.instFuel.key]).slow == [0x1209])
        #expect(ConsultIIMetrics.pollPlan(layoutKeys: [ConsultIIMetrics.fuelUsed.key]).slow == [0x1209])
        #expect(fuel.fast == [0x1201, 0x1102, 0x1206])
        #expect(ConsultIIMetrics.pollPlan(layoutKeys: []).slow.isEmpty)
        #expect(ConsultLayout.pickerKeys.contains(hpKey) && ConsultLayout.pickerKeys.contains(.standard(.maf)))
    }

    @Test func migrationReplacesMAFWithHPOnce() {
        var s = AppSettings.defaults
        s.transport = .bluetooth
        s.vehicleProtocol = .nissanConsultII
        var l = ConsultLayout.default
        l.strip = l.strip.map { $0 == hpKey ? .standard(.maf) : $0 }   // a saved layout with MAF
        s.layout = l
        s.hpMigrationDone = false
        let loaded = s.reconcilingLayout(from: nil)
        #expect(loaded.hpMigrationDone)
        #expect(loaded.layout.strip.contains(hpKey) && !loaded.layout.strip.contains(.standard(.maf)))
        // User puts MAF back: not migrated again.
        var again = loaded
        again.layout.strip[again.layout.strip.firstIndex(of: hpKey)!] = .standard(.maf)
        let kept = again.reconcilingLayout(from: loaded)
        #expect(kept.layout.strip.contains(.standard(.maf)))
        #expect(kept.reconcilingLayout(from: nil).layout.strip.contains(.standard(.maf)))
    }

    @Test func migrationOfStoredConsultLayoutAndDefault() {
        #expect(ConsultLayout.default.strip.contains(hpKey))
        #expect(!ConsultLayout.default.strip.contains(.standard(.maf)))
        var s = AppSettings.defaults
        s.vehicleProtocol = .standardOBD2
        var saved = ConsultLayout.default
        saved.strip = saved.strip.map { $0 == hpKey ? .standard(.maf) : $0 }
        s.hpMigrationDone = false
        s.protocolLayouts[VehicleProtocol.nissanConsultII.rawValue] = saved
        let r = s.reconcilingLayout(from: nil)
        #expect(r.protocolLayouts[VehicleProtocol.nissanConsultII.rawValue]?.strip.contains(hpKey) == true)
    }
}
