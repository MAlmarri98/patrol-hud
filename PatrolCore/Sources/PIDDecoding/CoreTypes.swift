// CoreTypes.swift (WP0). Shared value types used by every PatrolCore target and the app.
// Changes need architect approval (docs/PLAN.md section 3.0).
// Imports: Swift stdlib + Foundation only.
import Foundation

// MARK: - Identifiers

/// An OBD request identifier, e.g. mode 0x01, code 0x0C (engine RPM).
public struct PID: Hashable, Sendable, Codable {
    public let mode: UInt8
    public let code: UInt8

    public init(mode: UInt8, code: UInt8) {
        self.mode = mode
        self.code = code
    }

    /// Request text as sent to the ELM327, e.g. "010C".
    public var command: String { hexByte(mode) + hexByte(code) }
}

public enum MetricID: String, CaseIterable, Sendable, Codable {
    case rpm, coolant, speed, voltage, load, intakeTemp, throttle, maf, timing, stft1, ltft1
    /// Engine oil temperature (standard PID 015C).
    case oilTemp
    /// Derived boost. Polled through PID 010B (MAP); the reducer turns MAP kPa into bar relative to `baro`.
    case boost
    /// Barometric pressure (PID 0133). Support metric for `boost`; not offered as a gauge.
    case baro
}

public enum MetricKey: Hashable, Sendable, Codable {
    case standard(MetricID)
    case custom(UUID)
}

/// Polling priority. Intervals are defined by the ELM327 `PollScheduler` (PLAN 3.2).
public enum PollClass: Hashable, Sendable, Codable {
    case fast, medium, slow, verySlow
}

// MARK: - Samples and readings

/// One real decoded value from the vehicle. Never synthesized.
public struct Sample: Sendable, Equatable {
    public let key: MetricKey
    public let value: Double
    public let date: Date

    public init(key: MetricKey, value: Double, date: Date) {
        self.key = key
        self.value = value
        self.date = date
    }
}

/// What the UI shows for one metric. Anything other than `.fresh` is displayed as "--".
public struct Reading: Sendable, Equatable, Codable {
    public var value: Double?
    public var date: Date?
    public var status: Status

    public enum Status: Sendable, Codable {
        case fresh, stale, unsupported, missing
    }

    public init(value: Double?, date: Date?, status: Status) {
        self.value = value
        self.date = date
        self.status = status
    }

    /// No data has ever been received for this metric.
    public static let missing = Reading(value: nil, date: nil, status: .missing)
}

/// running: a fresh rpm sample >= 300.
public enum EngineStatus: String, Sendable, Codable {
    case running, off, unknown
}

public enum Scenario: String, Sendable, Codable, CaseIterable {
    case coldStart, idle, driving, overheating, lowVoltage, disconnection
}

// MARK: - Time

public protocol TimeSource: Sendable {
    func now() -> Date
    func sleep(for duration: Duration) async throws
}

public struct SystemTimeSource: TimeSource {
    public init() {}

    public func now() -> Date { Date() }

    public func sleep(for duration: Duration) async throws {
        try await Task.sleep(for: duration)
    }
}

/// Deterministic clock for tests. `sleep(for:)` suspends until `advance(by:)` moves the clock past the
/// sleeper's deadline. Sleepers are resumed in deadline order, and the clock is set to each deadline as it
/// fires, so chained sleeps inside one `advance` window also fire. Cancellation throws `CancellationError`.
public final class ManualTimeSource: TimeSource, @unchecked Sendable {
    private struct Sleeper {
        let deadline: Date
        let order: UInt64
        let continuation: CheckedContinuation<Void, any Error>
    }

    private let lock = NSLock()
    private var current: Date
    private var sleepers: [UUID: Sleeper] = [:]
    private var cancelledBeforeRegistration: Set<UUID> = []
    private var counter: UInt64 = 0
    private var overruns = 0

    /// Safety valve: the most sleepers one `advance` call will resume. A task that keeps re-registering a sleep
    /// inside the window (or a sleep too short to move the clock) would otherwise spin `advance` forever.
    public static let maxResumesPerAdvance = 20_000

    /// Number of `advance` calls that hit `maxResumesPerAdvance`. Test helpers record a failure when this grows.
    public var advanceOverruns: Int { locked { overruns } }

    public init(start: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
        self.current = start
    }

    public func now() -> Date { locked { current } }

