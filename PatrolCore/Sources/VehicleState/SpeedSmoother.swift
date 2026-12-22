// SpeedSmoother.swift. Display-only smoothing of the quantised vehicle speed (Consult 0x1102 moves in 2 km/h steps).
// Feed it the real samples, then ask for the number to draw at each display frame. Never use it for trips,
// fuel, acceleration timing or alerts. Pure and deterministic: evaluating does not change any state.
// The car speed is always the reference. Optional GPS speed can fill in the odd number between two car steps and
// confirm a reversal early; optional RPM/throttle only shorten waiting. None of them moves the number on its own.
import Foundation

public struct SpeedSmoother: Sendable, Equatable {
    public enum Trend: Sendable, Equatable { case steady, rising, falling }

    /// How far past the last sample a trend may be projected (seconds).
    public static let maxExtrapolation: TimeInterval = 0.25
    /// Projection cap (km/h). Below 0.5, so the rounded number never passes the last accepted sample.
    public static let maxLeadKmh: Double = 0.49
    /// Longest glide between two values (seconds), used for slow, even speed changes.
    public static let maxGlide: TimeInterval = 0.6
    /// A one-step reversal must last this long to be shown; a bigger change, or a stop, is shown at once.
    public static let reversalHold: TimeInterval = 1.0
    /// With the reading unchanged this long, the direction is forgotten: the next step is shown at once.
    public static let settleTime: TimeInterval = 3.0
    /// Unchanged this long means the trend is steady.
    public static let steadyAfter: TimeInterval = 1.0
    /// After a gap this long the display holds the last sample and the next sample is taken as is.
    public static let gapLimit: TimeInterval = 2.0
    /// Hold for a one-step reversal when RPM/throttle point the same way (the car must still report it throughout).
    public static let hintedReversalHold: TimeInterval = 0.3
    /// Hold for a one-step reversal while GPS shows a constant speed: the sensor is dithering on a step boundary.
    static let steadyReversalHold: TimeInterval = 2.5
    /// Longest glide when GPS shows the real speed is still on its way to the new car step.
    static let maxGPSGlide: TimeInterval = 1.2
    /// GPS must be this far (km/h) from the car step to show the number in between; less when hints agree.
    static let gpsMargin: Double = 0.7
    static let hintedGPSMargin: Double = 0.45
    /// Back within this distance, the display returns to the car step.
    static let gpsReturn: Double = 0.2
    /// Car reading unchanged this long before a fix may teach the GPS/car scale.
    static let learnAfter: TimeInterval = 3.0

    private static let periodRange: ClosedRange<TimeInterval> = 0.08...0.4

    /// Sensor step: 2 km/h until an odd value proves a finer sensor (standard OBD PID 0D).
    private var quantum: Double = 2
    private var period: TimeInterval = 0.25
    private var lastSample: Date?
    /// Last accepted sample value: where the display settles.
    private var stable: Double?
    private var direction: Double = 0
    private var changedAt: Date = .distantPast
    /// Last time the reading changed or disagreed with `stable`.
    private var activeAt: Date = .distantPast
    /// Start of the current run of held-back one-step reversals.
    private var heldSince: Date?
    private var glideFrom: Double = 0
    private var glideTo: Double = 0
    private var glideStart: Date = .distantPast
    private var glideTime: TimeInterval = 0
    private(set) var gps = GPSSpeedTrack()
    private var hints = SpeedTrendHints()
    /// -1, 0 or 1 km/h from `stable`, set by GPS between two car steps.
    private var offset: Double = 0

    public init() {}

    /// Forgets the current speed. The learned GPS/car scale is kept.
    public mutating func reset() {
        var track = gps
        track.clearFixes()
        self = SpeedSmoother()
        gps = track
    }

    /// Adds a GPS speed. Invalid (negative), inaccurate or repeated fixes are ignored. It takes effect with the next
    /// car sample, never by itself. `speedAccuracy` is in m/s, as reported by the receiver.
    public mutating func addGPS(kmh: Double, speedAccuracy: Double, at date: Date) {
        guard let fix = gps.add(kmh: kmh, speedAccuracy: speedAccuracy, at: date, carKmh: stable) else { return }
        guard let s = stable, let lastSample, heldSince == nil,
              fix.time.timeIntervalSince(changedAt) >= Self.learnAfter,
              fix.time.timeIntervalSince(lastSample) <= 1, gps.direction(at: date) == 0 else { return }
        gps.learn(fix, carKmh: s)
    }

    /// Trend hint only.
    public mutating func addRPM(_ value: Double, at date: Date) { hints.addRPM(value, at: date) }

    /// Trend hint only. Percent or volts.
    public mutating func addThrottle(_ value: Double, at date: Date) { hints.addThrottle(value, at: date) }

    /// Adds a real sample. Repeated or older timestamps are ignored, so it is safe to call every frame.
    public mutating func add(_ value: Double, at date: Date) {
        guard value.isFinite else { return }
        if let lastSample, date <= lastSample { return }
        let x = max(value, 0)
        if x.truncatingRemainder(dividingBy: 2) != 0 { quantum = 1 }

        guard let s = stable, let previous = lastSample,
              date.timeIntervalSince(previous) <= Self.gapLimit else {
            snap(to: x, at: date)
            return
        }
        let gap = date.timeIntervalSince(previous)
        lastSample = date
        period = min(max(period + 0.3 * (gap - period), Self.periodRange.lowerBound), Self.periodRange.upperBound)

        if x == s {
            heldSince = nil
            if date.timeIntervalSince(activeAt) > Self.settleTime { direction = 0 }
            setOffset(gpsOffset(for: s, at: date), at: date)
            return
        }

        let newDirection: Double = x > s ? 1 : -1
        let reversal = newDirection == -direction && date.timeIntervalSince(activeAt) <= Self.settleTime
        activeAt = date
        if reversal, x > 0, abs(x - s) <= quantum {
            let since = heldSince ?? date
            heldSince = since
            if date.timeIntervalSince(since) < hold(for: newDirection, at: date) {
                setOffset(0, at: date)
                return
            }
        }
        accept(x, from: s, direction: newDirection, at: date)
    }

