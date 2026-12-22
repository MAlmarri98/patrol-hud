// SpeedFusion.swift. Supporting evidence for `SpeedSmoother` (display only): a short GPS speed track, and trend hints
// from RPM and throttle. The GPS track is a measurement; the hints only ever change how soon a measured change is shown.
import Foundation

/// Recent usable GPS speeds, with an accuracy-weighted straight-line fit and the learned GPS/car scale.
struct GPSSpeedTrack: Sendable, Equatable {
    /// A fix describes the speed this long before its timestamp (receiver filtering). Estimate, not measured on the car.
    static let latency: TimeInterval = 0.4
    /// Fixes with a worse reported speed accuracy (m/s, 1 sigma) are ignored.
    static let maxSpeedAccuracy: Double = 1.0
    /// Without a usable fix for this long, GPS is ignored (tunnel).
    static let staleAfter: TimeInterval = 2.5
    static let window: TimeInterval = 4.0
    /// GPS/car scale limits (tyre size, speedometer error).
    static let ratioRange: ClosedRange<Double> = 0.9...1.1
    /// Scale is learned only at or above this car speed (km/h), where one 2 km/h step matters least.
    static let minLearningKmh: Double = 40
    /// Fixes needed before the GPS level (not just its slope) is trusted.
    static let minLearned = 10
    /// A slope counts only when it exceeds both of these: km/h per second, and multiples of its standard error.
    static let minSlope: Double = 0.5
    static let slopeSigmas: Double = 2.5
    /// Steady: slope below this, and known at least this well (km/h per second).
    static let steadySlope: Double = 0.35
    static let maxSteadyError: Double = 0.6

    struct Fix: Sendable, Equatable { var time: Date; var kmh: Double; var sigma: Double }

    private(set) var fixes: [Fix] = []
    private(set) var ratio: Double = 1
    private(set) var learned = 0
    private var lastDate: Date?

    /// Drops the fixes, keeps the learned scale.
    mutating func clearFixes() { fixes = []; lastDate = nil }

    /// Adds a fix; returns it (time corrected for latency) when usable. `carKmh` rejects gross disagreement.
    mutating func add(kmh: Double, speedAccuracy: Double, at date: Date, carKmh: Double?) -> Fix? {
        if let lastDate, date <= lastDate { return nil }
        guard kmh.isFinite, speedAccuracy.isFinite, kmh >= 0,
              speedAccuracy >= 0, speedAccuracy <= Self.maxSpeedAccuracy else { return nil }
        lastDate = date
        if let carKmh, abs(kmh / ratio - carKmh) > 8 + 0.12 * carKmh { return nil }
        // Some receivers report 0 accuracy; never give a single fix unlimited weight.
        let fix = Fix(time: date.addingTimeInterval(-Self.latency), kmh: kmh, sigma: max(speedAccuracy * 3.6, 0.4))
        fixes.removeAll { fix.time.timeIntervalSince($0.time) > Self.window }
        fixes.append(fix)
        return fix
    }

    /// Learns the scale from a fix taken while the car reading was steady. Better fixes count more.
    mutating func learn(_ fix: Fix, carKmh: Double) {
        guard carKmh >= Self.minLearningKmh else { return }
        let sample = min(max(fix.kmh / carKmh, Self.ratioRange.lowerBound), Self.ratioRange.upperBound)
        let trust = min(1 / fix.sigma, 1)
        ratio += max(1 / Double(learned + 1), 0.03) * (learned == 0 ? 1 : trust) * (sample - ratio)
        learned = min(learned + 1, 1000)
    }

    func isFresh(at date: Date) -> Bool {
        guard let last = fixes.last else { return false }
        return date.timeIntervalSince(last.time) <= Self.staleAfter + Self.latency
    }

    /// Direction of a clear GPS speed change: 1, -1, or 0 when steady, unsure or stale.
    func direction(at date: Date) -> Double {
        guard isFresh(at: date), let f = fit(), abs(f.slope) >= Self.minSlope,
              abs(f.slope) >= Self.slopeSigmas * f.slopeError else { return 0 }
        return f.slope > 0 ? 1 : -1
    }

    /// GPS clearly shows no speed change (as opposed to not knowing).
    func isSteady(at date: Date) -> Bool {
        guard isFresh(at: date), let f = fit() else { return false }
        return abs(f.slope) <= Self.steadySlope && f.slopeError <= Self.maxSteadyError
    }

    /// Seconds until GPS (projected at its own slope) reaches `kmh` in car units, moving in `direction`.
    /// Nil when unknown or not moving that way. Negative once passed.
    func timeToReach(_ kmh: Double, direction d: Double, at date: Date) -> TimeInterval? {
        guard learned >= Self.minLearned, direction(at: date) == d, let last = fixes.last, let f = fit() else { return nil }
        return (kmh * ratio - f.atLast) / f.slope - date.timeIntervalSince(last.time)
    }

