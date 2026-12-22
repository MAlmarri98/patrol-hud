// AccelerationTest.swift. 0-100, 100-200, 0-200 km/h and quarter mile from timestamped speed samples (pure logic).
import Foundation

public enum AccelerationSource: String, Codable, Sendable { case car, gps }

/// One speed sample. GPS samples must already have passed `AccelerationTest.gpsIsGood`.
public struct AccelerationPoint: Sendable, Equatable {
    public var time: Date
    public var kmh: Double
    public var source: AccelerationSource

    public init(time: Date, kmh: Double, source: AccelerationSource) {
        self.time = time
        self.kmh = kmh
        self.source = source
    }
}

/// Seconds; nil = not reached or not measurable (rolling start).
public struct AccelerationResults: Codable, Sendable, Equatable {
    public var zeroTo100: Double?
    public var hundredTo200: Double?
    public var zeroTo200: Double?
    public var quarterMile: Double?
    public var trapSpeedKmh: Double?

    public init(zeroTo100: Double? = nil, hundredTo200: Double? = nil, zeroTo200: Double? = nil,
                quarterMile: Double? = nil, trapSpeedKmh: Double? = nil) {
        self.zeroTo100 = zeroTo100
        self.hundredTo200 = hundredTo200
        self.zeroTo200 = zeroTo200
        self.quarterMile = quarterMile
        self.trapSpeedKmh = trapSpeedKmh
    }

    public var isEmpty: Bool { zeroTo100 == nil && hundredTo200 == nil && zeroTo200 == nil && quarterMile == nil }
}

public enum AccelerationPhase: Sendable, Equatable {
    /// Waiting for a standstill, or for 100 km/h to be passed (rolling 100-200).
    case armed
    /// Standing still, the run starts by itself.
    case ready
    case running
    case finished
    case cancelled(AccelerationCancelReason)

    public var isActive: Bool {
        switch self {
        case .armed, .ready, .running: true
        case .finished, .cancelled: false
        }
    }
}

public enum AccelerationCancelReason: Sendable, Equatable { case user, slowedDown, signalLost, timeout }

/// Both speed sources are timed side by side and never mixed: a result comes entirely from GPS or from the car.
/// GPS wins while its signal stays good, otherwise the car's own speed is used.
public struct AccelerationTest: Sendable {
    public static let quarterMileMeters = 402.336
    /// The test gives up when no run starts within this time (normal polling is paused meanwhile).
    public static let armTimeout: TimeInterval = 180
    public static let runTimeout: TimeInterval = 90
    /// A longer hole in the samples breaks a run. GPS delivers about one fix per second.
    public static let maxGap: TimeInterval = 2.5

    private var car = AccelerationTrack()
    private var gps = AccelerationTrack()
    private let armedAt: Date
    private var ended: AccelerationPhase?
    private var endedSource: AccelerationSource?

    public init(now: Date) { armedAt = now }

    /// Accuracy gate for phone GPS speed (metres, metres per second; negative means invalid in CoreLocation).
    public static func gpsIsGood(speed: Double, horizontalAccuracy: Double, speedAccuracy: Double) -> Bool {
        speed >= 0 && (0...15).contains(horizontalAccuracy) && (0...0.8).contains(speedAccuracy)
    }

    public var source: AccelerationSource {
        if let endedSource { return endedSource }
        guard gps.isUsable else { return .car }
        guard car.isUsable else { return .gps }
        // A source that saw the standing start beats one that only joined while moving.
        if car.hasStandingStart != gps.hasStandingStart, car.isRunning || gps.isRunning {
            return gps.hasStandingStart ? .gps : .car
        }
        return .gps
    }

    private var chosen: AccelerationTrack { source == .gps ? gps : car }

    public var phase: AccelerationPhase {
        if let ended { return ended }
        if chosen.isRunning { return .running }
        return chosen.isStandingStill ? .ready : .armed
    }