    /// Continuous display speed (km/h) at `now`; nil before the first sample. Holds the last sample when data stops.
    public func value(at now: Date) -> Double? {
        guard let stable, let lastSample else { return nil }
        if now.timeIntervalSince(lastSample) > Self.gapLimit { return stable }
        guard glideTime > 0 else { return glideTo }
        let f = min(max(now.timeIntervalSince(glideStart) / glideTime, 0), 1)
        return max(f >= 1 ? glideTo : glideFrom + (glideTo - glideFrom) * f, 0)
    }

    public func trend(at now: Date) -> Trend {
        guard direction != 0, now.timeIntervalSince(changedAt) <= Self.steadyAfter else { return .steady }
        return direction > 0 ? .rising : .falling
    }

    /// GPS measuring the same change confirms it at once; hints only shorten the wait.
    private func hold(for newDirection: Double, at date: Date) -> TimeInterval {
        if gps.direction(at: date) == newDirection { return 0 }
        if hints.direction(at: date) == newDirection { return Self.hintedReversalHold }
        return gps.isSteady(at: date) ? Self.steadyReversalHold : Self.reversalHold
    }

    /// Between two 2 km/h steps, GPS can show that the speed is already on its way to the next one.
    private func gpsOffset(for s: Double, at date: Date) -> Double {
        // A fix from before the last car step says nothing about the time since.
        guard s > 0, quantum == 2, gps.isFresh(at: date), let level = gps.level(), level.time >= changedAt else { return 0 }
        let raw = level.raw - s, fitted = level.fitted - s
        if offset != 0 { return fitted * offset > Self.gpsReturn ? offset : 0 }
        let trend = gps.direction(at: date), hint = hints.direction(at: date)
        guard trend != 0, hint != -trend else { return 0 }
        let margin = hint == trend ? Self.hintedGPSMargin : Self.gpsMargin
        return min(raw * trend, fitted * trend) >= margin ? trend : 0
    }

    private mutating func setOffset(_ new: Double, at date: Date) {
        guard new != offset, let s = stable else { return }
        glideFrom = value(at: date) ?? s
        glideTo = s + new
        glideStart = date
        glideTime = period
        offset = new
    }

    private mutating func snap(to x: Double, at date: Date) {
        lastSample = date
        stable = x
        direction = 0
        offset = 0
        heldSince = nil
        changedAt = date
        activeAt = date
        glideFrom = x
        glideTo = x
        glideTime = 0
    }

    private mutating func accept(_ x: Double, from s: Double, direction newDirection: Double, at date: Date) {
        var from = value(at: date) ?? s
        let sinceChange = date.timeIntervalSince(changedAt)
        // Two changes the same way in quick succession: a real trend, so pace the digits and lean ahead a little.
        let confirmed = newDirection == direction && sinceChange <= Self.settleTime
        var lead: Double = 0
        var glide = period
        if x == 0 {
            glide = min(period, Self.maxExtrapolation)
        } else if confirmed, sinceChange > 0 {
            let rate = abs(x - s) / sinceChange
            // Foot off, or RPM/GPS already going the other way: do not lean ahead.
            let opposed = hints.direction(at: date) == -newDirection || gps.direction(at: date) == -newDirection
            lead = opposed ? 0 : min(rate * min(period, Self.maxExtrapolation), Self.maxLeadKmh)
            glide = min(max(period, sinceChange), Self.maxGlide)
        }
        // A 2 km/h step often arrives while the real speed is only halfway: let GPS time the last digit.
        // The target stays the car value.
        if quantum == 2, x > 0, abs(x - s) <= quantum,
           let wait = gps.timeToReach(x - newDirection * 0.5, direction: newDirection, at: date) {
            // Show the number in between now, and the step itself (two thirds of the way) when GPS gets there.
            let halfway = x - newDirection * 1.49
            from = newDirection > 0 ? max(from, halfway) : min(from, halfway)
            glide = min(max(period, wait * 1.5), Self.maxGPSGlide)
        }
        glideFrom = from
        glideTo = x + newDirection * lead
        glideStart = date
        glideTime = glide
        stable = x
        offset = 0
        direction = newDirection
        changedAt = date
        heldSince = nil
    }
}

/// Keeps the over-limit colour from flickering while the real speed dithers around the threshold:
/// on at once, off only after the real alert has been clear for `hold` seconds.
public struct OverLimitLatch: Sendable, Equatable {
    public static let hold: TimeInterval = 1.0
    private var lastOver: Date?

    public init() {}

    public mutating func update(isOver: Bool, now: Date) -> Bool {
        if isOver { lastOver = now; return true }
        guard let last = lastOver else { return false }
        if now.timeIntervalSince(last) < Self.hold { return true }
        lastOver = nil
        return false
    }
}
