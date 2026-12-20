// ELM327Client.swift (WP2). One request in flight, always.
import Foundation
import PIDDecoding

public enum ELMError: Error, Sendable, Equatable {
    case timeout, disconnected, transport(TransportError), stoppedTwice
}

/// A parsed response together with the raw text (without the '>' prompt).
public struct ELMReply: Sendable, Equatable {
    public let raw: String
    public let response: ELMResponse

    public init(raw: String, response: ELMResponse) {
        self.raw = raw
        self.response = response
    }
}

/// Rules: clear the accumulator before each send; append "\r"; on STOPPED retry once; on timeout wait up to
/// 1 s for a late '>' and discard it. Late/mismatched responses are never attributed to the next request.
///
/// The client does not consume `transport.inbound` itself (single-consumer stream): the owner (OBDSession, or a
/// test) feeds received bytes through `receive(_:)`.
public actor ELM327Client {
    private enum Outcome: Sendable {
        case response(String)
        case timeout
        case closed
    }

    private let transport: any OBDTransport
    private let time: any TimeSource
    private let log: any LogSink
    private var accumulator = ResponseAccumulator()

    // One-request-at-a-time gate (FIFO).
    private var busy = false
    private var gateWaiters: [CheckedContinuation<Void, Never>] = []

    // Response delivery.
    private var completed: [String] = []
    private var waiter: (token: Int, continuation: CheckedContinuation<Outcome, Never>)?
    private var waitToken = 0
    private var linkClosed = false

    public init(transport: any OBDTransport, time: any TimeSource, log: any LogSink) {
        self.transport = transport
        self.time = time
        self.log = log
    }

    // MARK: Public API

    /// Sends one command and waits for its response. STOPPED is retried once.
    public func send(_ command: String, timeout: Duration) async throws(ELMError) -> ELMResponse {
        switch await request(command, timeout: timeout) {
        case .success(let reply): return reply.response
        case .failure(let error): throw error
        }
    }

    public func request(_ command: String, timeout: Duration) async -> Result<ELMReply, ELMError> {
        await acquire()
        defer { release() }
        var stoppedCount = 0
        while true {
            let result = await attempt(command, timeout: timeout)
            if case .success(let reply) = result, reply.response == .stopped {
                stoppedCount += 1
                if stoppedCount >= 2 { return .failure(.stoppedTwice) }
                note("STOPPED, retrying once")
                continue
            }
            return result
        }
    }

    /// Feed bytes received from the transport.
    public func receive(_ bytes: [UInt8]) {
        for raw in accumulator.append(bytes) {
            guard busy else { continue }   // nothing in flight: a stray response is dropped
            if raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            if let w = waiter {
                waiter = nil
                w.continuation.resume(returning: .response(raw))
            } else {
                completed.append(raw)
            }
        }
    }

    /// The link is gone: the pending request (if any) fails with `.disconnected`, as do new ones until `reset()`.
    public func abort() {
        linkClosed = true
        if let w = waiter {
            waiter = nil
            w.continuation.resume(returning: .closed)
        }
    }

    /// Clears buffers and re-arms the client after a (re)connect.
    public func reset() {
        linkClosed = false
        accumulator.reset()
        completed.removeAll()
    }

    // MARK: Gate

    private func acquire() async {
        if !busy {
            busy = true
            return
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            gateWaiters.append(continuation)
        }
    }

    private func release() {
        if gateWaiters.isEmpty {
            busy = false
        } else {
            gateWaiters.removeFirst().resume()
        }
    }

    // MARK: One attempt

    private func attempt(_ command: String, timeout: Duration) async -> Result<ELMReply, ELMError> {
        if linkClosed { return .failure(.disconnected) }
        completed.removeAll()
        accumulator.reset()
        note("> \(command)")
        if let error = await write(Array((command + "\r").utf8)) {
            switch error {
            case .notConnected, .cancelled: return .failure(.disconnected)
            default: return .failure(.transport(error))
            }
        }

        let deadline = time.now().adding(timeout)
        while true {
            let remaining = deadline.timeIntervalSince(time.now())
            if remaining <= 0 { return await timedOut(command) }
            switch await wait(timeout: .seconds(remaining)) {
            case .closed:
                return .failure(.disconnected)
            case .timeout:
                return await timedOut(command)
            case .response(let raw):
                let parsed = ResponseParser.parse(raw, for: command)
                if case .error(let message) = parsed, message == ResponseParser.mismatchMessage {
                    note("< (ignored, does not answer \(command)) \(raw.replacingOccurrences(of: "\n", with: " | "))")
                    continue
                }
                note("< \(raw.replacingOccurrences(of: "\n", with: " | "))")
                return .success(ELMReply(raw: raw, response: parsed))
            }
        }
    }

    private func timedOut(_ command: String) async -> Result<ELMReply, ELMError> {
        note("timeout waiting for \(command)", level: .warning)
        // Give a late '>' up to 1 s to arrive so it cannot be attributed to the next request.
        let late = await wait(timeout: .seconds(1))
        accumulator.reset()
        completed.removeAll()
        if case .closed = late { return .failure(.disconnected) }
        return .failure(.timeout)
    }

    private func write(_ bytes: [UInt8]) async -> TransportError? {
        do {
            try await transport.send(bytes)
            return nil
        } catch {
            return (error as? TransportError) ?? .notConnected
        }
    }

    // MARK: Waiting

    private func wait(timeout: Duration) async -> Outcome {
        if !completed.isEmpty { return .response(completed.removeFirst()) }
        if linkClosed { return .closed }
        waitToken += 1
        let token = waitToken
        let clock = time
        let timer = Task { [weak self] in
            do { try await clock.sleep(for: timeout) } catch { return }
            await self?.timerFired(token)
        }
        let outcome = await withCheckedContinuation { (continuation: CheckedContinuation<Outcome, Never>) in
            waiter = (token, continuation)
        }
        timer.cancel()
        return outcome
    }

    private func timerFired(_ token: Int) {
        guard let w = waiter, w.token == token else { return }
        waiter = nil
        w.continuation.resume(returning: .timeout)
    }

    private func note(_ message: String, level: LogEntry.Level = .debug) {
        log.log(LogEntry(date: time.now(), level: level, category: .elm, message: message))
    }
}
