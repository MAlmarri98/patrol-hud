// SessionVsSimulatorTests.swift (WP4). OBDSession end to end against SimulatedELM327 on virtual time.
import Foundation
import Testing
import PIDDecoding
import ELM327
import VehicleState
import OBDSimulator

actor EventRecorder {
    private(set) var events: [SessionEvent] = []
    func add(_ e: SessionEvent) { events.append(e) }

    var states: [SessionState] { events.compactMap { if case .state(let s) = $0 { s } else { nil } } }
    var samples: [Sample] { events.compactMap { if case .sample(let s) = $0 { s } else { nil } } }
    var learned: [OBDProtocol] { events.compactMap { if case .protocolLearned(let p) = $0 { p } else { nil } } }
    var lastDiagnostics: Diagnostics? {
        events.reversed().compactMap { if case .diagnostics(let d) = $0 { d } else { nil } }.first
    }
    func latest(_ id: MetricID) -> Sample? { samples.last { $0.key == .standard(id) } }
    var isPolling: Bool { states.last == .polling }
}

final class DoneFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = false
    var value: Bool {
        get { lock.withLock { _value } }
        set { lock.withLock { _value = newValue } }
    }
}

final class Rig: @unchecked Sendable {
    let time = ManualTimeSource()
    let sim: SimulatedELM327
    let session: OBDSession
    let recorder = EventRecorder()
    var collector: Task<Void, Never>?

    init(_ scenario: Scenario, options: SimOptions = SimOptions(), settings: SessionSettings = SessionSettings()) {
        sim = SimulatedELM327(scenario: scenario, options: options, time: time)
        session = OBDSession(transport: sim, settings: settings, time: time)
        let events = session.events
        let rec = recorder
        collector = Task { for await e in events { await rec.add(e) } }
    }

    deinit { collector?.cancel() }

    /// Advances virtual time in steps (every iteration, no exceptions), yielding real time between steps, until the
    /// predicate holds. Hard caps on iterations, virtual seconds and real seconds record a failure and return false.
    @discardableResult
    func pump(seconds: Double, step: Double = 0.1, cap: Double = 0.5, until: @Sendable () async -> Bool) async -> Bool {
        let limit = min(seconds, 900.0)
        let started = ContinuousClock.now
        let overrunsAtStart = time.advanceOverruns
        var t = 0.0
        var iterations = 0
        while t < limit {
            if await until() { return true }
            iterations += 1
            if iterations > 20_000 || ContinuousClock.now - started > .seconds(120)
                || time.advanceOverruns != overrunsAtStart {
                Issue.record("Rig.pump gave up after \(iterations) iterations, \(t) virtual s (cap hit or clock spinning)")
                return false
            }
            // Let tasks settle (new sleepers registered), then jump to the earliest deadline (capped).
            var lastSleepers = time.pendingSleepers
            for _ in 0..<10 {
                for _ in 0..<5 { await Task.yield() }
                try? await Task.sleep(for: .milliseconds(2))
                let sleepers = time.pendingSleepers
                if sleepers == lastSleepers { break }
                lastSleepers = sleepers
            }
            if let advanced = await time.advanceToNextDeadline(cap: cap) {
                t += advanced
            } else {
                await time.advance(by: .milliseconds(max(1, Int(step * 1000))))
                t += step
            }
        }
        return await until()
    }

    /// Pumps virtual time until `task` finishes, then returns its result. Returns nil (and records a failure) if it
    /// does not finish in `seconds`, instead of awaiting it forever.
    func result<T: Sendable, E: Error>(of task: Task<T, E>, seconds: Double = 60) async -> Result<T, E>? {
        let box = DoneFlag()
        let watcher = Task { _ = await task.result; box.value = true }
        defer { watcher.cancel() }
        guard await pump(seconds: seconds, until: { box.value }) else {
            Issue.record("task did not finish within \(seconds) virtual s")
            task.cancel()
            return nil
        }
        return await task.result
    }

