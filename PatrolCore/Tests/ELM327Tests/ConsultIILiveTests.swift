import Testing
import Foundation
import PIDDecoding
@testable import ELM327

@Suite struct ConsultIIParserTests {
    private func frame(_ text: String) -> ConsultIIFrame? {
        if case .positive(let f) = ConsultIIParser.parse(text) { return f }
        return nil
    }

    @Test func realFramesFromLog() {
        let cases: [(String, UInt16, [UInt8], Int)] = [
            ("84FC106211021A1F", 0x1102, [0x1A], 0x1A),
            ("85FC10621201006369", 0x1201, [0x00, 0x63], 0x63),
            ("84FC10621101888C", 0x1101, [0x88], 0x88),
            ("84FC10621103AFB5", 0x1103, [0xAF], 0xAF),
            ("85FC10621209053346", 0x1209, [0x05, 0x33], 0x0533),
            ("85FC1062130220BFE7", 0x1302, [0x20, 0xBF], 0x20BF),
            ("85FC10621201006A70", 0x1201, [0x00, 0x6A], 0x6A),
        ]
        for (text, id, data, value) in cases {
            let f = frame(text)
            #expect(f?.id == id, "\(text)")
            #expect(f?.data == data, "\(text)")
            #expect(f?.rawValue == value, "\(text)")
        }
        #expect(frame("85FC10621201006369")?.hex == "0063")
    }

    @Test func adapterTextAroundFrame() {
        let a = frame("BUS INIT: OK\r85FC10621201006A70\r\r>")
        let b = frame("BUS INIT: OK85FC10621201006A70")
        let c = frame("SEARCHING...\n85 FC 10 62 12 01 00 6A 70\n")
        #expect(a?.rawValue == 0x6A)
        #expect(b?.rawValue == 0x6A)
        #expect(c?.rawValue == 0x6A)
    }

    @Test func checksumAndLengthRejected() {
        let badSum = ConsultIIParser.parse("84FC10621101888D")
        let badLen = ConsultIIParser.parse("85FC10621101888C")
        let noSum = ConsultIIParser.parse("84FC10621101 88")
        #expect({ if case .invalid(let w) = badSum { w.contains("checksum") } else { false } }())
        #expect({ if case .invalid = badLen { true } else { false } }())
        #expect({ if case .invalid = noSum { true } else { false } }())
        let noData = ConsultIIParser.parse("NO DATA")
        let busErr = ConsultIIParser.parse("BUS INIT: ERROR")
        #expect(noData == .invalid("NO DATA"))
        #expect({ if case .invalid = busErr { true } else { false } }())
    }

    @Test func negativeReply() {
        let withSum = ConsultIIParser.parse("83FC107F221242")
        let withoutSum = ConsultIIParser.parse("83FC107F2212")
        let badSum = ConsultIIParser.parse("83FC107F221243")
        #expect(withSum == .negative(service: 0x22, code: 0x12))
        #expect(withoutSum == .negative(service: 0x22, code: 0x12))
        #expect({ if case .invalid = badSum { true } else { false } }())
    }