    /// Latest GPS speed in car units with its time: the latest fix and the fit at that moment, no projection.
    func level() -> (time: Date, raw: Double, fitted: Double)? {
        guard learned >= Self.minLearned, let last = fixes.last, let f = fit() else { return nil }
        return (last.time, last.kmh / ratio, f.atLast / ratio)
    }

    private func fit() -> (slope: Double, slopeError: Double, atLast: Double)? {
        guard fixes.count >= 3, let last = fixes.last, let first = fixes.first,
              last.time.timeIntervalSince(first.time) >= 1.5 else { return nil }
        var w = 0.0, wt = 0.0, wv = 0.0
        for f in fixes {
            let k = 1 / (f.sigma * f.sigma)
            w += k; wt += k * f.time.timeIntervalSince(last.time); wv += k * f.kmh
        }
        let mt = wt / w, mv = wv / w
        var tt = 0.0, tv = 0.0
        for f in fixes {
            let k = 1 / (f.sigma * f.sigma), dt = f.time.timeIntervalSince(last.time) - mt
            tt += k * dt * dt; tv += k * dt * (f.kmh - mv)
        }
        guard tt > 0 else { return nil }
        let slope = tv / tt
        return (slope, 1 / tt.squareRoot(), mv - slope * mt)
    }
}

/// Which way RPM and throttle point. Never a speed. Unit-free, so it needs no gear, tyre or sensor constants.
struct SpeedTrendHints: Sendable, Equatable {
    /// RPM change per second relative to RPM. Slower is noise; faster is a shift, slip or free revving, not road speed.
    static let rpmRate: ClosedRange<Double> = 0.015...0.25
    /// A jump this large between two samples is a gear shift: RPM is ignored for `shiftBlock`.
    static let shiftJump: Double = 0.08
    static let shiftBlock: TimeInterval = 1.0
    /// Pedal movement that counts, as a share of the throttle range seen so far.
    static let throttleMove: Double = 0.15
    static let throttleHold: TimeInterval = 1.5

    private struct Point: Sendable, Equatable { var time: Date; var value: Double }
    private var rpm: [Point] = []
    private var rpmBlockedUntil: Date = .distantPast
    private var throttle: [Point] = []
    private var throttleLow: Double?
    private var throttleHigh: Double?
    private var throttleSign: Double = 0
    private var throttleAt: Date = .distantPast

    mutating func addRPM(_ value: Double, at date: Date) {
        guard value.isFinite, value >= 0 else { return }
        if let last = rpm.last {
            guard date > last.time else { return }
            if last.value > 0, abs(value - last.value) / last.value > Self.shiftJump {
                rpm = []
                rpmBlockedUntil = date.addingTimeInterval(Self.shiftBlock)
            }
        }
        rpm.removeAll { date.timeIntervalSince($0.time) > 1.1 }
        rpm.append(Point(time: date, value: value))
    }

    /// Any unit (percent or volts): only movement relative to the range seen is used.
    mutating func addThrottle(_ value: Double, at date: Date) {
        guard value.isFinite else { return }
        if let last = throttle.last, date <= last.time { return }
        let low = min(throttleLow ?? value, value), high = max(throttleHigh ?? value, value)
        throttleLow = low
        throttleHigh = high
        throttle.removeAll { date.timeIntervalSince($0.time) > 1.2 }
        if let first = throttle.first, high - low >= 0.2 * abs(high), high > low {
            let move = (value - first.value) / (high - low)
            if abs(move) >= Self.throttleMove {
                throttleSign = move > 0 ? 1 : -1
                throttleAt = date
            }
        }
        throttle.append(Point(time: date, value: value))
    }

    /// 1 rising, -1 falling, 0 none or the two disagree.
    func direction(at date: Date) -> Double {
        let t = date.timeIntervalSince(throttleAt) <= Self.throttleHold ? throttleSign : 0
        let r = rpmDirection(at: date)
        return r == 0 ? t : (t == -r ? 0 : r)
    }

    private func rpmDirection(at date: Date) -> Double {
        guard date >= rpmBlockedUntil, let first = rpm.first, let last = rpm.last,
              date.timeIntervalSince(last.time) <= 1 else { return 0 }
        let dt = last.time.timeIntervalSince(first.time)
        let mean = (first.value + last.value) / 2
        guard dt >= 0.6, mean > 0 else { return 0 }
        let rate = (last.value - first.value) / dt / mean
        guard Self.rpmRate.contains(abs(rate)) else { return 0 }
        return rate > 0 ? 1 : -1
    }
}
