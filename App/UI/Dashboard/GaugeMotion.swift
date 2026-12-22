// GaugeMotion.swift (WP5). Per-gauge animation state held in reference types so TimelineView frames can mutate it:
// needle smoothing, RPM peak hold (5 s, then 400 rpm/s decay) and the one-time startup sweep.
import SwiftUI

/// Drives one gauge: smooths towards the latest real sample, or follows the startup sweep.
final class GaugeDriver {
    private var smoother: NeedleSmoother
    private var last: Date?

    init(timeConstant: Double) {
        smoother = NeedleSmoother(timeConstant: timeConstant)
    }

    /// `target` nil (stale / missing / unsupported) returns nil: segOff only, never a held value.
    func fraction(target: Double?, now: Date, reduceMotion: Bool, sweep: SweepFrame?) -> Double? {
        let dt: Double
        if let last { dt = min(max(now.timeIntervalSince(last), 0), 0.1) } else { dt = 0 }
        last = now
        let v = smoother.step(towards: target, dt: dt, reduceMotion: reduceMotion)
        if let f = sweep?.fraction { return f }
        return v
    }
}

/// RPM peak-hold marker. Hold 5 s, then decay at 400 rpm/s towards the live value. Reduce Motion: jump after 5 s.
final class PeakTracker {
    static let holdSeconds = 5.0
    static let decayPerSecond = 400.0

    private(set) var peak: Double?
    private var peakAt = Date.distantPast
    private var last: Date?

    func update(live: Double?, now: Date, reduceMotion: Bool) -> Double? {
        let dt: Double
        if let last { dt = min(max(now.timeIntervalSince(last), 0), 0.1) } else { dt = 0 }
        last = now
        guard let live, live.isFinite else {
            peak = nil
            return nil
        }
        guard let p = peak else {
            peak = live
            peakAt = now
            return live
        }
        if live >= p {
            peak = live
            peakAt = now
        } else if now.timeIntervalSince(peakAt) >= Self.holdSeconds {
            if reduceMotion {
                peak = live
                peakAt = now
            } else {
                peak = max(live, p - Self.decayPerSecond * dt)
            }
        }
        return peak
    }

    func reset() {
        peak = nil
    }
}

struct SweepFrame: Equatable {
    /// nil: not sweeping (Reduce Motion cross-fade, or finished).
    var fraction: Double?
    var tickOpacity: Double
    /// True during the up phase (the hero ridge lights left to right with it).
    var isRising: Bool = false
}

/// Startup sweep (DESIGN 4): 0 to max over 0.9 s ease-out, hold 0.1 s, return over 0.7 s. Plays once per launch.
struct SweepClock: Equatable {
    var start: Date

    @MainActor private(set) static var hasPlayed = false
    @MainActor static func markPlayed() { hasPlayed = true }

    static let totalDuration = 2.2

    func frame(at date: Date, delay: Double, reduceMotion: Bool) -> SweepFrame? {
        let elapsed = date.timeIntervalSince(start)
        if reduceMotion {
            guard elapsed < 0.3 else { return nil }
            return SweepFrame(fraction: nil, tickOpacity: max(0, elapsed / 0.3))
        }
        let t = elapsed - delay
        let ticks = min(max(elapsed / 0.3, 0), 1)
        if t < 0 { return SweepFrame(fraction: 0, tickOpacity: ticks, isRising: true) }
        if t < 0.9 {
            let u = t / 0.9
            return SweepFrame(fraction: 1 - pow(1 - u, 3), tickOpacity: ticks, isRising: true)
        }
        if t < 1.0 { return SweepFrame(fraction: 1, tickOpacity: 1) }
        if t < 1.7 {
            let u = (t - 1.0) / 0.7
            let eased = u * u * (3 - 2 * u)
            return SweepFrame(fraction: 1 - eased, tickOpacity: 1)
        }
        return nil
    }
}

extension EnvironmentValues {
    @Entry var sweepClock: SweepClock? = nil
}
