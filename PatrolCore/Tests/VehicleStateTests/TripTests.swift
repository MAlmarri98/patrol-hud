// TripTests.swift (WP3). Automatic trip recorder.
import Foundation
import Testing
import PIDDecoding
@testable import VehicleState

private func isStarted(_ e: TripEvent?) -> Bool { if case .started? = e { return true } else { return false } }
private func endedTrip(_ e: TripEvent?) -> Trip? { if case .ended(let t)? = e { return t } else { return nil } }

@Suite struct TripRecorderTests {
    /// Applies an rpm sample (800) every second for `seconds` 0...last with the engine running.
    private func run(_ r: RecorderBox, upTo last: Int, rpm: Double = 800) {
        for i in 0...last { _ = r.apply(sample(rpmKey, rpm, Double(i)), engine: .running, now: at(Double(i))) }
    }

    @Test func startsAfterTenSecondsRunning() {
        let r = RecorderBox()
        for i in 0..<10 {
            let e = r.apply(sample(rpmKey, 800, Double(i)), engine: .running, now: at(Double(i)))
            #expect(e == nil)
        }
        #expect(r.currentTrip == nil)
        let e = r.apply(sample(rpmKey, 800, 10), engine: .running, now: at(10))
        #expect(isStarted(e))
        #expect(r.currentTrip != nil)
        #expect(r.currentTrip?.start == at(0))
    }

    @Test func shortRunNeverStartsATrip() {
        let r = RecorderBox()
        run(r, upTo: 5)
        #expect(r.tick(engine: .off, now: at(6)) == nil)
        #expect(r.tick(engine: .off, now: at(100)) == nil)
        #expect(r.currentTrip == nil)
        #expect(r.forceEnd(now: at(101)) == nil)
    }

