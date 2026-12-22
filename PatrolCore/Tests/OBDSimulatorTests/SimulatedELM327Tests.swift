// SimulatedELM327Tests.swift (WP4). Self-contained: does not use ELM327 parser code, only the raw wire text.
import Foundation
import Testing
import PIDDecoding
import ELM327
@testable import OBDSimulator

actor WireBuffer {
    private(set) var text = ""
    private(set) var chunkSizes: [Int] = []
    func append(_ bytes: [UInt8]) {
        text += String(decoding: bytes, as: UTF8.self)
        chunkSizes.append(bytes.count)
    }
    func clear() { text = ""; chunkSizes = [] }
}

final class SimRig: @unchecked Sendable {
    let time = ManualTimeSource()
    let sim: SimulatedELM327
    let wire = WireBuffer()
    var reader: Task<Void, Never>?

    init(_ scenario: Scenario, _ options: SimOptions = SimOptions()) {
        sim = SimulatedELM327(scenario: scenario, options: options, time: time)
        let stream = sim.inbound
        let wire = self.wire
        reader = Task { for await chunk in stream { await wire.append(chunk) } }
    }

    deinit { reader?.cancel() }

    func open() async throws { try await sim.open() }

    /// Sends one command and advances virtual time until the ">" prompt arrives (max 20 virtual seconds).
    @discardableResult
    func request(_ cmd: String, maxSeconds: Double = 20) async throws -> String {
        await wire.clear()
        try await sim.send(Array((cmd + "\r").utf8))
        var waited = 0.0
        let started = ContinuousClock.now
        let overruns = time.advanceOverruns
        while waited < min(maxSeconds, 120) {
            await time.advance(by: .milliseconds(100))   // always advances, whatever the wire is doing
            waited += 0.1
            for _ in 0..<3 { await Task.yield() }
            try? await Task.sleep(for: .milliseconds(1))
            let t = await wire.text
            if t.hasSuffix(">") { return t }
            if ContinuousClock.now - started > .seconds(30) || time.advanceOverruns != overruns {
                Issue.record("request(\(cmd)) gave up: real-time cap hit or clock spinning")
                return await wire.text
            }
        }
        Issue.record("request(\(cmd)) saw no \">\" prompt within \(maxSeconds) virtual s")
        return await wire.text
    }

