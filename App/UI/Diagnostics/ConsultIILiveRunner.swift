// ConsultIILiveRunner.swift. Runs a read-only Nissan Consult II live session over its own BLE transport.
// Display only: nothing here feeds the dashboard or AppModel gauges.
import Foundation
import Observation
import ELM327

@MainActor @Observable final class ConsultIILiveRunner {
    private(set) var rows: [ConsultIIRow] = []
    private(set) var isRunning = false
    private(set) var stateText = "Idle"
    /// Latest plain-text table from ConsultIISession.tableText(), refreshed with the rows.
    private(set) var table = ""

    private var task: Task<Void, Never>?
    private var session: ConsultIISession?
    private var pending: [ConsultIIRow]?
    private var sessionFailed = false

    /// UI refresh interval (about 4 per second).
    static let refreshMillis: Int = 250

    func start(model: AppModel) {
        guard !isRunning else { return }
        isRunning = true
        rows = []
        table = ""
        pending = nil
        stateText = "Starting"
        task = Task { await self.run(model: model) }
    }

    func stop() {
        task?.cancel()
    }

    // MARK: Run

    private func run(model: AppModel) async {
        // Block every normal-session start while this screen holds the adapter (cleared on finish/fail/leave).
        model.beginDiagnosticsOwnership()
        let result: String = await execute(model: model)
        model.endDiagnosticsOwnership()
        stateText = result
        isRunning = false
    }

    private func execute(model: AppModel) async -> String {
        guard model.settings.transport == .bluetooth, let adapter = model.settings.adapter else {
            return "No Bluetooth adapter selected (demo mode not supported)"
        }
        stateText = "Stopping normal OBD session"
        await model.stopSessionAndWait()
        if Task.isCancelled { return "Stopped" }

        // ConsultIISession opens the transport itself (20 s open timeout) and closes it on stop.
        let ble = BLETransport(adapter: adapter, restoresState: false)
        let live = ConsultIISession(transport: ble)
        session = live
        sessionFailed = false
        let updates: AsyncStream<[ConsultIIRow]> = live.updates
        let states: AsyncStream<ConsultIIState> = live.stateStream

        let rowReader = Task { @MainActor [weak self] in
            for await batch in updates {
                self?.pending = batch
            }
        }
        let stateReader = Task { @MainActor [weak self] in
            for await st in states {
                self?.apply(st)
            }
        }
        await live.start()

        // Throttled UI refresh until cancelled or the session fails.
        while !Task.isCancelled && !sessionFailed {
            try? await Task.sleep(for: .milliseconds(Self.refreshMillis))
            if let p = pending {
                rows = p
                pending = nil
                let text: String = await live.tableText()
                table = text
            }
        }

        await live.stop()
        rowReader.cancel()
        stateReader.cancel()
        let last: [ConsultIIRow] = await live.snapshot()
        rows = last
        let finalText: String = await live.tableText()
        table = finalText
        await ble.close()
        if sessionFailed { return stateText }
        return "Stopped"
    }

    private func apply(_ state: ConsultIIState) {
        stateText = ConsultIILiveRunner.describe(state)
        if case .failed = state { sessionFailed = true }
    }

    nonisolated static func describe(_ state: ConsultIIState) -> String {
        switch state {
        case .idle: return "Idle"
        case .connecting: return "Connecting"
        case .running: return "Running"
        case .failed(let reason): return "Failed: \(reason)"
        }
    }
}
