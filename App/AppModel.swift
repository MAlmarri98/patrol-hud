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

/// The active main session: OBD-II (Bluetooth or demo) or the read-only Nissan Consult II session.
/// Only `.obd` can read or clear fault codes; Consult never sends service 03/07/04.
enum MainSession: Sendable {
    case obd(OBDSession)
    /// `started` is the `start()` call; `stop()` waits for it so a quick Start/Stop cannot leave polling running.
    case consult(ConsultIISession, started: Task<Void, Never>)

    var obd: OBDSession? {
        if case .obd(let s) = self { return s }
        return nil
    }

    var isConsult: Bool {
        if case .consult = self { return true }
        return false
    }

    /// Stops polling and closes the transport.
    func stop() async {
        switch self {
        case .obd(let s):
            await s.stop()
        case .consult(let c, let started):
            await started.value
            await c.stop()
        }
    }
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

    /// Speed limit lookup (OpenStreetMap) and over-limit flag; active only on the live dashboard.
    let speedLimit = SpeedLimitService()

    /// Phone tilt, heading, altitude and GPS speed for page 2 widgets; simulated in a demo session.
    let phone = PhoneSensors()

    // Second dashboard page (AppModel+DashboardPages.swift).
    var historyStore = HistoryStore()
    @ObservationIgnored var pageShown: DashboardPageID = .main
    @ObservationIgnored var dashboardOnScreen = false
    @ObservationIgnored var pageSettle: Task<Void, Never>?
    /// Consult ids the ECU does not answer in this session, and the measured requests per second.
    private(set) var refusedConsultIDs: Set<UInt16> = []
    private(set) var consultRequestRate: Double?
    /// The plan the Consult session is using now; an equal plan is not sent again.
    private(set) var consultPlan: ConsultPollPlan?
    @ObservationIgnored private var ticks = 0

    private(set) var snapshot = VehicleSnapshot()
    /// Estimated horsepower and approximate fuel economy (derived from MAF and speed; see FuelEconomy.swift).
    private(set) var fuel = FuelTracker()
    /// Approximate tank level since the last refuel (live copy; saved with the fuel totals).
    private(set) var fuelTank = FuelTank()
    @ObservationIgnored private var lastFuelSave = Date.distantPast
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
            // Mode switches swap the per-mode layouts; Consult layouts only keep values the car provides.
            let adjusted = newValue.reconcilingLayout(from: old)
            storedSettings = adjusted
            settingsDidChange(from: old, to: adjusted)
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

    /// True while a main session (OBD-II, demo or Consult II) exists.
    var hasSession: Bool { active != nil }

    /// True while the main session is the read-only Consult II session (no fault codes, Consult metrics only).
    var isConsultSession: Bool { active?.isConsult ?? false }

    /// Gauge picker sheet (DESIGN 17.5); the dashboard presents it.
    var isGaugePickerPresented: Bool = false

    let trips: any TripStore

    /// The current or last acceleration test (nil before the first one).
    private(set) var acceleration: AccelerationTest?
    /// Saved acceleration runs, newest first (filled when the test screen opens).
    private(set) var accelerationHistory: [AccelerationRun] = []
    @ObservationIgnored private let accelerationRuns: AccelerationRunStore
    @ObservationIgnored private lazy var accelerationGPS = AccelerationGPS()
    /// RPM is not polled during a test: until this time a missing RPM does not count as a stopped engine.
    @ObservationIgnored private var engineHoldUntil: Date?
    @ObservationIgnored private var pollChange: Task<Void, Never>?

