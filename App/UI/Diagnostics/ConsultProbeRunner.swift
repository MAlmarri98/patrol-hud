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

    static let hardCapSeconds: Double = 900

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
        let result = await execute(model: model)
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
        model.stopSession()
        try? await Task.sleep(for: .milliseconds(1500))
        if Task.isCancelled { return "Cancelled" }

        let ble = BLETransport(adapter: adapter)
        transport = ble
        progress = "Connecting to adapter"
        note("Opening adapter \(adapter.name)")
        let opened: Bool = await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                do {
                    try await ble.open()
                    return true
                } catch {
                    return false
                }
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(20))
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
        guard opened else {
            await ble.close()
            transport = nil
            return Task.isCancelled ? "Cancelled" : "Could not open the adapter within 20 s"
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

    private func script() async -> String {
        for c in ProbeScript.initCommands {
            progress = "Init \(c)"
            let reply = await exchange(c, timeout: c == "ATZ" ? 5 : 2)
            if c == "ATZ", reply == nil {
                return "Adapter did not answer ATZ"
            }
            if shouldStop() { return stopReason() }
        }
        for p in ProbeScript.protocols {
            progress = "Protocol \(p)"
            _ = await exchange(ProbeScript.protocolCommand(p), timeout: 3)
            for address in ProbeScript.addresses {
                for form in ProbeScript.headerForms {
                    if shouldStop() { return stopReason() }
                    let prefix = "Protocol \(p), ECU \(address), header \(form)"
                    progress = prefix
                    _ = await exchange(ProbeScript.headerCommand(form: form, address: address), timeout: 3)
                    if p == 5 {
                        progress = prefix + ", ATFI"
                        _ = await exchange(ProbeScript.fastInit, timeout: 6)
                    }
                    var anyReply = false
                    var positive = false
                    for (i, request) in ProbeScript.requests.enumerated() {
                        if shouldStop() { return stopReason() }
                        progress = prefix + ", \(request)"
                        let raw = await exchange(request, timeout: i == 0 ? 6 : 3)
                        if let raw {
                            switch ProbeReply.classify(request: request, raw: raw) {
                            case .positive:
                                positive = true
                                anyReply = true
                                note("POSITIVE reply to \(request)")
                            case .negative, .other:
                                anyReply = true
                            case .noReply:
                                break
                            }
                        }
                        if !anyReply, i >= 1 {
                            note("No reply to first two requests, skipping this header form")
                            break
                        }
                    }
                    if positive {
                        return "Positive reply from ECU \(address) on protocol \(p) with header \(form)"
                    }
                    if anyReply { break }
                }
            }
        }
        return "Finished, no positive reply from any address"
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