    @Test func candidateMath() {
        func v(_ id: UInt16, _ raw: Int) -> Double? { ConsultIICandidates.candidate(for: id).value(raw) }
        #expect(v(0x1201, 0x65) == 1262.5)
        #expect(v(0x1101, 0x88) == 86)
        #expect(abs((v(0x1103, 0xAF) ?? 0) - 14.0) < 1e-9)
        #expect(v(0x1102, 0x1A) == 52)
        #expect(v(0x110D, 66) == 825)
        #expect(v(0x1123, 100) == 0)
        #expect(abs((v(0x1119, 45) ?? 0) - 0.45) < 1e-9)
        #expect(abs((v(0x1204, 200) ?? 0) - 1.0) < 1e-9)
        #expect(abs((v(0x1209, 0x0533) ?? 0) - 13.31) < 1e-9)   // MAF g/s x0.01, not injection
        #expect(ConsultIICandidates.candidate(for: 0x1302).label == "bit flags")
        #expect(ConsultIICandidates.candidate(for: 0x1302).kind == .bitFlags)
        #expect(ConsultIICandidates.candidate(for: 0x1100).kind == .staticInfo)
        #expect(ConsultIICandidates.candidate(for: 0x112D).kind == .unknown)
        for id in ConsultIICandidates.pollIDs { #expect(ConsultIICandidates.all[id] != nil) }
        #expect(ConsultIICandidates.pollIDs.count == 48)
        #expect(Set(ConsultIICandidates.pollIDs).count == 48)
        let row = ConsultIIRow(id: 0x120F, label: "unknown", unit: "")
        #expect(row.idHex == "120F")
    }

    @Test func sectionsAndBinary() {
        func section(_ id: UInt16) -> ConsultIILiveSection { ConsultIICandidates.candidate(for: id).section }
        #expect(section(0x1201) == .confirmed)
        #expect(section(0x1102) == .confirmed)
        #expect(section(0x1209) == .confirmed)
        #expect(section(0x1118) == .unconfirmed)
        #expect(section(0x1108) == .unconfirmed)
        #expect(section(0x1302) == .raw)
        #expect(section(0x1300) == .raw)
        #expect(section(0x1106) == .raw)
        #expect(ConsultIICandidates.binary(hex: "20BF") == "0010 0000 1011 1111")
        #expect(ConsultIICandidates.binary(hex: "05") == "0000 0101")
        #expect(ConsultIICandidates.binary(hex: "") == "")
        var row = ConsultIIRow(id: 0x1302, label: "bit flags", unit: "")
        row.rawHex = "20BF"
        #expect(row.rawBinary == "0010 0000 1011 1111")
    }

    @Test func pollCycleSchedule() {
        let fast: [UInt16] = [0x1201, 0x1101]
        let slow: [UInt16] = [0x1103]
        let once: [UInt16] = [0x1100, 0x1201]
        #expect(ConsultIISession.pollIDs(cycle: 0, fast: fast, slow: slow, once: once) == [0x1201, 0x1101, 0x1103, 0x1100])
        #expect(ConsultIISession.pollIDs(cycle: 1, fast: fast, slow: slow, once: []) == [0x1201, 0x1101, 0x1103])
        // Round-robin: one slow id per cycle, in order, wrapping.
        let rr: [UInt16] = [0x1209, 0x1123, 0x1125]
        let seq = (0..<6).map { ConsultIISession.pollIDs(cycle: $0, fast: [0x1201], slow: rr, once: []) }
        #expect(seq.map { $0.count } == [2, 2, 2, 2, 2, 2])
        #expect(seq.map { $0[0] } == [0x1201, 0x1201, 0x1201, 0x1201, 0x1201, 0x1201])
        #expect(seq.map { $0[1] } == [0x1209, 0x1123, 0x1125, 0x1209, 0x1123, 0x1125])
        // Nothing visible / selected: empty cycle.
        #expect(ConsultIISession.pollIDs(cycle: 4, fast: [], slow: [], once: []).isEmpty)
        let c0 = ConsultIISession.pollIDs(cycle: 0)
        #expect(c0.count == 5 + 1 + 6)
        #expect(ConsultIISession.pollIDs(cycle: 3).count == 6)
    }

    @Test func safetyFilter() {
        let accepted = ConsultIISafety.allowedAT.sorted() + ["2212011", "2212010401", "22 12 01", "221101", "2213021"]
        for c in accepted { #expect(ConsultIISafety.isAllowed(c), "\(c)") }
        let refused = ["ATFI", "ATSP3", "ATSH8110F1", "ATST10", "ATMA", "ATWM8110FC3E", "2101", "3E01", "1081",
                       "14FF00", "04", "2E120100", "22120", "2212G1", "", "AT Z1", "3101"]
        for c in refused { #expect(!ConsultIISafety.isAllowed(c), "\(c)") }
        let normalised = try? ConsultIISafety.validate("22 12 01 1")
        #expect(normalised == "2212011")
    }
}

/// Clock that only moves when told to; sleeps are real so request timeouts never fire early.
private final class SteppingTime: TimeSource, @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date(timeIntervalSince1970: 1_800_000_000)
    func now() -> Date { lock.withLock { date } }
    func move(_ seconds: Double) { lock.withLock { date += seconds } }
    func sleep(for duration: Duration) async throws { try await Task.sleep(for: duration) }
}

@Suite struct ConsultIISessionTests {
    static let replies: [String: String] = [
        "2212011": "85FC10621201006369",
        "2211011": "84FC10621101888C",
        "2211031": "84FC10621103AFB5",
        "2211021": "84FC106211021A1F",
        "2212091": "85FC10621209053346",
        "2213021": "85FC1062130220BFE7",
        "2211001": "83FC107F221242",
        "2211181": "84FC10621118888D",   // bad checksum
    ]

    private func makeTransport(startOK: Bool = true) -> MockTransport {
        let startCount = Box(0)
        return MockTransport { cmd in
            if cmd == "ATZ" { return MockTransport.reply("ELM327 v2.3") }
            if cmd.hasPrefix("AT") { return MockTransport.reply("OK") }
            if cmd == ConsultIISession.startRequest {
                startCount.value += 1
                if startOK, startCount.value >= 2 { return MockTransport.reply("BUS INIT: OK\r85FC10621201006A70") }
                return MockTransport.reply("BUS INIT: ERROR")
            }
            if let r = Self.replies[cmd] { return MockTransport.reply(r) }
            return MockTransport.reply(Self.genericReply(cmd))
        }
    }

    /// Valid one-byte frame (data 0x50) for any other 22xxxx1 read; 110D stays silent ("NO DATA").
    static func genericReply(_ cmd: String) -> String {
        guard cmd.count == 7, cmd.hasPrefix("22"), cmd != "22110D1",
              let a = UInt8(String(Array(cmd)[2...3]), radix: 16),
              let b = UInt8(String(Array(cmd)[4...5]), radix: 16) else { return "NO DATA" }
        let bytes: [UInt8] = [0x84, 0xFC, 0x10, 0x62, a, b, 0x50]
        var sum = 0
        for x in bytes { sum += Int(x) }
        let all: [UInt8] = bytes + [UInt8(sum & 0xFF)]
        return all.map { String(format: "%02X", $0) }.joined()
    }

    private func waitFor(seconds: Double = 20, _ cond: @Sendable () async -> Bool) async -> Bool {
        let end = ContinuousClock.now + .seconds(seconds)
        while ContinuousClock.now < end {
            if await cond() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return await cond()
    }

    @Test func setPollIDsChangesPollSetAndReadsOnceIDsOnce() async {
        let transport = makeTransport()
        let session = ConsultIISession(transport: transport, time: SystemTimeSource(), requestTimeout: .seconds(2),
                                       fastIDs: [0x1201], slowIDs: [], onceIDs: [0x1300])
        await session.start()
        let initCount = ConsultIISession.initCommands.count + 2 + 2
        let first = await waitFor { transport.sent.count >= initCount + 6 }
        #expect(first)
        await session.setPollIDs(fast: [0x1101], slow: [], once: [0x1300, 0x1100])
        let mark = transport.sent.count
        let second = await waitFor { transport.sent.count >= mark + 12 }
        #expect(second)
        await session.stop()
        let polled = Array(transport.sent.dropFirst(initCount))
        let reads = polled.filter { $0.hasPrefix("22") }
        #expect(reads.filter { $0 == "2213001" }.count == 1)       // static: read once
        #expect(reads.filter { $0 == "2211001" }.count == 1)       // newly visible static: read once
        #expect(Set(reads) == ["2212011", "2213001", "2211011", "2211001"])
        let tail = Array(reads.suffix(5))
        #expect(tail == ["2211011", "2211011", "2211011", "2211011", "2211011"])   // only the new poll set
        let rows = await session.snapshot()
        #expect(rows.map { $0.id } == [0x1101, 0x1300, 0x1100])
        let lists = await session.pollLists()
        #expect(lists.fast == [0x1101])
        #expect(lists.slow.isEmpty)
    }

    /// Acceleration test lists: speed every cycle, coolant by the clock, then back to the normal lists.
    @Test func timedCoolantIsReadEveryFiveSecondsBetweenSpeedReads() async {
        let transport = makeTransport()
        let time = SteppingTime()   // stands still until moved
        let session = ConsultIISession(transport: transport, time: time, requestTimeout: .seconds(2),
                                       fastIDs: [0x1102], slowIDs: [], onceIDs: [])
        func coolantReads(after mark: Int) -> Int {
            transport.sent.dropFirst(mark).filter { $0 == "2211011" }.count
        }
        await session.start()
        let running = await waitFor { transport.sent.last == "2211021" }
        #expect(running)

        await session.setPollIDs(fast: [0x1102], slow: [], timed: [0x1101])
        let mark = transport.sent.count
        for expected in 1...3 {
            let read = await waitFor { transport.sent.dropFirst(mark).filter { $0 == "2211011" }.count == expected }
            #expect(read)
            time.move(4.9)
            let early = transport.sent.count
            let more = await waitFor { transport.sent.count >= early + 20 }
            #expect(more)
            let stillSame = coolantReads(after: mark)
            #expect(stillSame == expected)   // not due yet: speed only
            if expected < 3 { time.move(0.2) }
        }
        let rows = await session.snapshot()
        let coolantRow = rows.first { $0.id == 0x1101 }
        #expect(coolantRow?.sampleCount == 3)   // the app gets the value from the snapshot
        let focused = Set(transport.sent.dropFirst(mark))
        #expect(focused == ["2211021", "2211011"])

        await session.setPollIDs(fast: [0x1201, 0x1102], slow: [0x1101, 0x1103])
        let restored = transport.sent.count
        let normal = await waitFor { transport.sent.count >= restored + 24 }
        #expect(normal)
        await session.stop()
        let tail = Array(transport.sent.dropFirst(restored + 3).prefix(18))
        let coolantCount = tail.filter { $0 == "2211011" }.count
        #expect(coolantCount == 3)   // one slow id per 3-request cycle, alternating with voltage
        #expect(Set(tail) == ["2212011", "2211021", "2211011", "2211031"])
    }

    @Test func scriptedInitRetryKeepaliveAndPollCadence() async {
        let transport = makeTransport()
        // Live-screen style lists: every value id each cycle, static ids once.
        let all: [UInt16] = ConsultIICandidates.fastIDs + ConsultIICandidates.slowIDs
        let session = ConsultIISession(transport: transport, time: SystemTimeSource(), requestTimeout: .seconds(2),
                                       fastIDs: all, slowIDs: [], onceIDs: ConsultIICandidates.staticIDs)
        let states = Box<[ConsultIIState]>([])
        let stream = session.stateStream
        let collector = Task { for await s in stream { states.value.append(s) } }

        await session.start()
        let initCount = ConsultIISession.initCommands.count + 2 + 2
        let pollTarget = 261   // cycles 0..5 (258) plus part of cycle 6
        let reached = await waitFor { transport.sent.count >= initCount + pollTarget }
        #expect(reached)
        await session.stop()
        let finalState = await session.state
        #expect(finalState == .idle)

        let sent = transport.sent
        let expectedInit = ConsultIISession.initCommands + ["2212010401", "2212010401", "ATWM221201", "ATST64"]
        #expect(Array(sent.prefix(initCount)) == expectedInit)
        #expect(!sent.contains("ATFI"))
        for c in sent { #expect(ConsultIISafety.isAllowed(c), "\(c)") }

        var expectedPoll: [String] = []
        for cycle in 0..<6 {
            let once: [UInt16] = cycle == 0 ? ConsultIICandidates.staticIDs : []
            let ids = ConsultIISession.pollIDs(cycle: cycle, fast: all, slow: [], once: once)
            expectedPoll += ids.map(ConsultIISession.pollCommand)
        }
        #expect(expectedPoll.count == 258)   // 48 + 5 x 42
        #expect(Array(sent.dropFirst(initCount).prefix(expectedPoll.count)) == expectedPoll)
        #expect(Array(expectedPoll.prefix(5)) == ["2212011", "2211011", "2211031", "2211021", "2212091"])

        let rows = await session.snapshot()
        let byID = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        let rpm = byID[0x1201]
        #expect(rpm?.rawDecimal == 0x63)
        #expect(rpm?.rawHex == "0063")
        #expect(rpm?.candidateValue == 1237.5)
        #expect(rpm?.status == "ok")
        #expect((rpm?.sampleCount ?? 0) >= 6)
        #expect(rpm?.lastUpdate != nil)
        #expect(byID[0x1101]?.candidateValue == 86)
        #expect(byID[0x1302]?.rawHex == "20BF")
        #expect(byID[0x1302]?.candidateValue == nil)
        #expect(byID[0x1302]?.rawBinary == "0010 0000 1011 1111")
        #expect(abs((byID[0x1209]?.candidateValue ?? 0) - 13.31) < 1e-9)
        #expect(byID[0x1300]?.sampleCount == 1)   // static: read once
        #expect(byID[0x1201]?.status == "ok")
        #expect(byID[0x1100]?.status == "rejected")
        #expect(byID[0x1118]?.status == "invalid")
        #expect(byID[0x110D]?.status == "no reply")
        #expect(byID[0x110D]?.sampleCount == 0)
        #expect(rows.map(\.id) == ConsultIICandidates.pollIDs)

        let text = await session.tableText()
        #expect(text.hasPrefix("Consult II values"))
        #expect(text.contains("verify on drive"))
        #expect(text.contains("1201"))
        #expect(text.contains("0010 0000 1011 1111"))

        try? await Task.sleep(for: .milliseconds(50))
        collector.cancel()
        let seen = states.value
        #expect(seen.first == .connecting)
        #expect(seen.contains(.running))
        #expect(seen.last == .idle)
    }

    @Test func busInitFailsThreeTimes() async {
        let transport = makeTransport(startOK: false)
        let session = ConsultIISession(transport: transport, time: SystemTimeSource(), requestTimeout: .seconds(2))
        await session.start()
        let done = await waitFor {
            if case .failed = await session.state { return true }
            return false
        }
        #expect(done)
        let sent = transport.sent
        #expect(sent.filter { $0 == ConsultIISession.startRequest }.count == 3)
        #expect(!sent.contains("ATWM221201"))
        #expect(!sent.contains { $0.hasSuffix("1") && $0.hasPrefix("22") && $0.count == 7 })
    }

    @Test func openFailsOnceThenRetrySucceeds() async {
        let transport = makeTransport()
        transport.failOpens(1, with: .openFailed("Peer removed pairing information"))
        let session = ConsultIISession(transport: transport, time: SystemTimeSource(), requestTimeout: .seconds(2))
        await session.start()
        let running = await waitFor { await session.state == .running }
        #expect(running)
        #expect(transport.openCount == 2)
        await session.stop()
    }

    @Test func openAlwaysFailsReportsErrorAndElapsed() async {
        let transport = makeTransport()
        transport.failOpens(Int.max, with: .unavailable(.unsupported))
        let session = ConsultIISession(transport: transport, time: SystemTimeSource(), requestTimeout: .seconds(2))
        await session.start()
        let failed = await waitFor {
            if case .failed = await session.state { return true }
            return false
        }
        #expect(failed)
        let finalState = await session.state
        var text = ""
        if case .failed(let reason) = finalState { text = reason }
        #expect(text.contains("Could not open the adapter"), "\(text)")
        #expect(text.contains("unsupported"), "\(text)")
        #expect(text.contains("after"), "\(text)")
        #expect(transport.openCount == 2)
        #expect(transport.sent.isEmpty)
    }

    @Test func openFromUncancelledParentTaskReachesRunning() async {
        let transport = makeTransport()
        let session = ConsultIISession(transport: transport, time: SystemTimeSource(), requestTimeout: .seconds(2))
        let starter = Task { await session.start() }
        await starter.value
        let running = await waitFor { await session.state == .running }
        #expect(running)
        #expect(transport.openCount == 1)
        await session.stop()
        let finalState = await session.state
        #expect(finalState == .idle)
    }

    @Test func stopWhileWaitingForReply() async {
        // Adapter goes silent after init: stop must still return promptly.
        let transport = MockTransport { cmd in
            if cmd == "ATZ" { return MockTransport.reply("ELM327 v2.3") }
            if cmd.hasPrefix("AT") { return MockTransport.reply("OK") }
            if cmd == ConsultIISession.startRequest { return MockTransport.reply("85FC10621201006A70") }
            return nil
        }
        let session = ConsultIISession(transport: transport, time: SystemTimeSource(), requestTimeout: .seconds(30))
        await session.start()
        let polling = await waitFor { transport.sent.contains("2212011") }
        #expect(polling)
        let started = ContinuousClock.now
        await session.stop()
        #expect(ContinuousClock.now - started < .seconds(5))
        let finalState = await session.state
        #expect(finalState == .idle)
    }
}
