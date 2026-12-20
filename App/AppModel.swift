// AppModel.swift (WP6). Owns the session, reducer, alert engine, trip recorder and peak hold; fans out to sinks.
import Foundation
import Observation
import PIDDecoding
import ELM327
import VehicleState
import OBDSimulator

/// Receives every published snapshot (2 Hz staleness tick + sample-driven updates).
@MainActor protocol SnapshotSink: AnyObject {
    func publish(_ snapshot: VehicleSnapshot, transitions: [AlertTransition])
}

@MainActor @Observable final class AppModel {
    static let shared: AppModel = {
        let model = AppModel(
            settingsStore: SettingsStore(),
            trips: FileTripStore(directory: AppFileLocations.tripsDirectory())
        )
        model.usesSystemServices = true
        return model
    }()

    private(set) var snapshot = VehicleSnapshot()
    private(set) var sessionState: SessionState = .idle
    private(set) var diagnostics = Diagnostics()
    /// Ring buffer, 500 entries.
    private(set) var log: [LogEntry] = []
    /// Start time of the current trip; changes on every trip start (the RPM gauge resets its peak marker on it).
    private(set) var tripStartedAt: Date?

    /// Setting this persists and pushes the change to the session (see PLAN 4.1).
    var settings: AppSettings {
        get { storedSettings }
        set {
            let old = storedSettings
            storedSettings = newValue
            settingsDidChange(from: old, to: newValue)
        }
    }

    /// Number of diagnostics runners (Consult live / probe) currently holding the adapter.
    private(set) var diagnosticsOwners = 0
    /// True while a diagnostics screen owns the adapter; the normal session must not start.
    var diagnosticsOwnsAdapter: Bool { diagnosticsOwners > 0 }

    /// The single gate for every normal-session start (launch, BLE relaunch, CarPlay, Shortcuts, UI, restarts).
    var canStartNormalSession: Bool {
        storedSettings.allowsNormalSession(diagnosticsOwnsAdapter: diagnosticsOwnsAdapter)
    }

    /// True while a normal (or demo) session exists.
    var hasSession: Bool { session != nil }

    /// Gauge picker sheet (DESIGN 17.5); the dashboard presents it.
    var isGaugePickerPresented: Bool = false

    let trips: any TripStore

    private var storedSettings: AppSettings
    private let settingsStore: SettingsStore
    @ObservationIgnored private var sinks: [any SnapshotSink] = []
    @ObservationIgnored private var session: OBDSession?
    /// The in-flight stop of the previous session (awaited by `stopSessionAndWait`).
    @ObservationIgnored private var pendingStop: Task<Void, Never>?
    @ObservationIgnored private var simulator: SimulatedELM327?
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var tickTask: Task<Void, Never>?

    @ObservationIgnored private var reducer = VehicleStateReducer()
    @ObservationIgnored private var alertEngine: AlertEngine
    @ObservationIgnored private var tripRecorder = TripRecorder()
    @ObservationIgnored private var lastEngine: EngineStatus = .unknown
    @ObservationIgnored private var isForeground = true

    /// True only for `AppModel.shared`: notifications, widget file, Live Activity, screen-awake. Tests leave it off.
    @ObservationIgnored fileprivate var usesSystemServices = false
    @ObservationIgnored private lazy var notifier = AlertNotifier()
    @ObservationIgnored private lazy var snapshotWriter = SharedSnapshotWriter()
    @ObservationIgnored private lazy var screenAwake = ScreenAwakeController()
    @ObservationIgnored private var requestedAuthorization = false

    /// Internal so AppTests can build an isolated model.
    init(settingsStore: SettingsStore, trips: any TripStore) {
        self.settingsStore = settingsStore
        self.trips = trips
        let loaded = settingsStore.load()
        self.storedSettings = loaded
        self.alertEngine = AlertEngine(settings: loaded.alerts)
    }

    /// Demo launch arguments: select the scenario in memory only (not persisted) and start the demo session.
    func applyLaunchOptions(_ options: LaunchOptions) {
        guard let scenario = options.demoScenario else { return }
        storedSettings.transport = .demo(scenario)
        startSession()
        if options.openGaugePicker { isGaugePickerPresented = true }
    }

    // MARK: Session lifecycle