    public var results: AccelerationResults { chosen.results }
    public var speedKmh: Double? { chosen.last?.kmh }
    /// Start of the clock: the estimated launch, or passing 100 km/h on a rolling start.
    public var startedAt: Date? { chosen.startedAt }
    public var isRolling: Bool { chosen.isRunning && !chosen.hasStandingStart }

    public mutating func add(_ p: AccelerationPoint) {
        guard ended == nil, p.kmh.isFinite, p.kmh >= 0 else { return }
        switch p.source {
        case .car: car.add(p)
        case .gps: gps.add(p)
        }
        evaluate(now: p.time)
    }

    /// Call regularly: detects lost samples and timeouts when nothing arrives.
    public mutating func tick(now: Date) {
        guard ended == nil else { return }
        car.checkGap(now: now)
        gps.checkGap(now: now)
        evaluate(now: now)
    }

    /// Stops the test. Times already reached are kept (`finished`).
    public mutating func cancel(_ reason: AccelerationCancelReason = .user) {
        guard ended == nil else { return }
        finish(results.isEmpty ? .cancelled(reason) : .finished)
    }

    private mutating func evaluate(now: Date) {
        let track = chosen
        if let end = track.end {
            finish(end == .complete || !track.results.isEmpty ? .finished : .cancelled(end.reason))
        } else if let start = track.startedAt {
            if now.timeIntervalSince(start) > Self.runTimeout {
                finish(track.results.isEmpty ? .cancelled(.timeout) : .finished)
            }
        } else if now.timeIntervalSince(armedAt) > Self.armTimeout {
            finish(.cancelled(.timeout))
        }
    }

    private mutating func finish(_ phase: AccelerationPhase) {
        endedSource = source
        ended = phase
    }
}

/// The timing of one speed source.
struct AccelerationTrack: Sendable {
    enum End: Sendable, Equatable {
        case complete, slowedDown, signalLost
        var reason: AccelerationCancelReason { self == .signalLost ? .signalLost : .slowedDown }
    }

    /// Below this the car counts as standing (GPS noise; the car's own value steps by 2 km/h).
    static let stillKmh = 1.5
    /// The launch is worked out from the samples up to this speed.
    static let launchFitKmh = 10.0
    /// Creeping longer than this without reaching `launchFitKmh` is not a launch.
    static let maxCreep: TimeInterval = 3
    /// Rounding can hide the first moments of movement, so the launch may lie this long before the last zero.
    static let hiddenStart: TimeInterval = 0.5
    static let dropKmh = 8.0

    private(set) var last: AccelerationPoint?
    private(set) var end: End?
    private(set) var results = AccelerationResults()
    private(set) var hasStandingStart = false
    private var lastStill: Date?
    private var rising: [AccelerationPoint] = []
    private var launch: Date?
    private var passed100: Date?
    private var peak = 0.0
    private var meters = 0.0

    /// Has samples and has not lost its signal.
    var isUsable: Bool { last != nil && end != .signalLost }
    var isRunning: Bool { launch != nil || !rising.isEmpty || passed100 != nil }
    var isStandingStill: Bool { lastStill != nil && rising.isEmpty && launch == nil }
    var startedAt: Date? { launch ?? rising.first?.time ?? passed100 }

    mutating func checkGap(now: Date) {
        guard let last, end == nil, now.timeIntervalSince(last.time) > AccelerationTest.maxGap else { return }
        if isRunning { end = .signalLost } else { self = AccelerationTrack() }
    }

    mutating func add(_ p: AccelerationPoint) {
        guard end == nil else { return }
        if let last, p.time <= last.time { return }
        checkGap(now: p.time)
        guard end == nil else { return }
        let previous = last
        last = p

        if launch != nil {
            if let previous { advance(from: previous, to: p) }
        } else if p.kmh < Self.stillKmh {
            // Standing (again): a crawl that stopped is not a run.
            self = AccelerationTrack()
            last = p
            lastStill = p.time
            hasStandingStart = true
        } else if let still = lastStill {
            rising.append(p)
            if p.time.timeIntervalSince(rising[0].time) > Self.maxCreep, p.kmh < Self.launchFitKmh {
                self = AccelerationTrack()   // crept off: needs a new standstill
                last = p
            } else if rising.count >= 2, p.kmh >= Self.launchFitKmh {
                begin(at: Self.launchTime(rising, lastStill: still))
            }
        } else if let previous {
            roll(from: previous, to: p)
        }
    }

