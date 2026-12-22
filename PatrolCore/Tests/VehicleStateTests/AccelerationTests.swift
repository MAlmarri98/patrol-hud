import Foundation
import Testing
import PIDDecoding
import ELM327
@testable import VehicleState

@Suite struct AccelerationTests {
    /// Stands still for 1 s, then accelerates constantly from t = 1.
    private func drive(_ test: inout AccelerationTest, kmhPerSecond a: Double, until: Double, hz: Double = 10,
                       source: AccelerationSource = .car, step: Double? = nil) {
        for i in 0...Int(until * hz) {
            let t = Double(i) / hz
            var v = max(0, (t - 1) * a)
            if let step { v = (v / step).rounded(.down) * step }
            test.add(AccelerationPoint(time: at(t), kmh: v, source: source))
        }
    }

    private func near(_ value: Double?, _ expected: Double, _ tolerance: Double) -> Bool {
        guard let value else { return false }
        return abs(value - expected) <= tolerance
    }

    @Test func standingRunFillsEverything() {
        var test = AccelerationTest(now: at(0))
        test.add(AccelerationPoint(time: at(-0.1), kmh: 0, source: .car))
        #expect(test.phase == .ready)
        drive(&test, kmhPerSecond: 10, until: 22)
        let r = test.results
        #expect(test.phase == .finished)
        #expect(near(r.zeroTo100, 10, 0.02))
        #expect(near(r.zeroTo200, 20, 0.02))
        #expect(near(r.hundredTo200, 10, 0.02))
        // d = a t^2 / 2 with a = 10 / 3.6 m/s2
        let expected = (2 * AccelerationTest.quarterMileMeters / (10 / 3.6)).squareRoot()
        #expect(near(r.quarterMile, expected, 0.02))
        #expect(near(r.trapSpeedKmh, expected * 10, 0.3))
    }

    @Test func quantisedCarSpeedStaysWithinTenths() {
        var test = AccelerationTest(now: at(0))
        drive(&test, kmhPerSecond: 12, until: 19, step: 2)
        let r = test.results
        #expect(near(r.zeroTo100, 100.0 / 12, 0.2))
        #expect(near(r.hundredTo200, 100.0 / 12, 0.15))
        let expected = (2 * AccelerationTest.quarterMileMeters / (12 / 3.6)).squareRoot()
        #expect(near(r.quarterMile, expected, 0.25))
    }

    @Test func oneHertzGPSInterpolates() {
        var test = AccelerationTest(now: at(0))
        // Samples fall between the launch and the thresholds.
        for i in 0...25 {
            let t = Double(i) + 0.4
            test.add(AccelerationPoint(time: at(t), kmh: max(0, (t - 1) * 9), source: .gps))
        }
        let r = test.results
        #expect(test.source == .gps)
        #expect(near(r.zeroTo100, 100.0 / 9, 0.05))
        #expect(near(r.zeroTo200, 200.0 / 9, 0.05))
    }

    @Test func rollingStartOnlyTimes100To200() {
        var test = AccelerationTest(now: at(0))
        for i in 0...100 {
            test.add(AccelerationPoint(time: at(Double(i) / 10), kmh: 85 + Double(i) * 1.25, source: .car))
        }
        let r = test.results
        #expect(test.phase == .finished)
        #expect(near(r.hundredTo200, 8, 0.02))
        #expect(r.zeroTo100 == nil && r.zeroTo200 == nil && r.quarterMile == nil && r.trapSpeedKmh == nil)
    }

    @Test func startingAbove100WaitsForTheCrossing() {
        var test = AccelerationTest(now: at(0))
        for i in 0..<20 { test.add(AccelerationPoint(time: at(Double(i) / 10), kmh: 120, source: .car)) }
        #expect(test.phase == .armed)
    }

    @Test func liftingBefore100CancelsAndAfterKeepsResults() {
        var early = AccelerationTest(now: at(0))
        drive(&early, kmhPerSecond: 10, until: 7)   // 60 km/h
        #expect(early.phase == .running)
        early.add(AccelerationPoint(time: at(7.5), kmh: 45, source: .car))
        #expect(early.phase == .cancelled(.slowedDown))

        var late = AccelerationTest(now: at(0))
        drive(&late, kmhPerSecond: 10, until: 12)   // 110 km/h
        late.add(AccelerationPoint(time: at(12.5), kmh: 95, source: .car))
        #expect(late.phase == .finished)
        #expect(late.results.zeroTo100 != nil)
        #expect(late.results.zeroTo200 == nil)
    }