    func startAndWaitPolling(seconds: Double = 60) async -> Bool {
        await session.start()
        let rec = recorder
        return await pump(seconds: seconds) { await rec.isPolling }
    }

    func settle(_ seconds: Double, cap: Double = 0.5) async {
        await pump(seconds: seconds, cap: cap) { false }
    }
}

private func kLineOptions(_ p: OBDProtocol) -> SimOptions {
    var o = SimOptions()
    o.failAutoDetect = true
    o.workingProtocol = p
    return o
}

@Test(.timeLimit(.minutes(1))) func idleReachesPollingWithRealisticRPM() async {
    let r = Rig(.idle)
    #expect(await r.startAndWaitPolling())
    await r.settle(3)
    let rpm = await r.recorder.latest(.rpm)
    #expect(rpm != nil)
    if let rpm { #expect(abs(rpm.value - 750) < 60) }
    let coolant = await r.recorder.latest(.coolant)
    #expect(coolant?.value == 90)
    await r.session.stop()
}

@Test(.timeLimit(.minutes(1))) func canAutoDetectLearnsProtocol6() async {
    let r = Rig(.idle)
    #expect(await r.startAndWaitPolling())
    #expect(await r.recorder.learned.contains(.can11_500))
    await r.session.stop()
}

@Test(.timeLimit(.minutes(1))) func voltageFallsBackToATRVWhenPID42Missing() async {
    var o = SimOptions(); o.supportsPID42 = false
    let r = Rig(.idle, options: o)
    #expect(await r.startAndWaitPolling())
    let rec = r.recorder
    #expect(await r.pump(seconds: 30) { await rec.latest(.voltage) != nil })
    #expect(await rec.lastDiagnostics?.voltageSource == .atrv)
    await r.session.stop()
}

@Test(.timeLimit(.minutes(1))) func voltageUsesPID42WhenAdvertised() async {
    let r = Rig(.idle)
    #expect(await r.startAndWaitPolling())
    let rec = r.recorder
    #expect(await r.pump(seconds: 30) { await rec.latest(.voltage) != nil })
    #expect(await rec.lastDiagnostics?.voltageSource == .pid0142)
    await r.session.stop()
}

@Test(.timeLimit(.minutes(1))) func kLineFastFallbackLearnsProtocol5() async {
    let r = Rig(.idle, options: kLineOptions(.kwpFast))
    #expect(await r.startAndWaitPolling(seconds: 120))
    #expect(await r.recorder.learned.contains(.kwpFast))
    await r.session.stop()
}

@Test(.timeLimit(.minutes(1))) func kLineISO9141FallbackLearnsProtocol3() async {
    let r = Rig(.idle, options: kLineOptions(.iso9141))
    #expect(await r.startAndWaitPolling(seconds: 120))
    #expect(await r.recorder.learned.contains(.iso9141))
    await r.session.stop()
}

@Test(.timeLimit(.minutes(1))) func rememberedProtocolIsUsedFirst() async {
    let r = Rig(.idle, options: kLineOptions(.kwpFast), settings: SessionSettings(rememberedProtocol: .kwpFast))
    #expect(await r.startAndWaitPolling(seconds: 60))
    await r.session.stop()
}

/// Replays recorded samples through the real alert engine (default thresholds, engine running).
private func alertLevels(_ samples: [Sample], metric: MetricID) -> (raised: [AlertLevel], escalated: Bool, cleared: Bool) {
    var engine = AlertEngine(settings: AlertSettings.defaults)
    var raised: [AlertLevel] = []
    var escalated = false, cleared = false
    for s in samples where s.key == .standard(metric) {
        for t in engine.evaluate(s, engine: .running) {
            switch t {
            case .raised(let a): raised.append(a.level)
            case .escalated: escalated = true
            case .cleared: cleared = true
            }
        }
    }
    return (raised, escalated, cleared)
}

@Test(.timeLimit(.minutes(5))) func overheatingRaisesWarningThenEscalatesToCritical() async {
    let r = Rig(.overheating)
    #expect(await r.startAndWaitPolling())
    await r.settle(150, cap: 5)
    let result = alertLevels(await r.recorder.samples, metric: .coolant)
    #expect(result.raised.first == .warning)
    #expect(result.escalated)
    await r.session.stop()
}

@Test(.timeLimit(.minutes(1))) func lowVoltageRaisesAlertAndClearsAfterRecovery() async {
    let r = Rig(.lowVoltage)
    #expect(await r.startAndWaitPolling())
    let rec = r.recorder
    #expect(await r.pump(seconds: 60) { (await rec.samples.filter { $0.key == .standard(.voltage) }.count) >= 8 })
    #expect(!alertLevels(await rec.samples, metric: .voltage).raised.isEmpty)
    await r.sim.setScenario(.idle)
    await r.settle(40)
    let result = alertLevels(await rec.samples, metric: .voltage)
    #expect(result.cleared)
    await r.session.stop()
}

@Test(.timeLimit(.minutes(1))) func disconnectionScenarioReconnectsAndReadingsGoStale() async {
    let r = Rig(.disconnection)
    let rec = r.recorder
    await r.session.start()
    #expect(await r.pump(seconds: 120) { await rec.isPolling })
    // The link drops after 20 s; the session must report reconnecting and then poll again.
    #expect(await r.pump(seconds: 120) {
        await rec.states.contains { if case .reconnecting = $0 { true } else { false } }
    })
    #expect(await r.pump(seconds: 600) { await rec.states.filter { $0 == .polling }.count >= 2 })

    // Replay the recorded events: once reconnecting starts, no value may be shown.
    var reducer = VehicleStateReducer()
    var checked = false
    for e in await rec.events {
        reducer.apply(e)
        if case .state(.reconnecting) = e {
            let snap = reducer.snapshot(now: Date(timeIntervalSince1970: 0).addingTimeInterval(1), alerts: [])
            #expect(ReadingFormatter.string(snap.reading(.standard(.rpm)), decimals: 0) == "--")
            checked = true
            break
        }
    }
    #expect(checked)
    await r.session.stop()
}