    /// Number of tasks currently suspended in `sleep(for:)`. Useful to wait until the system under test is idle.
    public var pendingSleepers: Int { locked { sleepers.count } }

    /// Earliest deadline among suspended sleepers, or nil when none are pending.
    public var nextDeadline: Date? { locked { sleepers.values.map(\.deadline).min() } }

    /// Time from now until the earliest pending sleeper fires (zero if already due), or nil when none are pending.
    public var timeUntilNextDeadline: TimeInterval? {
        locked { sleepers.values.map(\.deadline).min().map { Swift.max($0.timeIntervalSince(current), 0) } }
    }

    /// Advances the clock to the earliest pending deadline, but by at most `cap` (and at least 1 ms).
    /// Returns the amount advanced in seconds, or nil (and does nothing) when no sleeper is pending.
    @discardableResult
    public func advanceToNextDeadline(cap: TimeInterval = .infinity) async -> TimeInterval? {
        guard let wait = timeUntilNextDeadline else { return nil }
        let seconds = Swift.max(0.001, Swift.min(wait, cap))
        await advance(by: .milliseconds(Int((seconds * 1000).rounded(.up))))
        return seconds
    }

    public func sleep(for duration: Duration) async throws {
        try Task.checkCancellation()
        if duration <= .zero {
            await Task.yield()
            return
        }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let cancelled: Bool = locked {
                    if cancelledBeforeRegistration.remove(id) != nil { return true }
                    counter += 1
                    sleepers[id] = Sleeper(
                        deadline: current.adding(duration), order: counter, continuation: continuation)
                    return false
                }
                if cancelled { continuation.resume(throwing: CancellationError()) }
            }
        } onCancel: {
            let continuation: CheckedContinuation<Void, any Error>? = locked {
                if let s = sleepers.removeValue(forKey: id) { return s.continuation }
                cancelledBeforeRegistration.insert(id)
                return nil
            }
            continuation?.resume(throwing: CancellationError())
        }
    }

    /// Moves the clock forward by `duration`, resuming due sleepers one at a time in deadline order.
    public func advance(by duration: Duration) async {
        let target: Date = locked { current.adding(duration) }
        var resumed = 0
        while true {
            if resumed >= Self.maxResumesPerAdvance {
                locked { overruns += 1 }
                break
            }
            resumed += 1
            let next: CheckedContinuation<Void, any Error>? = locked {
                let due = sleepers
                    .filter { $0.value.deadline <= target }
                    .min { ($0.value.deadline, $0.value.order) < ($1.value.deadline, $1.value.order) }
                guard let (id, sleeper) = due else { return nil }
                sleepers.removeValue(forKey: id)
                if sleeper.deadline > current { current = sleeper.deadline }
                return sleeper.continuation
            }
            guard let next else { break }
            next.resume()
            for _ in 0..<8 { await Task.yield() }   // let the woken task run up to its next suspension
        }
        locked { if target > current { current = target } }
        for _ in 0..<8 { await Task.yield() }
    }

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }
}

// MARK: - Logging

public protocol LogSink: Sendable {
    func log(_ e: LogEntry)
}

/// Discards everything. Default for tests and previews.
public struct NullLogSink: LogSink {
    public init() {}
    public func log(_ e: LogEntry) {}
}

public struct LogEntry: Sendable {
    public let date: Date
    public let level: Level
    public let category: Category
    public let message: String

    public enum Level: String, Sendable {
        case debug, info, warning, error
    }

    public enum Category: String, Sendable {
        case transport, elm, session, alert, trip
    }

    public init(date: Date, level: Level, category: Category, message: String) {
        self.date = date
        self.level = level
        self.category = category
        self.message = message
    }
}

// MARK: - Helpers

public extension Duration {
    /// The duration in seconds as a `TimeInterval` (Double).
    var timeInterval: TimeInterval {
        let c = components
        return TimeInterval(c.seconds) + TimeInterval(c.attoseconds) / 1e18
    }
}

public extension Date {
    /// `self + duration`.
    func adding(_ duration: Duration) -> Date {
        addingTimeInterval(duration.timeInterval)
    }
}

/// Two uppercase hex digits, e.g. 0x0C -> "0C".
@usableFromInline
func hexByte(_ b: UInt8) -> String {
    let digits: [Character] = Array("0123456789ABCDEF")
    return String([digits[Int(b >> 4)], digits[Int(b & 0x0F)]])
}