    @Test func creepIsNotALaunch() {
        var test = AccelerationTest(now: at(0))
        for i in 0...50 {
            test.add(AccelerationPoint(time: at(Double(i) / 10), kmh: i < 5 ? 0 : 4, source: .car))
        }
        #expect(test.phase == .armed)
        test.add(AccelerationPoint(time: at(5.2), kmh: 0, source: .car))
        #expect(test.phase == .ready)
    }

    @Test func lostSignalAndTimeouts() {
        var lost = AccelerationTest(now: at(0))
        drive(&lost, kmhPerSecond: 10, until: 6)
        lost.tick(now: at(9))
        #expect(lost.phase == .cancelled(.signalLost))
        var idle = AccelerationTest(now: at(0))
        idle.tick(now: at(181))
        #expect(idle.phase == .cancelled(.timeout))
        var user = AccelerationTest(now: at(0))
        user.cancel()
        #expect(user.phase == .cancelled(.user))
        var partial = AccelerationTest(now: at(0))
        drive(&partial, kmhPerSecond: 10, until: 12)
        partial.cancel()   // times already reached are kept
        #expect(partial.phase == .finished)
    }

    @Test func fallsBackToCarWhenGPSDropsOut() {
        var test = AccelerationTest(now: at(0))
        for i in 0...220 {
            let t = Double(i) / 10
            let v = max(0, (t - 1) * 10)
            if i % 10 == 0, t < 8 { test.add(AccelerationPoint(time: at(t), kmh: v, source: .gps)) }
            if t == 5 { #expect(test.source == .gps) }
            test.add(AccelerationPoint(time: at(t), kmh: v, source: .car))
            test.tick(now: at(t))
        }
        #expect(test.source == .car)
        #expect(test.phase == .finished)
        #expect(near(test.results.zeroTo200, 20, 0.02))
    }

    @Test func gpsGate() {
        let good = AccelerationTest.gpsIsGood(speed: 10, horizontalAccuracy: 5, speedAccuracy: 0.3)
        let noSpeed = AccelerationTest.gpsIsGood(speed: -1, horizontalAccuracy: 5, speedAccuracy: 0.3)
        let unknown = AccelerationTest.gpsIsGood(speed: 10, horizontalAccuracy: 5, speedAccuracy: -1)
        let wide = AccelerationTest.gpsIsGood(speed: 10, horizontalAccuracy: 40, speedAccuracy: 0.3)
        #expect(good && !noSpeed && !unknown && !wide)
    }

    @Test func runsPersistNewestFirstAndDelete() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("patrolhud-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = AccelerationRunStore(directory: dir)
        let old = AccelerationRun(date: at(0), results: AccelerationResults(zeroTo100: 8.4), source: .car)
        let new = AccelerationRun(date: at(60), results: AccelerationResults(hundredTo200: 15), source: .gps)
        try store.save(old)
        try store.save(new)
        try Data("junk".utf8).write(to: dir.appendingPathComponent("run-bad.json"))
        let listed = AccelerationRunStore(directory: dir).list()
        #expect(listed == [new, old])
        try store.delete(new.id)
        try store.delete(new.id)
        let left = store.list()
        #expect(left == [old])
    }

    @Test func pollFocusAsksForSpeedAndCoolantEveryFiveSeconds() {
        let speed = PollItem(key: .standard(.speed), command: "010D", pollClass: .fast)
        let rpm = PollItem(key: .standard(.rpm), command: "010C", pollClass: .fast)
        let coolant = PollItem(key: .standard(.coolant), command: "0105", pollClass: .slow)
        var s = PollScheduler(items: [rpm, coolant, speed])
        var clock = 0.0
        func order(_ n: Int, step: Double) -> [MetricKey] {
            var seen: [MetricKey] = []
            for _ in 0..<n {
                clock += step
                guard let item = s.next(now: at(clock)) else { continue }
                seen.append(item.key)
                s.didComplete(item, at: at(clock))
            }
            return seen
        }
        func keys(_ n: Int) -> Set<MetricKey> { Set(order(n, step: 1)) }
        s.focus = .standard(.speed)
        // 8 requests per second for 20 s: coolant at once, then every 5 s; speed gets every other slot.
        let focused = order(160, step: 0.125)
        let coolantSlots = focused.indices.filter { focused[$0] == .standard(.coolant) }
        #expect(coolantSlots == [0, 40, 80, 120])
        let speedCount = focused.filter { $0 == .standard(.speed) }.count
        #expect(speedCount == 156)
        s.focus = nil
        let normal = keys(6)
        #expect(normal.count == 3)
        s.focus = .standard(.maf)   // not polled by this car: carry on as usual
        let fallback = keys(6)
        #expect(fallback.count == 3)
        s.remove(.standard(.coolant))   // no coolant on this car: speed only
        s.focus = .standard(.speed)
        let speedOnly = keys(12)
        #expect(speedOnly == [.standard(.speed)])
    }
}