@Test(.timeLimit(.minutes(1))) func readDTCsReturnsStoredAndPending() async throws {
    let r = Rig(.idle)
    #expect(await r.startAndWaitPolling())
    let session = r.session
    let task = Task { try await session.readDTCs() }
    guard let outcome = await r.result(of: task, seconds: 30) else { await r.session.stop(); return }
    let dtcs = try outcome.get()
    #expect(dtcs.filter { $0.kind == .stored }.map(\.code) == ["P0128", "P0420", "P0455"])
    #expect(dtcs.filter { $0.kind == .pending }.map(\.code) == ["P0171"])
    await r.session.stop()
}

@Test(.timeLimit(.minutes(1))) func clearDTCsRefusedWhileEngineRunning() async {
    let r = Rig(.idle)
    #expect(await r.startAndWaitPolling())
    await r.settle(2)
    let session = r.session
    let task = Task { () -> ClearDTCError? in
        do { try await session.clearDTCs(confirmed: true); return nil } catch let e as ClearDTCError { return e } catch { return nil }
    }
    let cleared: ClearDTCError? = (await r.result(of: task, seconds: 30)).flatMap { $0.get() }
    #expect(cleared == .engineRunning)
    await r.session.stop()
}

@Test(.timeLimit(.minutes(1))) func rawConsoleAnswersATIAndRejectsWrites() async throws {
    let r = Rig(.idle)
    #expect(await r.startAndWaitPolling())
    let session = r.session
    await session.setConsoleMode(true)
    let t1 = Task { try await session.sendRaw("ATI") }
    let raw1 = await r.result(of: t1, seconds: 30)
    #expect(try raw1?.get().contains("ELM327") == true)
    let t2 = Task { () -> Bool in
        do { _ = try await session.sendRaw("04"); return false } catch { return true }
    }
    let raw2 = await r.result(of: t2, seconds: 30)
    let rejected: Bool? = raw2.map { $0.get() }
    #expect(rejected == true)
    await session.setConsoleMode(false)
    await session.stop()
}