    // MARK: Standing start

    /// Least-squares line through the first rising samples, taken back to 0 km/h.
    static func launchTime(_ points: [AccelerationPoint], lastStill: Date) -> Date {
        let first = points[0].time
        let ts = points.map { $0.time.timeIntervalSince(first) }
        let n = Double(points.count)
        let tMean = ts.reduce(0, +) / n
        let vMean = points.map(\.kmh).reduce(0, +) / n
        var top = 0.0, bottom = 0.0
        for (t, p) in zip(ts, points) {
            top += (t - tMean) * (p.kmh - vMean)
            bottom += (t - tMean) * (t - tMean)
        }
        guard bottom > 0, top > 0 else { return lastStill }
        let zero = tMean - vMean * bottom / top
        let earliest = lastStill.timeIntervalSince(first) - hiddenStart
        return first.addingTimeInterval(min(0, max(earliest, zero)))
    }

    private mutating func begin(at time: Date) {
        launch = time
        var from = AccelerationPoint(time: time, kmh: 0, source: rising[0].source)
        for p in rising where p.time > time {
            advance(from: from, to: p)
            from = p
        }
    }

    /// Speed is taken as linear between two samples.
    private mutating func advance(from a: AccelerationPoint, to b: AccelerationPoint) {
        guard let launch else { return }
        let offset = a.time.timeIntervalSince(launch)
        let dt = b.time.timeIntervalSince(a.time)
        if results.zeroTo100 == nil, let t = Self.crossing(100, a, b) { results.zeroTo100 = offset + t }
        if results.zeroTo200 == nil, let t = Self.crossing(200, a, b) {
            results.zeroTo200 = offset + t
            if let hundred = results.zeroTo100 { results.hundredTo200 = offset + t - hundred }
        }
        let v0 = a.kmh / 3.6, v1 = b.kmh / 3.6
        let step = (v0 + v1) / 2 * dt
        let missing = AccelerationTest.quarterMileMeters - meters
        if results.quarterMile == nil, step >= missing, step > 0 {
            // v0 t + acc t^2 / 2 = missing, in the form that stays stable for acc near 0.
            let acc = (v1 - v0) / dt
            let vEnd = max(0, v0 * v0 + 2 * acc * missing).squareRoot()
            results.quarterMile = offset + 2 * missing / (v0 + vEnd)
            results.trapSpeedKmh = vEnd * 3.6
        }
        meters += step
        peak = max(peak, b.kmh)
        if results.zeroTo200 != nil, results.quarterMile != nil {
            end = .complete
        } else if b.kmh < peak - Self.dropKmh || b.kmh < Self.stillKmh {
            end = .slowedDown
        }
    }

    // MARK: Rolling start (100-200 only)

    private mutating func roll(from a: AccelerationPoint, to b: AccelerationPoint) {
        if let start = passed100 {
            peak = max(peak, b.kmh)
            if let t = Self.crossing(200, a, b) {
                results.hundredTo200 = a.time.addingTimeInterval(t).timeIntervalSince(start)
                end = .complete
            } else if b.kmh < 100 {
                passed100 = nil   // passing 100 again restarts the clock
                peak = 0
            } else if b.kmh < peak - Self.dropKmh {
                end = .slowedDown
            }
        } else if let t = Self.crossing(100, a, b) {
            passed100 = a.time.addingTimeInterval(t)
            peak = b.kmh
        }
    }

    /// Seconds after `a` at which the speed rises through `kmh`.
    static func crossing(_ kmh: Double, _ a: AccelerationPoint, _ b: AccelerationPoint) -> Double? {
        guard a.kmh < kmh, b.kmh >= kmh else { return nil }
        return b.time.timeIntervalSince(a.time) * (kmh - a.kmh) / (b.kmh - a.kmh)
    }
}
