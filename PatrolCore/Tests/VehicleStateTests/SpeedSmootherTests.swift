import Foundation
import Testing
@testable import VehicleState

@Suite struct SpeedSmootherTests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 1_000_000)
    private let period = 0.25

    /// Feeds one sample per period and returns the rounded number at 60 fps, plus `tail` seconds without data.
    private func run(_ samples: [Double], tail: Double = 0) -> [Int] {
        var s = SpeedSmoother()
        var out: [Int] = []
        let frames = Int((Double(samples.count) * period + tail) * 60)
        var next = 0
        for f in 0..<frames {
            let t = Double(f) / 60
            while next < samples.count, Double(next) * period <= t {
                s.add(samples[next], at: t0.addingTimeInterval(Double(next) * period))
                next += 1
            }
            if let v = s.value(at: t0.addingTimeInterval(t)) { out.append(Int(v.rounded())) }
        }
        return out
    }

    private func distinct(_ v: [Int]) -> [Int] {
        v.reduce(into: []) { if $0.last != $1 { $0.append($1) } }
    }

    @Test func emptyIsNil() {
        let v = SpeedSmoother().value(at: t0)
        #expect(v == nil)
    }

    @Test func risingPassesThroughEveryNumber() {
        let shown = distinct(run([60, 62, 64, 66, 68, 70, 70, 70, 70, 70]))
        #expect(shown == Array(60...70))
    }

    @Test func fallingPassesThroughEveryNumber() {
        let shown = distinct(run([70, 68, 66, 64, 62, 60, 60, 60, 60, 60]))
        #expect(shown == Array((60...70).reversed()))
    }

    @Test func slowRiseIsPacedAndMonotonic() {
        let shown = distinct(run([60, 60, 62, 62, 64, 64, 66, 66, 68, 68, 68, 68]))
        #expect(shown == Array(60...68))
    }

    @Test func steadyNeverMoves() {
        let shown = distinct(run(Array(repeating: 100, count: 40), tail: 1))
        #expect(shown == [100])
    }

    @Test func ditherDoesNotFlicker() {
        let samples = (0..<80).map { $0 % 2 == 0 ? 100.0 : 102.0 }
        let shown = distinct(run(samples))
        #expect(shown == [100, 101, 102])
        let uneven = (0..<80).map { ($0 / 3) % 2 == 0 ? 100.0 : 102.0 }
        let shownUneven = distinct(run(uneven))
        #expect(shownUneven == [100, 101, 102])
    }

    @Test func sustainedOneStepReversalIsShown() {
        let last = run([58, 60, 62] + Array(repeating: 60, count: 8)).last
        #expect(last == 60)
    }

    @Test func brakingAfterAccelerationIsShownWithinOneMoreSample() {
        // 62 then braking: 60 is held, 56 (sample 4, t = 1.0) is shown by t = 1.25.
        let shown = run([58, 60, 62, 60, 56])
        let last = shown.last
        #expect(last == 56)
    }

    @Test func respondsOnTheFirstStepFromSteady() {
        var s = SpeedSmoother()
        for i in 0...20 { s.add(60, at: t0.addingTimeInterval(Double(i) * period)) }
        let step = t0.addingTimeInterval(21 * period)
        s.add(62, at: step)
        let soon = s.value(at: step.addingTimeInterval(0.1)) ?? 0
        let done = s.value(at: step.addingTimeInterval(0.3)) ?? 0
        #expect(soon > 60.5)
        #expect(done == 62)
        let trend = s.trend(at: step)
        #expect(trend == .rising)
        let later = s.trend(at: step.addingTimeInterval(1.5))
        #expect(later == .steady)
    }

    @Test func stopsAtExactlyZeroAndNeverNegative() {
        var s = SpeedSmoother()
        let samples: [Double] = [24, 18, 12, 6, 2, 0]
        for (i, v) in samples.enumerated() { s.add(v, at: t0.addingTimeInterval(Double(i) * period)) }
        let stop = t0.addingTimeInterval(5 * period)
        var lowest = Double.infinity
        for f in 0..<120 { lowest = min(lowest, s.value(at: stop.addingTimeInterval(Double(f) / 60)) ?? -1) }
        #expect(lowest == 0)
        let settled = s.value(at: stop.addingTimeInterval(0.25))
        #expect(settled == 0)
        s.add(-4, at: stop.addingTimeInterval(period))
        let negative = s.value(at: stop.addingTimeInterval(1))
        #expect(negative == 0)
    }

    @Test func neverPassesTheLastSample() {
        // Hard acceleration, then the speed levels off.
        let shown = run([0, 4, 8, 12, 18, 24, 30, 30, 30, 30, 30], tail: 1)
        let top = shown.max()
        #expect(top == 30)
        let low = run([90, 80, 70, 60, 50, 50, 50, 50], tail: 1).min()
        #expect(low == 50)
    }

    @Test func extrapolationIsLimitedAndFreezesWithoutData() {
        var s = SpeedSmoother()
        for i in 0...6 { s.add(Double(40 + i * 6), at: t0.addingTimeInterval(Double(i) * period)) }
        let last = t0.addingTimeInterval(6 * period)
        var highest = 0.0
        for f in 0..<600 { highest = max(highest, s.value(at: last.addingTimeInterval(Double(f) / 60)) ?? 0) }
        #expect(highest > 76)
        #expect(highest <= 76 + SpeedSmoother.maxLeadKmh)
        let frozen = s.value(at: last.addingTimeInterval(60))
        #expect(frozen == 76)
        let trend = s.trend(at: last.addingTimeInterval(60))
        #expect(trend == .steady)
    }

    @Test func resumesAtTheRealValueAfterAGap() {
        var s = SpeedSmoother()
        s.add(100, at: t0)
        s.add(40, at: t0.addingTimeInterval(10))
        let v = s.value(at: t0.addingTimeInterval(10))
        #expect(v == 40)
    }

    @Test func repeatedAndOldTimestampsAreIgnored() {
        var s = SpeedSmoother()
        s.add(50, at: t0)
        let before = s
        s.add(80, at: t0)
        s.add(80, at: t0.addingTimeInterval(-1))
        s.add(.nan, at: t0.addingTimeInterval(1))
        let same = s == before
        #expect(same)
    }

    // MARK: Fusion

    /// Drives a true speed through a 2 km/h car sensor at 4 Hz and, when given, GPS at 1 Hz (`gps` returns km/h and m/s
    /// accuracy, nil for no fix; it is asked for the speed 0.4 s before the fix, like the real receiver delay).
    private func drive(_ seconds: Double, truncating: Bool = false, car: (Double) -> Double, gps: (Double) -> (Double, Double)? = { _ in nil },
                       rpm: (Double) -> Double? = { _ in nil }, throttle: (Double) -> Double? = { _ in nil })
        -> (shown: [(t: Double, v: Int)], s: SpeedSmoother) {
        var s = SpeedSmoother()
        var out: [(t: Double, v: Int)] = []
        for tick in 0..<Int(seconds * 60) {
            let t = Double(tick) / 60, at = t0.addingTimeInterval(t)
            if tick % 60 == 30, let g = gps(max(t - GPSSpeedTrack.latency, 0)) { s.addGPS(kmh: g.0, speedAccuracy: g.1, at: at) }
            if tick % 15 == 0 {
                if let r = rpm(t) { s.addRPM(r, at: at) }
                if let p = throttle(t) { s.addThrottle(p, at: at) }
                s.add((car(t) / 2).rounded(truncating ? .down : .toNearestOrAwayFromZero) * 2, at: at)
            }
            if let v = s.value(at: at) { out.append((t, Int(v.rounded()))) }
        }
        return (out, s)
    }

    private func numbers(_ d: [(t: Double, v: Int)], from: Double = 0) -> [Int] {
        distinct(d.filter { $0.t >= from }.map(\.v))
    }

    /// Steady 80, then +0.8 km/h per second from t = 20.
    private func slowRise(_ t: Double) -> Double { t < 20 ? 80 : 80 + (t - 20) * 0.8 }

    @Test func gpsTimesTheNumbersBetweenCarSteps() {
        // Mean distance from the true speed must improve.
        func error(_ d: [(t: Double, v: Int)]) -> Double {
            let e = d.filter { $0.t > 21 }.map { abs(Double($0.v) - slowRise($0.t)) }
            return e.reduce(0, +) / Double(e.count)
        }
        // The sensor may round or cut off; neither is known, so both must gain.
        for truncating in [false, true] {
            let alone = drive(30, truncating: truncating, car: slowRise)
            let fused = drive(30, truncating: truncating, car: slowRise, gps: { (self.slowRise($0), 0.2) })
            let shown = numbers(fused.shown)
            #expect(shown == Array(80...(shown.last ?? 0)))
            let a = error(alone.shown), f = error(fused.shown)
            #expect(f < a * 0.9)
        }
    }

    @Test func gpsDropoutFallsBackToTheCar() {
        let car: (Double) -> Double = { t in t < 20 ? 80 : min(80 + (t - 20) * 0.8, 81) - 0.1 }
        // Car stays on 80 while GPS shows 81, then the tunnel: back to the car value, once.
        let d = drive(40, car: car, gps: { $0 < 26 ? (min(car($0) + 0.1, 81), 0.2) : nil })
        let last = d.shown.last?.v
        #expect(last == 80)
        let changes = numbers(d.shown).count
        #expect(changes <= 3)
        let never = drive(40, car: car)
        let only = numbers(never.shown)
        #expect(only == [80])
    }

    @Test func noisyOrInvalidGPSNeverMovesASteadyNumber() {
        let noise: [Double] = [0, 3, -2, 1, -3, 2, -1, 3, -3, 0, 2]
        for accuracy in [0.9, 5, -1] {
            let d = drive(60, car: { _ in 100 }, gps: { (100 + noise[Int($0) % noise.count], accuracy) })
            let shown = numbers(d.shown)
            #expect(shown == [100])
        }
        let invalid = drive(20, car: { _ in 100 }, gps: { _ in (-3.6, 0.2) })
        let shown = numbers(invalid.shown)
        #expect(shown == [100])
    }

    @Test func learnsTheScaleAndStaysOnTheCarNumber() {
        // GPS reads 5 % more than the car: bigger tyres.
        let d = drive(60, car: { _ in 100 }, gps: { _ in (105, 0.3) })
        let shown = numbers(d.shown)
        #expect(shown == [100])
        let ratio = d.s.gps.ratio
        #expect(abs(ratio - 1.05) < 0.005)
        var kept = d.s
        kept.reset()
        let afterReset = kept.gps.ratio
        #expect(afterReset == ratio)
        let bounded = drive(60, car: { _ in 100 }, gps: { _ in (118, 0.3) }).s.gps.ratio
        #expect(bounded <= 1.1)
    }

    @Test func revvingInNeutralStaysAtZero() {
        let d = drive(20, car: { _ in 0 }, gps: { _ in (0.8, 0.3) },
                      rpm: { 1500 + 700 * sin($0 * 2) }, throttle: { 20 + 20 * sin($0 * 2) })
        let shown = numbers(d.shown)
        #expect(shown == [0])
    }

    /// Rising to 90, then one step back from t = 5 after the foot comes off at t = 4.5.
    private func lift(_ t: Double) -> Double { t < 4 ? 82 + t * 2 : (t < 5 ? 90 : 88) }
    private func firstTime(_ d: [(t: Double, v: Int)], below v: Int, after: Double) -> Double {
        d.first { $0.t > after && $0.v < v }?.t ?? .infinity
    }

    @Test func throttleLiftShowsTheFallSooner() {
        let pedal: (Double) -> Double = { $0 < 1 ? 5 : ($0 < 4.5 ? 40 : 5) }
        let plain = firstTime(drive(8, car: lift).shown, below: 90, after: 4.8)
        let hinted = firstTime(drive(8, car: lift, throttle: pedal).shown, below: 90, after: 4.8)
        #expect(plain > 5.9)
        #expect(hinted < plain - 0.4)
        #expect(hinted >= 5.3)
        // Lifting while the car keeps its speed (downhill) changes nothing.
        let held = numbers(drive(12, car: { _ in 90 }, throttle: pedal).shown)
        #expect(held == [90])
    }

    @Test func gpsConfirmsAReversal() {
        let car: (Double) -> Double = { $0 < 5 ? 80 + $0 * 2 : max(90 - ($0 - 5) * 1.5, 80) }
        let gps: (Double) -> (Double, Double)? = { (car($0), 0.1) }
        let plain = firstTime(drive(12, car: car).shown, below: 89, after: 5)
        let fused = firstTime(drive(12, car: car, gps: gps).shown, below: 89, after: 5)
        #expect(fused <= plain)
    }

    @Test func gearShiftRPMDropIsNotASlowdown() {
        // Upshift at t = 4 drops RPM by a quarter; one low car sample at t = 4.5 must stay hidden.
        let rpm: (Double) -> Double = { $0 < 4 ? 2400 + $0 * 150 : 2250 + ($0 - 4) * 60 }
        let car: (Double) -> Double = { t in
            if t >= 4.5, t < 5 { return 66 }
            return t < 4 ? 60 + t * 2 : 68
        }
        let shown = numbers(drive(9, car: car, rpm: rpm).shown)
        #expect(shown == shown.sorted())
        #expect(shown.last == 68)
    }

    @Test func steadyCruiseWithEverySignalDoesNotFlicker() {
        // Wobbles around a car step boundary with GPS, RPM and pedal all slightly alive.
        let truth: (Double) -> Double = { 101 + 0.3 * sin($0 * 1.3) }
        let d = drive(90, car: truth, gps: { (truth($0) * 1.03 + 0.2 * sin($0 * 7), 0.3) },
                      rpm: { 2300 + 12 * sin($0 * 1.3) }, throttle: { 22 + sin($0 * 3) })
        let shown = numbers(d.shown, from: 5)
        // The car alone changes digits on every wobble here.
        let carOnly = numbers(drive(90, car: truth).shown, from: 5).count
        #expect(shown.count == 1)
        #expect(carOnly > 10)
    }

    @Test func overLimitLatchHoldsThroughDither() {
        var latch = OverLimitLatch()
        let start = latch.update(isOver: false, now: t0)
        let on = latch.update(isOver: true, now: t0)
        let held = latch.update(isOver: false, now: t0.addingTimeInterval(0.5))
        let off = latch.update(isOver: false, now: t0.addingTimeInterval(1.1))
        #expect(!start)
        #expect(on)
        #expect(held)
        #expect(!off)
    }
}
