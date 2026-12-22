// FuelTankTests.swift. Tank level, range, fill-up samples and trip fuel.
import Foundation
import Testing
import PIDDecoding
import ELM327
@testable import VehicleState

@Suite struct FuelTankTests {
    private func near(_ a: Double?, _ b: Double, _ tol: Double = 0.01) -> Bool { a.map { abs($0 - b) <= tol } ?? false }

    @Test func freshTankGivesAbout620Km() {
        var tank = FuelTank()
        #expect(tank.remainingLiters == nil)
        #expect(tank.rangeKm(litersPer100: 20.16) == nil)
        let s = tank.refuel(liters: 125, full: true, capacity: 125, date: at(0))
        #expect(s == nil)
        let range = tank.rangeKm(litersPer100: AppSettings.defaults.fuelTargetLitersPer100)
        #expect(near(range, 620))
    }

    @Test func remainingFallsWithFuelUsedAndStopsAtZero() {
        var tank = FuelTank()
        tank.refuel(liters: 125, full: true, capacity: 125, date: at(0))
        tank.advance(liters: 25, km: 124)
        #expect(near(tank.remainingLiters, 100))
        #expect(near(tank.kmSinceRefuel, 124))
        #expect(near(tank.rangeKm(litersPer100: 125.0 / 620 * 100), 496))
        tank.advance(liters: 500, km: 1)
        #expect(tank.remainingLiters == 0)
        #expect(tank.rangeKm(litersPer100: 20) == 0)
    }

    @Test func partialRefuelAddsAndIsCapped() {
        var tank = FuelTank()
        tank.refuel(liters: 100, full: true, capacity: 125, date: at(0))
        #expect(tank.remainingLiters == 125)
        tank.advance(liters: 50, km: 250)
        tank.refuel(liters: 20, full: false, capacity: 125, date: at(1))
        #expect(near(tank.remainingLiters, 95))
        #expect(tank.kmSinceRefuel == 0)
        tank.refuel(liters: 80, full: false, capacity: 125, date: at(2))
        #expect(tank.remainingLiters == 125)
    }

    @Test func fullRefuelSamplePrefersOdometerAndUpdatesTarget() throws {
        var tank = FuelTank()
        tank.refuel(liters: 125, full: true, odometerKm: 100_000, capacity: 125, date: at(0))
        tank.advance(liters: 90, km: 400)
        let result = tank.refuel(liters: 100, full: true, odometerKm: 100_500, capacity: 125, date: at(1))
        let sample = try #require(result)
        #expect(sample.km == 500)
        #expect(sample.liters == 100)
        var s = AppSettings.defaults
        s.fillUps = [sample]
        #expect(near(s.fuelTargetLitersPer100, 225.0 / 1120 * 100))
        s.fillUps = []
        #expect(near(s.fuelTargetLitersPer100, 125.0 / 620 * 100))
    }

    @Test func sampleUsesAppKmWithoutBothOdometersAndIncludesPartials() throws {
        var tank = FuelTank()
        tank.refuel(liters: 125, full: true, capacity: 125, date: at(0))
        tank.advance(liters: 60, km: 300)
        let partial = tank.refuel(liters: 40, full: false, odometerKm: 5, capacity: 125, date: at(1))
        #expect(partial == nil)
        tank.advance(liters: 40, km: 200)
        let result = tank.refuel(liters: 60, full: true, odometerKm: 100_500, capacity: 125, date: at(2))
        let sample = try #require(result)
        #expect(near(sample.km, 500))
        #expect(sample.liters == 100)
    }

    @Test func implausibleSampleIsDropped() {
        var tank = FuelTank()
        tank.refuel(liters: 125, full: true, odometerKm: 100_000, capacity: 125, date: at(0))
        let backwards = tank.refuel(liters: 100, full: true, odometerKm: 90_000, capacity: 125, date: at(1))
        #expect(backwards == nil)
        let noDistance = tank.refuel(liters: 100, full: true, capacity: 125, date: at(2))
        #expect(noDistance == nil)
        #expect(tank.remainingLiters == 125)
    }