    func startSession() {
        guard session == nil else { return }
        guard canStartNormalSession else {
            let reason: String = diagnosticsOwnsAdapter
                ? "a diagnostics screen is using the adapter"
                : "Vehicle protocol is Nissan Consult II"
            appendLog(.info, .session, "Normal OBD-II session not started: \(reason)")
            return
        }

        reducer = VehicleStateReducer()
        reducer.update(customPIDs: storedSettings.session.customPIDs)
        alertEngine = AlertEngine(settings: storedSettings.alerts)
        tripRecorder = TripRecorder()
        lastEngine = .unknown

        let transport: any OBDTransport
        switch storedSettings.transport {
        case .demo(let scenario):
            reducer.isDemo = true
            let sim = SimulatedELM327(scenario: scenario)
            simulator = sim
            transport = sim
            appendLog(.info, .session, "Demo session started (\(scenario.rawValue))")
        case .bluetooth:
            reducer.isDemo = false
            simulator = nil
            let ble = BLETransport(adapter: storedSettings.adapter)
            ble.onAdapterResolved = { [weak self] record in
                Task { @MainActor in self?.adapterResolved(record) }
            }
            transport = ble
            appendLog(.info, .session, "Bluetooth session started")
        }

        let s = OBDSession(transport: transport, settings: storedSettings.session)
        session = s
        let events = s.events

        if usesSystemServices {
            addSink(notifier)
            addSink(snapshotWriter)
            addSink(LiveActivityController.shared)
            notifier.configure(cooldown: storedSettings.alerts.renotifyAfter)
            LiveActivityController.shared.start()
            if !requestedAuthorization, !LaunchOptions.current.isDemoLaunch {
                requestedAuthorization = true
                Task { await notifier.requestAuthorization() }
            }
        }

        eventTask = Task { [weak self] in
            for await event in events {
                guard let self else { return }
                self.handle(event)
            }
        }
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self else { return }
                self.tick()
            }
        }

        Task { await s.start() }
        updateScreenAwake()
    }

    func stopSession() {
        beginStopSession()
    }

    /// Stops the session and waits until the old session has stopped and closed its transport.
    func stopSessionAndWait() async {
        beginStopSession()
        if let pending = pendingStop {
            await pending.value
        }
    }

    // MARK: Diagnostics adapter ownership

    /// Called by ConsultIILiveRunner / ConsultProbeRunner before they stop the session and open the adapter.
    func beginDiagnosticsOwnership() {
        diagnosticsOwners += 1
    }

    /// Called when a diagnostics runner finishes, fails or is cancelled (screen left).
    func endDiagnosticsOwnership() {
        diagnosticsOwners = max(0, diagnosticsOwners - 1)
    }

    private func beginStopSession() {
        guard let s = session else { return }
        session = nil
        simulator = nil
        eventTask?.cancel(); eventTask = nil
        tickTask?.cancel(); tickTask = nil

        if let trip = tripRecorder.forceEnd(now: .now) { persist(trip) }

        reducer.apply(.state(.idle))
        sessionState = .idle
        diagnostics = Diagnostics()
        publish(transitions: [])

        if usesSystemServices {
            LiveActivityController.shared.end()
            snapshotWriter.sessionEnded(snapshot)
        }
        updateScreenAwake()
        appendLog(.info, .session, "Session stopped")
        let previous = pendingStop
        pendingStop = Task {
            await previous?.value
            await s.stop()
        }
    }

    // MARK: Event handling

    private func handle(_ event: SessionEvent) {
        reducer.apply(event)
        var transitions: [AlertTransition] = []

        switch event {
        case .state(let st):
            sessionState = st
            updateScreenAwake()
        case .diagnostics(let d):
            diagnostics = d
        case .protocolLearned(let p):
            if storedSettings.session.rememberedProtocol != p {
                storedSettings.session.rememberedProtocol = p
                try? settingsStore.save(storedSettings)
            }
        case .log(let entry):
            appendEntry(entry)
        case .unsupported:
            break
        case .sample(let sample):
            let now = Date.now
            let engine = currentEngine(now: now)
            if engine != lastEngine {
                lastEngine = engine
                transitions += alertEngine.engineChanged(engine)
            }
            transitions += alertEngine.evaluate(sample, engine: engine)
            if let te = tripRecorder.apply(sample, engine: engine, now: now) { handle(trip: te) }
        }
        publish(transitions: transitions)
    }

    private func tick() {
        let now = Date.now
        let engine = currentEngine(now: now)
        var transitions: [AlertTransition] = []
        if engine != lastEngine {
            lastEngine = engine
            transitions += alertEngine.engineChanged(engine)
        }
        if let te = tripRecorder.tick(engine: engine, now: now) { handle(trip: te) }
        publish(transitions: transitions)
    }

    private func currentEngine(now: Date) -> EngineStatus {
        reducer.snapshot(now: now, alerts: alertEngine.active).engine
    }

    private func handle(trip event: TripEvent) {
        switch event {
        case .started:
            tripStartedAt = .now
            appendLog(.info, .trip, "Trip started")
        case .ended(let trip):
            persist(trip)
        }
    }

    private func persist(_ trip: Trip) {
        // Simulated drives never go into the real trip history.
        guard !reducer.isDemo else { return }
        do {
            try trips.save(trip)
            appendLog(.info, .trip, "Trip saved (\(trip.rows.count) rows)")
        } catch {
            appendLog(.error, .trip, "Could not save trip: \(error.localizedDescription)")
        }
    }

    private func publish(transitions: [AlertTransition]) {
        let now = Date.now
        var snap = reducer.snapshot(now: now, alerts: alertEngine.active)
        snap.updated = now
        snapshot = snap
        for sink in sinks { sink.publish(snap, transitions: transitions) }
    }

    // MARK: Logging

    private func appendLog(_ level: LogEntry.Level, _ category: LogEntry.Category, _ message: String) {
        appendEntry(LogEntry(date: .now, level: level, category: category, message: message))
    }

    private func appendEntry(_ entry: LogEntry) {
        log.append(entry)
        if log.count > 500 { log.removeFirst(log.count - 500) }
    }

    // MARK: User commands

    func readDTCs() async throws -> [DTC] {
        guard let session else { throw SessionError.notReady }
        return try await session.readDTCs()
    }

    func clearDTCs(confirmed: Bool) async throws(ClearDTCError) {
        guard let session else { throw .engineStateUnknown }
        try await session.clearDTCs(confirmed: confirmed)
    }

    func sendRaw(_ s: String) async throws -> String {
        guard let session else { throw SessionError.notReady }
        return try await session.sendRaw(s)
    }

    /// RawConsoleView onAppear / onDisappear.
    func setConsoleMode(_ on: Bool) {
        guard let session else { return }
        Task { await session.setConsoleMode(on) }
    }

    func addSink(_ s: any SnapshotSink) {
        guard !sinks.contains(where: { $0 === s }) else { return }
        sinks.append(s)
    }

    // MARK: App lifecycle

    /// Called from the scene phase handler.
    func setForeground(_ foreground: Bool) {
        isForeground = foreground
        updateScreenAwake()
        // A Live Activity can end while we were away (8 h limit / dismissed); try again when visible.
        if foreground, session != nil, usesSystemServices { LiveActivityController.shared.start() }
    }

    private func updateScreenAwake() {
        guard usesSystemServices else { return }
        screenAwake.update(keepAwake: storedSettings.keepAwake, polling: sessionState == .polling,
                           foreground: isForeground)
    }

    // MARK: Settings

    private func adapterResolved(_ record: AdapterRecord) {
        guard storedSettings.adapter != record else { return }
        // Direct write: refreshing the cached characteristics must not restart the session.
        storedSettings.adapter = record
        try? settingsStore.save(storedSettings)
    }

    private func settingsDidChange(from old: AppSettings, to new: AppSettings) {
        try? settingsStore.save(new)

        if old.alerts != new.alerts {
            let transitions = alertEngine.update(settings: new.alerts)
            if usesSystemServices { notifier.configure(cooldown: new.alerts.renotifyAfter) }
            publish(transitions: transitions)
        }
        if old.session.customPIDs != new.session.customPIDs {
            reducer.update(customPIDs: new.session.customPIDs)
        }
        if old.session != new.session, let s = session {
            let sessionSettings = new.session
            Task { await s.update(settings: sessionSettings) }
        }
        if old.keepAwake != new.keepAwake { updateScreenAwake() }

        // Switching to Consult II stops a running Bluetooth session; it will not restart.
        if session != nil, !canStartNormalSession {
            stopSession()
            return
        }
        guard session != nil else { return }
        let transportChanged = old.transport != new.transport
        let adapterChanged = new.transport == .bluetooth && old.adapter?.peripheralID != new.adapter?.peripheralID
        if transportChanged || adapterChanged {
            if case .demo(let a) = old.transport, case .demo(let b) = new.transport, a != b, let sim = simulator {
                Task { await sim.setScenario(b) }
            } else {
                stopSession()
                startSession()
            }
        }
    }
}