    private var storedSettings: AppSettings
    private let settingsStore: SettingsStore
    @ObservationIgnored private var sinks: [any SnapshotSink] = []
    @ObservationIgnored private var active: MainSession?
    /// The OBD-II session, nil in Consult II mode (so DTC / raw commands are refused there).
    private var session: OBDSession? { active?.obd }
    /// Consult II state stream consumer (the sample consumer is `eventTask`).
    @ObservationIgnored private var consultStateTask: Task<Void, Never>?
    /// The in-flight stop of the previous session (awaited by `stopSessionAndWait`).
    @ObservationIgnored private var pendingStop: Task<Void, Never>?
    @ObservationIgnored private var simulator: SimulatedELM327?
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var tickTask: Task<Void, Never>?

    @ObservationIgnored private var reducer = VehicleStateReducer()
    @ObservationIgnored private var alertEngine: AlertEngine
    @ObservationIgnored private(set) var tripRecorder = TripRecorder()
    @ObservationIgnored private var lastEngine: EngineStatus = .unknown
    @ObservationIgnored private var isForeground = true

    /// True only for `AppModel.shared`: notifications, widget file, Live Activity, screen-awake. Tests leave it off.
    @ObservationIgnored fileprivate var usesSystemServices = false
    @ObservationIgnored private lazy var notifier = AlertNotifier()
    @ObservationIgnored private lazy var snapshotWriter = SharedSnapshotWriter()
    @ObservationIgnored private lazy var screenAwake = ScreenAwakeController()
    @ObservationIgnored private var requestedAuthorization = false

    /// Internal so AppTests can build an isolated model.
    init(settingsStore: SettingsStore, trips: any TripStore, accelerationRuns: AccelerationRunStore? = nil) {
        self.settingsStore = settingsStore
        self.trips = trips
        self.accelerationRuns = accelerationRuns
            ?? AccelerationRunStore(directory: AppFileLocations.accelerationRunsDirectory())
        let raw = settingsStore.load()
        // Repair stale slots (e.g. OBD-only metrics or removed values in a Consult layout) and persist the fix.
        let loaded = raw.reconcilingLayout(from: nil)
        self.storedSettings = loaded
        self.fuelTank = loaded.fuelTank
        self.alertEngine = AlertEngine(settings: loaded.alerts)
        trackHistory()
        if loaded != raw { try? settingsStore.save(loaded) }
    }

    /// Demo launch arguments: select the scenario in memory only (not persisted) and start the demo session.
    func applyLaunchOptions(_ options: LaunchOptions) {
        guard let scenario = options.demoScenario else { return }
        var demo = storedSettings
        demo.transport = .demo(scenario)
        storedSettings = demo.reconcilingLayout(from: storedSettings)
        startSession()
        if options.openGaugePicker { isGaugePickerPresented = true }
    }

    // MARK: Session lifecycle