    /// Reply with echo, prompt and blank lines removed, split into trimmed lines.
    func lines(_ cmd: String) async throws -> [String] {
        let raw = try await request(cmd)
        return raw.replacingOccurrences(of: ">", with: "")
            .split(whereSeparator: { $0 == "\r" || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    func bytes(_ cmd: String) async throws -> [UInt8] {
        let l = try await lines(cmd)
        return SimHex.parse((l.last ?? "").replacingOccurrences(of: " ", with: ""))
    }

    func quietSetup() async throws {
        try await open()
        for c in ["ATZ", "ATE0", "ATL0", "ATS0", "ATH0"] { try await request(c) }
    }

    /// Sends a command without waiting for the reply, returning once the simulator has started its latency
    /// sleep (otherwise a following `advance` can run before the sleep deadline is registered).
    func sendAndAwaitSleep(_ cmd: String) async throws {
        await wire.clear()
        try await sim.send(Array((cmd + "\r").utf8))
        if !(await pump { time.pendingSleepers > 0 }) {
            Issue.record("sendAndAwaitSleep(\(cmd)): simulator never started its latency sleep")
        }
    }

    /// Yields until `condition` holds. Bounded by iteration count (not wall-clock), so a slow runner just takes
    /// longer instead of giving up early.
    @discardableResult
    func pump(maxIterations: Int = 200_000, until condition: () async -> Bool) async -> Bool {
        for _ in 0..<maxIterations {
            if await condition() { return true }
            await Task.yield()
        }
        return await condition()
    }

    func advance(_ s: Double) async {
        await time.advance(by: .milliseconds(Int(s * 1000)))
        try? await Task.sleep(for: .milliseconds(1))
    }
}

@Test(.timeLimit(.minutes(1))) func echoUntilATE0() async throws {
    let r = SimRig(.idle)
    try await r.open()
    let first = try await r.request("ATE0")
    #expect(first.hasPrefix("ATE0\r"))
    #expect(first.contains("OK"))
    let second = try await r.request("ATL0")
    #expect(!second.contains("ATL0"))
    #expect(second.contains("OK"))
    #expect(try await r.lines("ATS0") == ["OK"])
    #expect(try await r.lines("ATH0") == ["OK"])
}

@Test(.timeLimit(.minutes(1))) func replyFormatEndsWithPrompt() async throws {
    let r = SimRig(.idle)
    try await r.open()
    try await r.request("ATE0")
    let raw = try await r.request("ATI")
    #expect(raw == "ELM327 v1.5\r\n\r\n>")
    try await r.request("ATL0")
    #expect(try await r.request("ATI") == "ELM327 v1.5\r\r>")
}

@Test(.timeLimit(.minutes(1))) func unknownCommandsAnswerQuestionMark() async throws {
    let r = SimRig(.idle)
    try await r.quietSetup()
    #expect(try await r.lines("ATXYZ") == ["?"])
    #expect(try await r.lines("HELLO") == ["?"])
    #expect(try await r.lines("ATSP9") == ["OK"])
    #expect(try await r.lines("ATSPZ") == ["?"])
}

@Test(.timeLimit(.minutes(1))) func autoDetectSearchesThenAnswersAndReportsProtocol() async throws {
    let r = SimRig(.idle)
    try await r.quietSetup()
    #expect(try await r.lines("ATSP0") == ["OK"])
    #expect(try await r.lines("ATDPN") == ["A0"])
    let l = try await r.lines("0100")
    #expect(l.first == "SEARCHING...")
    #expect(l.last?.hasPrefix("41 00") == true || l.last?.hasPrefix("4100") == true)
    #expect(try await r.lines("ATDPN") == ["A6"])
}

@Test(.timeLimit(.minutes(1))) func bitmapsMatchActualPIDAnswers() async throws {
    let r = SimRig(.idle)
    try await r.quietSetup()
    var supported = Set<Int>()
    for base in [0x00, 0x20, 0x40] {
        let b = try await r.bytes("01" + SimHex.byte(UInt8(base)))
        #expect(b.count == 6)
        guard b.count == 6 else { continue }
        for off in 1...32 {
            if b[2 + (off - 1) / 8] & UInt8(0x80 >> ((off - 1) % 8)) != 0 { supported.insert(base + off) }
        }
    }
    #expect(supported.contains(0x20) && supported.contains(0x40) && supported.contains(0x42))
    for pid in 1...0x5F where ![0x20, 0x40].contains(pid) {
        let l = try await r.lines("01" + SimHex.byte(UInt8(pid)))
        let answered = l.last != "NO DATA"
        #expect(answered == supported.contains(pid), "pid \(pid)")
    }
}

@Test(.timeLimit(.minutes(1))) func idleValuesDecodeWithStandardFormulas() async throws {
    let r = SimRig(.idle)
    try await r.quietSetup()
    let rpm = try await r.bytes("010C")
    #expect(rpm.count == 4)
    let rpmValue = Double(256 * Int(rpm[2]) + Int(rpm[3])) / 4
    #expect(abs(rpmValue - 750) < 40)
    let cool = try await r.bytes("0105")
    #expect(Int(cool[2]) - 40 == 90)
    let volt = try await r.bytes("0142")
    #expect(abs(Double(256 * Int(volt[2]) + Int(volt[3])) / 1000 - 14.0) < 0.05)
    let speed = try await r.bytes("010D")
    #expect(speed[2] == 0)
}

@Test(.timeLimit(.minutes(1))) func coldStartCoolantWarmsUp() async throws {
    let r = SimRig(.coldStart)
    try await r.quietSetup()
    let c0 = try await r.bytes("0105")
    #expect(abs(Double(c0[2]) - 40 - 15) < 3)
    await r.advance(100)
    let c1 = try await r.bytes("0105")
    let t = Double(c1[2]) - 40
    #expect(t > 50 && t < 62)
}

@Test(.timeLimit(.minutes(1))) func drivingSpeedFollowsCycle() async throws {
    let r = SimRig(.driving)
    try await r.quietSetup()
    #expect(try await r.bytes("010D")[2] < 5)
    await r.advance(30)
    let s = Int(try await r.bytes("010D")[2])
    #expect(s > 100 && s <= 112)
}

@Test(.timeLimit(.minutes(1))) func overheatingCrossesCriticalCoolant() async throws {
    let r = SimRig(.overheating)
    try await r.quietSetup()
    let c0 = Int(try await r.bytes("0105")[2]) - 40
    #expect(c0 >= 94 && c0 <= 97)
    await r.advance(100)
    let c1 = Int(try await r.bytes("0105")[2]) - 40
    #expect(c1 > 112)
}

@Test(.timeLimit(.minutes(1))) func lowVoltageReportsLowVoltsOnPIDAndATRV() async throws {
    let r = SimRig(.lowVoltage)
    try await r.quietSetup()
    let v = try await r.bytes("0142")
    #expect(abs(Double(256 * Int(v[2]) + Int(v[3])) / 1000 - 12.4) < 0.05)
    #expect(try await r.lines("ATRV") == ["12.4V"])
}

@Test(.timeLimit(.minutes(1))) func missingPID42IsNoDataAndNotAdvertised() async throws {
    var o = SimOptions(); o.supportsPID42 = false
    let r = SimRig(.idle, o)
    try await r.quietSetup()
    #expect(try await r.lines("0142").last == "NO DATA")
    #expect(try await r.lines("0140").last == "NO DATA")
    let b = try await r.bytes("0120")
    #expect(b.count == 6)
    // chain bit for 0140 (last bit of 0120's map) must be clear
    #expect(b[5] & 0x01 == 0)
    #expect(try await r.lines("ATRV").last?.hasSuffix("V") == true)
}

@Test(.timeLimit(.minutes(1))) func kLineVariantRejectsAutoDetect() async throws {
    var o = SimOptions(); o.failAutoDetect = true; o.workingProtocol = .kwpFast
    let r = SimRig(.idle, o)
    try await r.quietSetup()
    #expect(try await r.lines("ATSP0") == ["OK"])
    let l = try await r.lines("0100")
    #expect(l == ["SEARCHING...", "UNABLE TO CONNECT"])
    #expect(try await r.lines("ATSP3").first == "OK")
    #expect(try await r.lines("0100").last == "BUS INIT: ...ERROR")
    #expect(try await r.lines("ATSP5") == ["OK"])
    let ok = try await r.lines("0100")
    #expect(ok.first == "BUS INIT: ...OK")
    #expect(ok.last?.hasPrefix("41 00") == true || ok.last?.hasPrefix("4100") == true)
    #expect(try await r.lines("ATDPN") == ["5"])
}

@Test(.timeLimit(.minutes(1))) func kLineSlowInitDelaysFirstReply() async throws {
    var o = SimOptions(); o.workingProtocol = .iso9141
    let r = SimRig(.idle, o)
    try await r.quietSetup()
    _ = try await r.lines("ATSP3")
    try await r.sendAndAwaitSleep("0100")
    await r.advance(2.0)
    #expect(await r.wire.text.isEmpty)
    await r.advance(2.0)
    #expect(await r.wire.text.contains("BUS INIT"))
}

@Test(.timeLimit(.minutes(1))) func canDTCsUseMultiFrameAndClearEmptiesThem() async throws {
    let r = SimRig(.idle)
    try await r.quietSetup()
    _ = try await r.lines("ATS1")
    _ = try await r.lines("0100")   // real ELM prints SEARCHING... on the first bus request; get it out of the way
    // 3 stored codes = 6 bytes + 43 + count -> 8 bytes -> multi-frame.
    let l = try await r.lines("03")
    #expect(l.first == "008")
    #expect(l.count == 3)
    #expect(l[1].hasPrefix("0:") && l[2].hasPrefix("1:"))
    #expect(try await r.lines("07").count == 1)   // single P0171 -> single frame
    #expect(try await r.lines("04").last?.hasPrefix("44") == true)
    let after = try await r.lines("03")
    #expect(after.last?.hasPrefix("43 00") == true)
}

@Test(.timeLimit(.minutes(1))) func kLineDTCsHaveNoCountByteAndPadding() async throws {
    var o = SimOptions(); o.workingProtocol = .kwpFast; o.failAutoDetect = true
    let r = SimRig(.idle, o)
    try await r.quietSetup()
    _ = try await r.lines("ATS1")
    _ = try await r.lines("ATSP5")
    _ = try await r.lines("0100")
    let l = try await r.lines("03")
    #expect(l == ["43 01 28 04 20 04 55"])
    _ = try await r.lines("04")
    #expect(try await r.lines("03") == ["43 00 00 00 00 00 00"])
}

@Test(.timeLimit(.minutes(1))) func headersOnShowEcuAddress() async throws {
    let r = SimRig(.idle)
    try await r.quietSetup()
    #expect(try await r.lines("ATS1") == ["OK"])
    #expect(try await r.lines("ATH1") == ["OK"])
    let l = try await r.lines("0100")
    #expect(l.last?.hasPrefix("7E8 06 41 00") == true)
}

@Test(.timeLimit(.minutes(1))) func chunksRespectConfiguredBoundsAndAreDeterministic() async throws {
    var o = SimOptions(); o.splitChunkSize = 2...4; o.seed = 42
    func run() async throws -> [Int] {
        let r = SimRig(.idle, o)
        try await r.open()
        _ = try await r.request("ATI")
        return await r.wire.chunkSizes
    }
    let a = try await run()
    let b = try await run()
    #expect(a == b)
    #expect(a.dropLast().allSatisfy { (2...4).contains($0) })
    #expect(a.count > 1)
}

@Test(.timeLimit(.minutes(1))) func responseLatencyIsHonoured() async throws {
    var o = SimOptions(); o.responseLatency = .milliseconds(500)
    let r = SimRig(.idle, o)
    try await r.open()
    try await r.sendAndAwaitSleep("ATI")
    await r.advance(0.3)
    #expect(await r.wire.text.isEmpty)
    await r.advance(0.3)
    #expect(await r.wire.text.contains("ELM327"))
}

@Test(.timeLimit(.minutes(1))) func sendBeforeOpenThrows() async {
    let r = SimRig(.idle)
    await #expect(throws: TransportError.notConnected) { try await r.sim.send([65]) }
}

@Test(.timeLimit(.minutes(1))) func atzResetsBusAndEcho() async throws {
    let r = SimRig(.idle)
    try await r.quietSetup()
    _ = try await r.lines("0100")
    #expect(try await r.lines("ATDPN") == ["A6"])
    let z = try await r.request("ATZ")
    #expect(z.contains("ELM327 v1.5"))
    #expect(try await r.request("ATI").hasPrefix("ATI"))   // echo back on
}

@Test(.timeLimit(.minutes(1))) func scenarioSwitchTakesEffect() async throws {
    let r = SimRig(.idle)
    try await r.quietSetup()
    #expect(Int(try await r.bytes("0105")[2]) - 40 == 90)
    await r.sim.setScenario(.overheating)
    await r.advance(100)
    #expect(Int(try await r.bytes("0105")[2]) - 40 > 112)
}

@Test(.timeLimit(.minutes(1))) func disconnectionScenarioFailsOpenThenDropsAfterInterval() async throws {
    let r = SimRig(.disconnection)
    let stream = r.sim.states
    let log = StateLog()
    let task = Task { for await s in stream { await log.add(s) } }
    defer { task.cancel() }
    for _ in 0..<2 {
        await #expect(throws: TransportError.notConnected) { try await r.sim.open() }
    }
    try await r.sim.open()
    // The drop timer is registered by a task spawned from open(); advancing before it has registered its
    // sleep would put the deadline relative to the already-advanced clock and the drop would never fire.
    #expect(await r.pump { r.time.pendingSleepers >= 1 })
    try await r.sim.send(Array("ATI\r".utf8))   // link is usable
    await r.advance(19)
    #expect(!(await log.items.contains(.disconnected(reason: "Simulated link loss"))))
    await r.advance(2)
    await r.pump { await log.items.contains(.disconnected(reason: "Simulated link loss")) }
    #expect(await log.items.contains(.disconnected(reason: "Simulated link loss")))
    await #expect(throws: TransportError.notConnected) { try await r.sim.send([65]) }
    // Failures start over after each drop.
    await #expect(throws: TransportError.notConnected) { try await r.sim.open() }
}

actor StateLog {
    var items: [TransportState] = []
    func add(_ s: TransportState) { items.append(s) }
}

@Test(.timeLimit(.minutes(1))) func demoFeedsOilTemperatureAndManifoldPressure() async throws {
    let r = SimRig(.idle)
    try await r.quietSetup()
    #expect(try await r.bytes("015C") == [0x41, 0x5C, 132])          // 92 deg C
    let map = try await r.bytes("010B")
    #expect(map.count == 3 && map[2] > 30 && map[2] < 60)            // idle vacuum, kPa
    #expect(try await r.bytes("0133") == [0x41, 0x33, 101])
    let bitmap = try await r.bytes("0140")
    #expect(bitmap.count == 6 && bitmap[5] & 0x10 != 0)               // 0x5C advertised
}
