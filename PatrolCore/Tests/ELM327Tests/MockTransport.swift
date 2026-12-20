import Foundation
import Testing
import PIDDecoding
@testable import ELM327

/// Scripted ELM327 stand-in. `responder` maps a command (without CR) to chunks to deliver, or nil for silence.
final class MockTransport: OBDTransport, @unchecked Sendable {
    let states: AsyncStream<TransportState>
    let inbound: AsyncStream<[UInt8]>
    private let stateCont: AsyncStream<TransportState>.Continuation
    private let inboundCont: AsyncStream<[UInt8]>.Continuation
    private let lock = NSLock()
    private var _sent: [String] = []
    private var _responder: @Sendable (String) -> [[UInt8]]?
    private var _opened = 0

    init(responder: @escaping @Sendable (String) -> [[UInt8]]? = { _ in nil }) {
        (states, stateCont) = AsyncStream.makeStream(of: TransportState.self)
        (inbound, inboundCont) = AsyncStream.makeStream(of: [UInt8].self)
        _responder = responder
    }

    var sent: [String] { lock.withLock { _sent } }
    var openCount: Int { lock.withLock { _opened } }
    func setResponder(_ r: @escaping @Sendable (String) -> [[UInt8]]?) { lock.withLock { _responder = r } }

    private var _openFailures = 0
    private var _openError: TransportError = .notConnected

    /// The next `count` opens throw `error` (Int.max: every open throws).
    func failOpens(_ count: Int, with error: TransportError) {
        lock.withLock { _openFailures = count; _openError = error }
    }

    func open() async throws(TransportError) {
        let failWith: TransportError? = lock.withLock { () -> TransportError? in
            _opened += 1
            guard _openFailures > 0 else { return nil }
            if _openFailures != Int.max { _openFailures -= 1 }
            return _openError
        }
        if let failWith { throw failWith }
        stateCont.yield(.connected(name: "Mock"))
    }

    func close() async {
        stateCont.yield(.idle)
    }

    func send(_ bytes: [UInt8]) async throws(TransportError) {
        let text = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let responder = lock.withLock { () -> @Sendable (String) -> [[UInt8]]? in
            _sent.append(text)
            return _responder
        }
        if let chunks = responder(text) {
            for c in chunks { inboundCont.yield(c) }
        }
    }

    /// Injects bytes as if the adapter had sent them unprompted.
    func inject(_ text: String) { inboundCont.yield(Array(text.utf8)) }

    static func reply(_ text: String) -> [[UInt8]] { [Array((text + "\r\r>").utf8)] }
}

/// Hard limits shared by every pump helper. A helper that reaches one records a test failure and returns, so a
/// stalled test fails in seconds instead of hanging the CI job.
enum PumpLimits {
    static let maxIterations = 20_000
    static let maxVirtualSeconds = 900.0
    static let maxRealSeconds = 120.0   // hang guard only; pumps now jump to the next deadline so they finish fast
}

/// Advances virtual time in small steps with real-time yields until `until` holds. Virtual time moves on EVERY
/// iteration (the real-time yields let replies hop between actors). Returns false when `seconds` elapse, or when a
/// hard cap is hit (which also records a failure).
@discardableResult
func pump(_ time: ManualTimeSource, seconds: Double, step: Double = 0.1,
          until: @Sendable () async -> Bool) async -> Bool {
    let limit = min(seconds, PumpLimits.maxVirtualSeconds)
    let started = ContinuousClock.now
    let overrunsAtStart = time.advanceOverruns
    var t = 0.0
    var iterations = 0
    while t < limit {
        if await until() { return true }
        iterations += 1
        if iterations > PumpLimits.maxIterations
            || ContinuousClock.now - started > .seconds(PumpLimits.maxRealSeconds)
            || time.advanceOverruns != overrunsAtStart {
            Issue.record("pump gave up after \(iterations) iterations, \(t) virtual s (cap hit or clock spinning)")
            return false
        }
        await time.advance(by: .milliseconds(max(1, Int(step * 1000))))
        for _ in 0..<5 { await Task.yield() }
        try? await Task.sleep(for: .milliseconds(2))
        t += step
    }
    return await until()
}

/// Like `pump`, but after every advance it waits (bounded) until the transport has stopped seeing new traffic, so
/// virtual request timeouts cannot fire while a reply is still hopping between actors on a slow runner. Virtual
/// time ALWAYS advances once per iteration, even when the session polls continuously.
@discardableResult
func pumpSession(_ time: ManualTimeSource, _ transport: MockTransport, seconds: Double, step: Double = 0.05, maxJump: Double = 0.5,
                 until: @Sendable () async -> Bool) async -> Bool {
    let limit = min(seconds, PumpLimits.maxVirtualSeconds)
    let started = ContinuousClock.now
    let overrunsAtStart = time.advanceOverruns
    var t = 0.0
    var iterations = 0
    while t < limit {
        if await until() { return true }
        iterations += 1
        if iterations > PumpLimits.maxIterations
            || ContinuousClock.now - started > .seconds(PumpLimits.maxRealSeconds)
            || time.advanceOverruns != overrunsAtStart {
            Issue.record("pumpSession gave up after \(iterations) iterations, \(t) virtual s (cap hit or clock spinning)")
            return false
        }
        // Let tasks settle first so every new sleeper is registered, then jump to the earliest deadline
        // (capped at `maxJump`) instead of crawling in fixed steps. With no sleeper, fall back to `step`.
        var last = transport.sent.count
        var lastSleepers = time.pendingSleepers
        for _ in 0..<10 {   // bounded quiet-down rounds (about 20 ms real time)
            for _ in 0..<5 { await Task.yield() }
            try? await Task.sleep(for: .milliseconds(2))
            let now = transport.sent.count
            let sleepers = time.pendingSleepers
            if now == last && sleepers == lastSleepers { break }
            last = now
            lastSleepers = sleepers
        }
        if let advanced = await time.advanceToNextDeadline(cap: maxJump) {
            t += advanced
        } else {
            await time.advance(by: .milliseconds(max(1, Int(step * 1000))))
            t += step
        }
    }
    return await until()
}

final class LogBox: LogSink, @unchecked Sendable {
    private let lock = NSLock()
    private var _entries: [LogEntry] = []
    func log(_ e: LogEntry) { lock.withLock { _entries.append(e) } }
    var entries: [LogEntry] { lock.withLock { _entries } }
}

final class Box<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: T
    init(_ v: T) { _value = v }
    var value: T {
        get { lock.withLock { _value } }
        set { lock.withLock { _value = newValue } }
    }
}