    func startSession() {
        guard active == nil else { return }
        guard canStartNormalSession else {
            appendLog(.info, .session, "Session not started: a diagnostics screen is using the adapter")
            return
        }

        fuel = FuelTracker(totals: storedSettings.fuelTotals)
        fuelTank = storedSettings.fuelTank
        reducer = VehicleStateReducer()
        reducer.update(customPIDs: storedSettings.session.customPIDs)
        alertEngine = AlertEngine(settings: storedSettings.alerts)
        tripRecorder = TripRecorder()
        lastEngine = .unknown
        historyStore.markGapAll()
        refusedConsultIDs = []
        consultRequestRate = nil
        consultPlan = nil

        if storedSettings.usesConsultSession {
            startConsultSession()
            return
        }

        let transport: any OBDTransport
        switch storedSettings.transport {
        case .demo(let scenario):
            reducer.isDemo = true
            phone.isDemo = true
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

        var obdSettings = storedSettings.session
        obdSettings.preferredProtocol = storedSettings.vehicleProtocol.preferredELMProtocol
        let s = OBDSession(transport: transport, settings: obdSettings)
        active = .obd(s)
        let events = s.events

        startSystemServices()

        eventTask = Task { [weak self] in
            for await event in events {
                guard let self else { return }
                self.handle(event)
            }
        }
        startTick()

        Task { await s.start() }
        updateScreenAwake()
    }

    /// Read-only Consult II main session. Polls only RPM + speed plus the ids the layout and alert rules use
    /// (ConsultIIMetrics.pollPlan); everything goes through `handle(_:)` so alerts, trips and staleness are shared.
    /// The reducer holds last values while polling (no flicker to "--").
    private func startConsultSession() {
        reducer.isDemo = false
        reducer.holdsLastValue = true
        simulator = nil
        let ble = BLETransport(adapter: storedSettings.adapter)
        ble.onAdapterResolved = { [weak self] record in
            Task { @MainActor in self?.adapterResolved(record) }
        }
        let plan = currentConsultPlan()
        let c = ConsultIISession(transport: ble, fastIDs: plan.fast, slowIDs: plan.slow, onceIDs: [])
        let started = Task { await c.start() }
        active = .consult(c, started: started)
        applyPollPlan()  // adds the background reads for page 2 graphs
        appendLog(.info, .session, "Consult II session started (read-only)")

        startSystemServices()
        let d = Diagnostics(adapterName: storedSettings.adapter?.name,
                            protocolDescription: ConsultIIMetrics.protocolDescription,
                            supported: ConsultIIMetrics.supported)
        handle(.diagnostics(d))

        let updates = c.updates
        let states = c.stateStream
        eventTask = Task { [weak self] in
            var lastSeen: [UInt16: Date] = [:]
            for await rows in updates {
                guard let self else { return }
                let samples = ConsultIIMetrics.samples(from: rows, lastSeen: &lastSeen)
                for sample in samples { self.handle(.sample(sample)) }
            }
        }
        consultStateTask = Task { [weak self] in
            for await st in states {
                guard let self, !Task.isCancelled else { return }
                self.consultStateChanged(st)
            }
        }
        startTick()
        updateScreenAwake()
    }

    private func consultStateChanged(_ st: ConsultIIState) {
        if case .failed(let why) = st {
            appendLog(.error, .session, "Consult II session failed: \(why)")
            // End the session so Start works again; keep the reason visible in Diagnostics.
            beginStopSession()
            diagnostics = Diagnostics(adapterName: storedSettings.adapter?.name,
                                      protocolDescription: ConsultIIMetrics.protocolDescription,
                                      lastError: why)
            return
        }
        handle(.state(ConsultIIMetrics.sessionState(st)))
    }

    private func startSystemServices() {
        guard usesSystemServices else { return }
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

    private func startTick() {
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self else { return }
                self.tick()
            }
        }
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

    /// Stops whichever main session is active (OBD-II, demo or Consult II).
    private func beginStopSession() {
        guard let s = active else { return }
        stopAccelerationTest(.signalLost)
        active = nil
        simulator = nil
        eventTask?.cancel(); eventTask = nil
        consultStateTask?.cancel(); consultStateTask = nil
        tickTask?.cancel(); tickTask = nil

        if let trip = tripRecorder.forceEnd(now: .now) { persist(trip) }
        historyStore.markGapAll()
        phone.isDemo = false
        saveFuelTotals()
        fuelTank = storedSettings.fuelTank  // drops what a demo drive used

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
            if st != .polling {
                stopAccelerationTest(.signalLost)
                historyStore.markGapAll()
            }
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
            if sample.key == .standard(.speed) {
                feedAcceleration(AccelerationPoint(time: sample.date, kmh: sample.value, source: .car))
            }
            let engine = currentEngine(now: now)
            if engine != lastEngine {
                lastEngine = engine
                transitions += alertEngine.engineChanged(engine)
            }
            transitions += alertEngine.evaluate(sample, engine: engine)
            if let te = tripRecorder.apply(sample, engine: engine, now: now) { handle(trip: te) }
        }
        publish(transitions: transitions)
        if case .sample(let sample) = event { recordHistory(of: sample) }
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
        advanceFuel(now: now)
        updateAcceleration { $0.tick(now: now) }
        publish(transitions: transitions)
        recordComputedHistory(now: now)
        ticks += 1
        if ticks.isMultiple(of: 4) { refreshConsultStatus() }
    }