    @Test func settingsRoundTripAndOlderFiles() throws {
        var s = AppSettings.defaults
        s.fuelTankCapacityLiters = 140
        s.fuelTank.refuel(liters: 125, full: true, odometerKm: 100_000, capacity: 140, date: at(0))
        s.fuelTank.advance(liters: 10, km: 50)
        s.fillUps = [FillUpSample(date: at(0), liters: 100, km: 500)]
        let data = try JSONEncoder().encode(s)
        let back = try JSONDecoder().decode(AppSettings.self, from: data)
        #expect(back == s)
        #expect(near(back.fuelTank.remainingLiters, 130))

        var obj = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for k in ["fuelTankCapacityLiters", "fuelTank", "fillUps"] { obj[k] = nil }
        let old = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: obj))
        #expect(old.fuelTankCapacityLiters == 125)
        #expect(old.fuelTank == FuelTank())
        #expect(old.fillUps.isEmpty)
    }

    @Test func trackerStepsReportFuelAndDistance() {
        var f = FuelTracker()
        f.advance(maf: 20, speed: 72, now: at(0), target: nil)
        #expect(f.lastStep == FuelTracker.Step())
        f.advance(maf: 20, speed: 72, now: at(0.5), target: nil)
        #expect(near(f.lastStep.km, 0.01, 1e-9))
        #expect(near(f.lastStep.liters, f.usedLiters, 1e-12))
        f.advance(maf: nil, speed: 72, now: at(1), target: nil)   // distance still counts without airflow
        #expect(near(f.lastStep.km, 0.01, 1e-9))
        #expect(f.lastStep.liters == nil)
    }

    /// Runs the engine for `seconds`, one step per second, then force-ends the trip.
    private func trip(seconds: Int, liters: Double?, km: Double) -> Trip? {
        var r = TripRecorder()
        for i in 0...seconds {
            _ = r.tick(engine: .running, now: at(Double(i)))
            if let liters { r.addFuel(liters: liters, km: km) }
        }
        return r.forceEnd(now: at(Double(seconds)))
    }

    @Test func tripStoresFuelAndAverage() throws {
        let made = trip(seconds: 99, liters: 0.01, km: 0.05)
        let t = try #require(made)
        #expect(near(t.summary.fuelLiters, 1, 1e-6))      // warm-up included
        #expect(near(t.summary.avgLitersPer100, 20, 1e-6))
        let back = try JSONDecoder().decode(Trip.self, from: JSONEncoder().encode(t))
        #expect(back.summary == t.summary)

        let still = trip(seconds: 99, liters: 0.001, km: 0)
        #expect(still?.summary.fuelLiters != nil)
        #expect(still?.summary.avgLitersPer100 == nil)
        let noFuel = trip(seconds: 99, liters: nil, km: 0)
        #expect(noFuel != nil)
        #expect(noFuel?.summary.fuelLiters == nil)
    }

    @Test func fuelOfAnAbortedWarmUpIsDropped() {
        var r = TripRecorder()
        _ = r.tick(engine: .running, now: at(0))
        r.addFuel(liters: 5, km: 1)
        _ = r.tick(engine: .off, now: at(1))
        r.addFuel(liters: 5, km: 1)
        for i in 2...20 { _ = r.tick(engine: .running, now: at(Double(i))) }
        r.addFuel(liters: 0.5, km: 1)
        let t = r.forceEnd(now: at(20))
        #expect(t?.summary.fuelLiters == 0.5)
    }

    @Test func olderTripSummaryDecodes() throws {
        let data = try JSONEncoder().encode(TripSummary(duration: .seconds(60), distanceKm: 3, fuelLiters: 1, avgLitersPer100: 20))
        var obj = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        obj["fuelLiters"] = nil
        obj["avgLitersPer100"] = nil
        let old = try JSONDecoder().decode(TripSummary.self, from: JSONSerialization.data(withJSONObject: obj))
        #expect(old.distanceKm == 3)
        #expect(old.fuelLiters == nil)
        #expect(old.avgLitersPer100 == nil)
    }
}
