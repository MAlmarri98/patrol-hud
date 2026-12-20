// ConsultProbeRunner.swift. Runs the read-only Nissan Consult II probe script over its own BLE transport.
// Every command passes ProbeSafety first. Bounded by per-command timeouts and a hard overall cap.
import Foundation
import Observation
import ELM327
import VehicleState

/// Collects complete adapter replies (text before each '>') from the transport's inbound stream.
actor ProbeInbox {
    private var accumulator = ResponseAccumulator()
    private var replies: [String] = []

    func feed(_ bytes: [UInt8]) {
        replies.append(contentsOf: accumulator.append(bytes))
    }

    func clear() {
        replies.removeAll()
        accumulator.reset()
    }

    func next() -> String? {
        replies.isEmpty ? nil : replies.removeFirst()
    }
}

@MainActor @Observable final class ConsultProbeRunner {
    private(set) var entries: [ProbeLogEntry] = []
    private(set) var isRunning = false
    private(set) var progress = ""
    private(set) var elapsed: Double = 0
    private(set) var outcome = ""

    private var task: Task<Void, Never>?
    private var startedAt = Date()
    private var transport: BLETransport?
    private let inbox = ProbeInbox()

    static let hardCapSeconds: Double = 150

    var report: String {
        ProbeLogFormatter.format(entries: entries, startedAt: startedAt, totalSeconds: elapsed,
                                 outcome: outcome.isEmpty ? "in progress" : outcome)
    }

    func start(model: AppModel) {
        guard !isRunning else { return }
        isRunning = true
        entries = []
        outcome = ""
        progress = "Starting"
        elapsed = 0
        startedAt = Date()
        task = Task { await self.run(model: model) }
    }

    func cancel() {
        task?.cancel()
    }

    // MARK: Run

    private func run(model: AppModel) async {
        // Block every normal-session start while the probe holds the adapter (cleared on finish/fail/cancel).
        model.beginDiagnosticsOwnership()
        let result = await execute(model: model)
        model.endDiagnosticsOwnership()
        elapsed = Date().timeIntervalSince(startedAt)
        outcome = result
        progress = "Finished"
        note("Finished: \(result)")
        isRunning = false
    }

    private func execute(model: AppModel) async -> String {
        guard model.settings.transport == .bluetooth, let adapter = model.settings.adapter else {
            return "No Bluetooth adapter selected (demo mode cannot be probed)"
        }
        note("Stopping normal OBD session")
        await model.stopSessionAndWait()
        if Task.isCancelled { return "Cancelled" }

        let ble = BLETransport(adapter: adapter, restoresState: false)
        transport = ble
        progress = "Connecting to adapter"
        var openFailure: String? = "Could not open the adapter"
        for attempt in 0..<2 {
            if attempt > 0 {
                await ble.close()
                note("Retrying open in 2 s")
                try? await Task.sleep(for: .seconds(2))
            }
            if Task.isCancelled { break }
            note("Opening adapter \(adapter.name)")
            let started = Date()
            let error: TransportError? = await Self.openOnce(ble)
            if Task.isCancelled { break }
            let seconds = String(format: "%.1f", Date().timeIntervalSince(started))
            if let error {
                openFailure = "Could not open the adapter: \(error.detail) after \(seconds) s"
                note(openFailure ?? "")
            } else {
                openFailure = nil
                break
            }
        }
        if let openFailure {
            await ble.close()
            transport = nil
            return Task.isCancelled ? "Cancelled" : openFailure
        }

        let inbound = ble.inbound
        let box = inbox
        let reader = Task {
            for await bytes in inbound { await box.feed(bytes) }
        }
        let result = await script()
        reader.cancel()
        await ble.close()
        transport = nil
        return result
    }

    /// One open attempt with a 20 s limit. Returns nil when open, otherwise the error (`openFailed` text on timeout).
    nonisolated private static func openOnce(_ ble: BLETransport) async -> TransportError? {
        await withTaskGroup(of: TransportError?.self) { group in
            group.addTask {
                do {
                    try await ble.open()
                    return nil
                } catch {
                    return (error as? TransportError) ?? TransportError.notConnected
                }
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(20))
                return TransportError.openFailed("timed out")
            }
            let first: TransportError?? = await group.next()
            group.cancelAll()
            if let first { return first }
            return TransportError.openFailed("timed out")
        }
    }

    private func script() async -> String {
        var iiaDirty = false
        let result = await runBlocks(iiaDirty: &iiaDirty)
        if iiaDirty {
            note("Restoring ATIIA33")
            _ = await exchange(ProbeScript.restoreIIA, timeout: 3)
        }
        return result
    }

    private func runBlocks(iiaDirty: inout Bool) async -> String {
        let blocks = ProbeScript.blocks()
        let total = ProbeScript.totalSteps
        var step = 0
        for block in blocks {
            note("Block: \(block.title)")
            var tracker = ProbeBlockTracker(stopOnNoData: block.stopOnNoData)
            var skipping = false
            for s in block.steps {
                step += 1
                if skipping, s.isRequest { continue }
                if shouldStop() { return stopReason() }
                progress = "Step \(step) of \(total): \(block.title), \(s.command)"
                if s.command.hasPrefix("ATIIA") { iiaDirty = !s.command.hasSuffix("33") }
                let raw = await exchange(s.command, timeout: s.timeout)
                if s.command == "ATZ", raw == nil { return "Adapter did not answer ATZ" }
                guard s.isRequest else { continue }
                if let raw {
                    let kind = ProbeReply.classify(request: s.command, raw: raw)
                    if kind == .positive {
                        note("POSITIVE reply to \(s.command)")
                        if s.isConsultRequest {
                            return "Positive reply to \(s.command) (\(block.title))"
                        }
                    }
                }
                if tracker.record(raw: raw) {
                    note("Skipping the rest of this block")
                    skipping = true
                }
            }
        }
        return "Finished, no positive Consult reply"
    }

    private func shouldStop() -> Bool {
        Task.isCancelled || Date().timeIntervalSince(startedAt) > Self.hardCapSeconds
    }

    private func stopReason() -> String {
        Task.isCancelled ? "Cancelled" : "Stopped at the overall time limit"
    }

    // MARK: Exchange

    /// Sends one safety-checked command and waits for the reply. Returns nil on rejection, send failure or timeout.
    private func exchange(_ command: String, timeout: Double) async -> String? {
        let text: String
        switch ProbeSafety.validate(command) {
        case .failure(let rejection):
            note("BLOCKED by probe safety filter: \(command) (\(rejection))")
            return nil
        case .success(let normalised):
            text = normalised
        }
        guard let transport else { return nil }
        await inbox.clear()
        add(.tx, text)
        do {
            try await transport.send(Array((text + "\r").utf8))
        } catch {
            note("Send failed: \(error)")
            return nil
        }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline, !Task.isCancelled {
            if let raw = await inbox.next() {
                let shown = raw.split(whereSeparator: \.isNewline).map { String($0) }.joined(separator: " | ")
                add(.rx, shown.isEmpty ? "(empty)" : shown)
                return raw
            }
            try? await Task.sleep(for: .milliseconds(40))
        }
        if !Task.isCancelled { add(.note, "(timeout, no reply after \(Int(timeout)) s)") }
        return nil
    }

    private func note(_ text: String) { add(.note, text) }

    private func add(_ kind: ProbeLogEntry.Kind, _ text: String) {
        let t = Date().timeIntervalSince(startedAt)
        elapsed = t
        entries.append(ProbeLogEntry(kind: kind, offset: t, text: text))
    }
}