    /// Every 2 s: which ids the ECU refuses (they leave the page 2 plan) and how fast it answers.
    private func refreshConsultStatus() {
        guard case .consult(let c, _) = active else { return }
        Task { [weak self] in
            let refused = await c.refusedIDs()
            let rate = await c.requestRate()
            guard let self, case .consult(let current, _) = self.active, current === c else { return }
            self.consultRequestRate = rate
            guard refused != self.refusedConsultIDs else { return }
            self.refusedConsultIDs = refused
            self.applyPollPlan()
        }
    }

    /// Feeds the HP / fuel estimators, the trip fuel and the tank. The tank and the fuel model belong to the Patrol:
    /// with the Mercedes selected they only run while either page shows a fuel or HP value, and the tank is untouched.
    private func advanceFuel(now: Date) {
        let keys = Self.layoutKeys(storedSettings.layout) + DashboardPollPlanner.keys(of: extraPage?.widgets ?? [])
        let wanted = [ConsultIIMetrics.horsepower.key, ConsultIIMetrics.fuelEconomy.key,
                      ConsultIIMetrics.instFuel.key, ConsultIIMetrics.fuelUsed.key]
        let isPatrol = storedSettings.vehicleProtocol != .mercedesE63W213
        guard isPatrol || wanted.contains(where: { keys.contains($0) }) else { return }
        let snap = reducer.snapshot(now: now, alerts: [])
        func fresh(_ key: MetricKey) -> Double? {
            let r = snap.reading(key)
            return r.status == .fresh ? r.value : nil
        }
        fuel.advance(maf: fresh(.standard(.maf)), speed: fresh(.standard(.speed)),
                     rpm: fresh(.standard(.rpm)),
                     pulseMs: ConsultIIMetrics.key(for: 0x1206).flatMap { fresh($0) },
                     stft: fresh(.standard(.stft1)), ltft: fresh(.standard(.ltft1)),
                     now: now, target: storedSettings.fuelTargetLitersPer100)
        let step = fuel.lastStep
        if let liters = step.liters { tripRecorder.addFuel(liters: liters, km: step.km) }
        if isPatrol, step.km > 0 || (step.liters ?? 0) > 0 { fuelTank.advance(liters: step.liters ?? 0, km: step.km) }
        if !reducer.isDemo, fuel.totals != storedSettings.fuelTotals || fuelTank != storedSettings.fuelTank, now.timeIntervalSince(lastFuelSave) > 30 {
            saveFuelTotals(now: now)
        }
    }

    private func saveFuelTotals(now: Date = .now) {
        guard !reducer.isDemo else { return }
        lastFuelSave = now
        storedSettings.fuelTotals = fuel.totals
        storedSettings.fuelTank = fuelTank
        try? settingsStore.save(storedSettings)
    }

    /// Settings "Reset learning": forgets the accumulated totals (calibration factor returns to 1.0).
    func resetFuelLearning() {
        fuel.resetLearning()
        storedSettings.fuelTotals = fuel.totals
        try? settingsStore.save(storedSettings)
    }

    /// Refuel button: resets the tank level and adds a fill-up sample when there is one. Demo refuels are not kept.
    func refuel(liters: Double, full: Bool, odometerKm: Double?) {
        let sample = fuelTank.refuel(liters: liters, full: full, odometerKm: odometerKm,
                                     capacity: storedSettings.fuelTankCapacityLiters, date: .now)
        var isDemo = active != nil && reducer.isDemo
        if case .demo = storedSettings.transport { isDemo = true }
        guard !isDemo else { return }
        storedSettings.fuelTank = fuelTank
        if let sample { storedSettings.fillUps.append(sample) }
        try? settingsStore.save(storedSettings)
    }