    @Test func runningTimerRestartsAfterAnInterruption() {
        let r = RecorderBox()
        run(r, upTo: 6)
        _ = r.tick(engine: .off, now: at(7))
        for i in 8...16 { #expect(r.apply(sample(rpmKey, 800, Double(i)), engine: .running, now: at(Double(i))) == nil) }
        #expect(isStarted(r.apply(sample(rpmKey, 800, 18), engine: .running, now: at(18))))
    }

    @Test func endsSixtySecondsAfterEngineStopsAtTheStopTime() throws {
        let r = RecorderBox()
        run(r, upTo: 20)
        #expect(r.tick(engine: .off, now: at(21)) == nil)
        // A sample while the engine is off is held back and never becomes part of the trip.
        #expect(r.apply(sample(rpmKey, 0, 22), engine: .off, now: at(22)) == nil)
        #expect(r.tick(engine: .off, now: at(80)) == nil)
        let trip = try #require(endedTrip(r.tick(engine: .off, now: at(81))))
        #expect(trip.start == at(0))
        #expect(trip.end == at(21))
        #expect(trip.rows.count == 21)
        #expect(trip.rows.last?.date == at(20))
        #expect(trip.summary.duration == .seconds(21))
        #expect(trip.summary.maxRPM == 800)
        #expect(r.currentTrip == nil)
    }

    @Test func endsWhenDisconnectedAndNoSamplesArrive() throws {
        let r = RecorderBox()
        run(r, upTo: 15)
        #expect(r.tick(engine: .unknown, now: at(16)) == nil)
        #expect(endedTrip(r.tick(engine: .unknown, now: at(76))) != nil)
    }

    @Test func stopShorterThanSixtySecondsKeepsTheTrip() throws {
        let r = RecorderBox()
        run(r, upTo: 20)
        let id = try #require(r.currentTrip?.id)
        _ = r.tick(engine: .off, now: at(21))
        #expect(r.tick(engine: .off, now: at(50)) == nil)
        #expect(r.apply(sample(rpmKey, 800, 55), engine: .running, now: at(55)) == nil)
        #expect(r.tick(engine: .off, now: at(60)) == nil)
        #expect(r.tick(engine: .off, now: at(119)) == nil)
        let trip = try #require(endedTrip(r.tick(engine: .off, now: at(120))))
        #expect(trip.id == id)
        #expect(trip.end == at(60))
        #expect(trip.rows.count == 22)
        #expect(trip.rows.last?.date == at(55))
    }

    @Test func rowsAreOnePerSecondWithTheLastValue() throws {
        let r = RecorderBox()
        _ = r.apply(sample(rpmKey, 700, 0.2), engine: .running, now: at(0.2))
        _ = r.apply(sample(rpmKey, 800, 0.7), engine: .running, now: at(0.7))
        _ = r.apply(sample(speedKey, 10, 0.8), engine: .running, now: at(0.8))
        for i in 1...20 { _ = r.apply(sample(rpmKey, 900, Double(i)), engine: .running, now: at(Double(i))) }
        let trip = try #require(r.forceEnd(now: at(20)))
        #expect(trip.rows.count == 21)
        #expect(trip.rows[0].date == at(0))
        #expect(trip.rows[0].values[rpmKey] == 800)
        #expect(trip.rows[0].values[speedKey] == 10)
        #expect(trip.rows[1].date == at(1))
        #expect(trip.rows[1].values[speedKey] == nil)
        let dates = trip.rows.map(\.date)
        #expect(dates == dates.sorted())
    }

    @Test func summaryMaxAndMin() throws {
        let r = RecorderBox()
        for i in 0...12 {
            let t = Double(i)
            _ = r.apply(sample(rpmKey, 800 + 100 * t, t), engine: .running, now: at(t))
            _ = r.apply(sample(coolantKey, 80 + t, t), engine: .running, now: at(t))
            _ = r.apply(sample(voltageKey, i == 5 ? 13.8 : 14.2, t), engine: .running, now: at(t))
        }
        let trip = try #require(r.forceEnd(now: at(12)))
        #expect(trip.summary.maxRPM == 2000)
        #expect(trip.summary.maxCoolant == 92)
        #expect(trip.summary.minVoltage == 13.8)
        #expect(trip.summary.duration == .seconds(12))
        #expect(trip.end == at(12))
    }

    @Test func distanceIntegratesSpeed() throws {
        let r = RecorderBox()
        for i in 0...20 {
            _ = r.apply(sample(speedKey, 36, Double(i)), engine: .running, now: at(Double(i)))
        }
        let trip = try #require(r.forceEnd(now: at(20)))
        let km = try #require(trip.summary.distanceKm)
        #expect(abs(km - 0.2) < 1e-9)
    }

    @Test func distanceTrapezoidAcrossAFiveSecondGap() throws {
        let r = RecorderBox()
        for i in 0...12 {
            _ = r.apply(sample(rpmKey, 800, Double(i)), engine: .running, now: at(Double(i)))
            if i == 6 { _ = r.apply(sample(speedKey, 0, 6), engine: .running, now: at(6)) }
            if i == 11 { _ = r.apply(sample(speedKey, 36, 11), engine: .running, now: at(11)) }
        }
        let trip = try #require(r.forceEnd(now: at(12)))
        let km = try #require(trip.summary.distanceKm)
        #expect(abs(km - 0.025) < 1e-9)
    }

    @Test func gapsOverFiveSecondsAreNotIntegrated() throws {
        let r = RecorderBox()
        for i in 0...12 {
            _ = r.apply(sample(rpmKey, 800, Double(i)), engine: .running, now: at(Double(i)))
            if i == 1 || i == 8 { _ = r.apply(sample(speedKey, 36, Double(i)), engine: .running, now: at(Double(i))) }
        }
        let trip = try #require(r.forceEnd(now: at(12)))
        #expect(trip.summary.distanceKm == nil)
    }

    @Test func noSpeedMeansNoDistanceAndNoInventedSummary() throws {
        let r = RecorderBox()
        run(r, upTo: 12)
        let trip = try #require(r.forceEnd(now: at(12)))
        #expect(trip.summary.distanceKm == nil)
        #expect(trip.summary.maxCoolant == nil)
        #expect(trip.summary.minVoltage == nil)
    }

    @Test func forceEndFinishesAndResets() throws {
        let r = RecorderBox()
        run(r, upTo: 12)
        let trip = try #require(r.forceEnd(now: at(13)))
        #expect(trip.end == at(13))
        #expect(r.currentTrip == nil)
        #expect(r.forceEnd(now: at(14)) == nil)
        // A new trip needs another ten seconds.
        #expect(r.apply(sample(rpmKey, 800, 20), engine: .running, now: at(20)) == nil)
        #expect(isStarted(r.apply(sample(rpmKey, 800, 30), engine: .running, now: at(30))))
    }

    @Test func nonFiniteSamplesAreIgnored() throws {
        let r = RecorderBox()
        run(r, upTo: 12)
        _ = r.apply(sample(rpmKey, .nan, 12.5), engine: .running, now: at(12.5))
        _ = r.apply(sample(speedKey, .infinity, 12.6), engine: .running, now: at(12.6))
        let trip = try #require(r.forceEnd(now: at(13)))
        #expect(trip.rows.count == 13)
        #expect(trip.rows.allSatisfy { $0.values.values.allSatisfy(\.isFinite) })
        #expect(trip.summary.distanceKm == nil)
    }
}
