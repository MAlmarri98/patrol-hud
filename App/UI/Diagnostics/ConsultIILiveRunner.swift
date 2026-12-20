// ConsultIILiveRunner.swift. Runs a read-only Nissan Consult II live session over its own BLE transport.
// Display only: nothing here feeds the dashboard or AppModel gauges.
// Polls only the rows on screen: the view reports row visibility, the runner pushes it to the session via
// setPollIDs (values every cycle, static ids read once). Off-screen rows keep their last value.
import Foundation
import Observation
import ELM327

@MainActor @Observable final class ConsultIILiveRunner {
    /// Every candidate row (placeholders until read), in list order; session batches are merged in by id.
    private(set) var rows: [ConsultIIRow] = ConsultIILiveRunner.placeholderRows()
    private(set) var isRunning = false
    private(set) var stateText = "Idle"
    /// Latest plain-text table from ConsultIISession.tableText(), refreshed with the rows.
    private(set) var table = ""

    private var task: Task<Void, Never>?
    private var session: ConsultIISession?
    private var pending: [ConsultIIRow]?
    private var sessionFailed = false
    /// Rows currently on screen (onAppear / onDisappear). Not observed: only the poll loop reads it.
    @ObservationIgnored private var visibleIDs: Set<UInt16> = []
    @ObservationIgnored private var visibilityChanged = false

    /// UI refresh interval (about 4 per second).
    static let refreshMillis: Int = 250

    func start(model: AppModel) {
        guard !isRunning else { return }
        isRunning = true
        rows = Self.placeholderRows()
        table = ""
        pending = nil
        stateText = "Starting"
        task = Task { await self.run(model: model) }
    }

    func stop() {
        task?.cancel()
    }

    func rowAppeared(_ id: UInt16) {
        if visibleIDs.insert(id).inserted { visibilityChanged = true }
    }

    func rowDisappeared(_ id: UInt16) {
        if visibleIDs.remove(id) != nil { visibilityChanged = true }
    }

    nonisolated static func placeholderRows() -> [ConsultIIRow] {
        ConsultIICandidates.pollIDs.map { id in
            let c = ConsultIICandidates.candidate(for: id)
            return ConsultIIRow(id: id, label: c.label, unit: c.unit, confidence: c.confidence)
        }
    }

    /// Poll lists for the visible ids, in list order: values every cycle (`fast`), static ids once.
    nonisolated static func pollLists(visible: Set<UInt16>) -> (fast: [UInt16], once: [UInt16]) {
        var fast: [UInt16] = []
        var once: [UInt16] = []
        for id in ConsultIICandidates.pollIDs where visible.contains(id) {
            if ConsultIICandidates.staticIDs.contains(id) { once.append(id) } else { fast.append(id) }
        }
        return (fast, once)
    }

    /// Replaces rows with the same id; rows not in `batch` keep their last value.
    private func merge(_ batch: [ConsultIIRow]) {
        var byID: [UInt16: ConsultIIRow] = [:]
        for r in batch { byID[r.id] = r }
        rows = rows.map { byID[$0.id] ?? $0 }
        table = ConsultIISession.tableText(rows)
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
        let initial = Self.pollLists(visible: visibleIDs)
        visibilityChanged = false
        let live = ConsultIISession(transport: ble, fastIDs: initial.fast, slowIDs: [], onceIDs: initial.once)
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
            if visibilityChanged {
                visibilityChanged = false
                let lists = Self.pollLists(visible: visibleIDs)
                await live.setPollIDs(fast: lists.fast, slow: [], once: lists.once)
            }
            if let p = pending {
                pending = nil
                merge(p)
            }
        }

        await live.stop()
        rowReader.cancel()
        stateReader.cancel()
        let last: [ConsultIIRow] = await live.snapshot()
        merge(last)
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