    private func currentEngine(now: Date) -> EngineStatus {
        let engine = reducer.snapshot(now: now, alerts: alertEngine.active).engine
        if engine == .unknown, let hold = engineHoldUntil, now < hold { return lastEngine }
        return engine
    }

    // MARK: Acceleration test

    /// Arms the test and polls speed, plus coolant every 5 s, until it ends. Reading only, like all polling.
    func startAccelerationTest() {
        guard sessionState == .polling, acceleration?.phase.isActive != true else { return }
        acceleration = AccelerationTest(now: .now)
        engineHoldUntil = .distantFuture
        applyPollPlan()
        // A demo drive has nothing to do with where the phone is.
        if !reducer.isDemo {
            accelerationGPS.start { [weak self] point in self?.feedAcceleration(point) }
        }
        appendLog(.info, .session, "Acceleration test armed (polling speed, coolant every 5 s)")
    }

    /// Ends an active test; times already reached are kept and saved.
    func stopAccelerationTest(_ reason: AccelerationCancelReason = .user) {
        updateAcceleration { $0.cancel(reason) }
    }

    func reloadAccelerationHistory() {
        accelerationHistory = accelerationRuns.list()
    }

    func deleteAccelerationRun(_ id: UUID) {
        do { try accelerationRuns.delete(id) } catch {
            appendLog(.error, .session, "Could not delete acceleration run: \(error.localizedDescription)")
        }
        reloadAccelerationHistory()
    }

    private func feedAcceleration(_ point: AccelerationPoint) {
        updateAcceleration { $0.add(point) }
    }

    private func updateAcceleration(_ change: (inout AccelerationTest) -> Void) {
        guard var test = acceleration, test.phase.isActive else { return }
        change(&test)
        acceleration = test
        guard !test.phase.isActive else { return }

        accelerationGPS.stop()
        engineHoldUntil = Date.now.addingTimeInterval(5)  // until RPM is being read again
        applyPollPlan()
        appendLog(.info, .session, "Acceleration test ended, normal polling restored")
        // Simulated runs are never saved.
        guard test.phase == .finished, !reducer.isDemo else { return }
        do {
            try accelerationRuns.save(AccelerationRun(date: test.startedAt ?? .now, results: test.results,
                                                      source: test.source))
        } catch {
            appendLog(.error, .session, "Could not save acceleration run: \(error.localizedDescription)")
        }
        reloadAccelerationHistory()
    }

    /// Sends the poll lists that fit the moment: speed plus coolant every 5 s during an acceleration
    /// test (the overheat alert must keep working), otherwise the lists for the visible dashboard page.
    func applyPollPlan() {
        let testing = acceleration?.phase.isActive == true
        reducer.coolantStaleAfter = testing ? .seconds(15) : nil
        switch active {
        case .consult(let c, _):
            let plan = currentConsultPlan()
            guard plan != consultPlan else { return }
            consultPlan = plan
            enqueuePollChange {
                await c.setPollIDs(fast: plan.fast, slow: plan.slow, timed: plan.timed, background: plan.background)
            }
        case .obd(let s):
            // Every supported value is polled already, so page 2 changes nothing here.
            let focus: MetricKey? = testing ? .standard(.speed) : nil
            enqueuePollChange { await s.setPollFocus(focus) }
        case nil:
            break
        }
    }

    private func currentConsultPlan() -> ConsultPollPlan {
        let context = PollContext.resolve(testRunning: acceleration?.phase.isActive == true,
                                          page2Selected: pageShown == .extra && extraPage != nil,
                                          dashboardOnScreen: dashboardOnScreen, foreground: isForeground)
        return DashboardPollPlanner.consult(context, layoutKeys: Self.layoutKeys(storedSettings.layout),
                                            alertKeys: Self.alwaysPolledKeys(storedSettings),
                                            widgets: extraPage?.widgets ?? [], refused: refusedConsultIDs)
    }

    /// Keeps poll changes in order (separate tasks could overtake each other).
    private func enqueuePollChange(_ change: @escaping @Sendable () async -> Void) {
        let previous = pollChange
        pollChange = Task {
            await previous?.value
            await change()
        }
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
        injectDerived(into: &snap)
        snapshot = snap
        let speedReading = snap.reading(.standard(.speed))
        speedLimit.updateVehicleSpeed(speedReading.status == .fresh ? speedReading.value : nil,
                                      enabled: storedSettings.speedLimitWarningEnabled,
                                      toleranceKmh: storedSettings.speedLimitToleranceKmh)
        for sink in sinks { sink.publish(snap, transitions: transitions) }
    }

    private func injectDerived(into snap: inout VehicleSnapshot) {
        let date = snap.reading(.standard(.maf)).date
        func put(_ x: ConsultIIExtraMetric, _ v: Double?) {
            snap.readings[x.key] = Reading(value: v, date: date, status: v == nil ? .missing : .fresh)
        }
        put(ConsultIIMetrics.horsepower, fuel.hp)
        var fuelValue: Double?
        if let d = fuel.display() {
            switch d {
            case .litersPer100(let v), .litersPerHour(let v): fuelValue = v
            }
        }
        put(ConsultIIMetrics.fuelEconomy, fuelValue)
        put(ConsultIIMetrics.instFuel, fuel.instantLitersPer100)
        put(ConsultIIMetrics.fuelUsed, fuel.method == nil ? nil : fuel.usedLiters)
        put(ConsultIIMetrics.fuelRange, fuelTank.rangeKm(litersPer100: storedSettings.fuelTargetLitersPer100))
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
        if isConsultSession { applyPollPlan() }
        updateScreenAwake()
        // A Live Activity can end while we were away (8 h limit / dismissed); try again when visible.
        if foreground, active != nil, usesSystemServices { LiveActivityController.shared.start() }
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

    private static func layoutKeys(_ layout: GaugeLayout) -> [MetricKey] {
        [layout.left, layout.right] + layout.strip
    }

    /// Trip fuel and the tank level need airflow and injection pulse on every drive; without a fuel tile they
    /// join the slow round robin, so RPM and speed keep their refresh rate.
    private static func alwaysPolledKeys(_ settings: AppSettings) -> [MetricKey] {
        settings.alerts.rules.map { $0.metric } + [.standard(.maf)] + [ConsultIIMetrics.key(for: 0x1206)].compactMap { $0 }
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
            var sessionSettings = new.session
            sessionSettings.preferredProtocol = new.vehicleProtocol.preferredELMProtocol
            Task { await s.update(settings: sessionSettings) }
        }
        if old.keepAwake != new.keepAwake { updateScreenAwake() }
        if old.extraPages != new.extraPages { trackHistory() }
        if old.layout != new.layout || old.alerts.rules != new.alerts.rules || old.extraPages != new.extraPages,
           isConsultSession {
            applyPollPlan()
        }

        if active != nil, !canStartNormalSession {
            stopSession()
            return
        }
        guard active != nil else { return }
        let transportChanged = old.transport != new.transport
        let adapterChanged = new.transport == .bluetooth && old.adapter?.peripheralID != new.adapter?.peripheralID
        // Switching OBD-II <-> Consult II restarts the Bluetooth session with the other implementation.
        let protocolChanged = old.usesConsultSession != new.usesConsultSession
            || (new.transport == .bluetooth && old.vehicleProtocol != new.vehicleProtocol)
        if transportChanged || adapterChanged || protocolChanged {
            if case .demo(let a) = old.transport, case .demo(let b) = new.transport, a != b, let sim = simulator {
                Task { await sim.setScenario(b) }
            } else {
                stopSession()
                startSession()
            }
        }
    }
}
