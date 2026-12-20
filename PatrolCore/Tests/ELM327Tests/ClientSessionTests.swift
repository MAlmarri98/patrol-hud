import Testing
import Foundation
import PIDDecoding
@testable import ELM327

@Suite("ELM327Client", .timeLimit(.minutes(1)))
struct ELM327ClientTests {
    private struct Rig {
        let transport: MockTransport
        let time: ManualTimeSource
        let client: ELM327Client
        let feeder: Task<Void, Never>

        init(responder: @escaping @Sendable (String) -> [[UInt8]]?) {
            let transport = MockTransport(responder: responder)
            let time = ManualTimeSource()
            let client = ELM327Client(transport: transport, time: time, log: LogBox())
            self.transport = transport
            self.time = time
            self.client = client
            self.feeder = Task {
                for await bytes in transport.inbound { await client.receive(bytes) }
            }
        }

        func finish() { feeder.cancel() }
    }

    /// Runs `request` in a task and advances virtual time until it finishes.
    private func run(_ rig: Rig, _ command: String, timeout: Duration = .seconds(1)) async -> Result<ELMReply, ELMError>? {
        let done = Box<Result<ELMReply, ELMError>?>(nil)
        let client = rig.client
        let task = Task { done.value = await client.request(command, timeout: timeout) }
        _ = await pump(rig.time, seconds: 10) { done.value != nil }
        task.cancel()
        return done.value
    }

    @Test func simpleRequest() async {
        let rig = Rig { cmd in cmd == "010C" ? MockTransport.reply("41 0C 1A F8") : nil }
        defer { rig.finish() }
        let result = await run(rig, "010C")
        guard case .success(let reply)? = result else { Issue.record("no reply: \(String(describing: result))"); return }
        #expect(reply.response == .data([[0x41, 0x0C, 0x1A, 0xF8]]))
        #expect(rig.transport.sent == ["010C"])
    }

    @Test func splitPacketsAreBuffered() async {
        let rig = Rig { cmd in
            cmd == "010C" ? [Array("41 0C ".utf8), Array("1A F8".utf8), Array("\r\r>".utf8)] : nil
        }
        defer { rig.finish() }
        let result = await run(rig, "010C")
        guard case .success(let reply)? = result else { Issue.record("no reply"); return }
        #expect(reply.response == .data([[0x41, 0x0C, 0x1A, 0xF8]]))
    }

    @Test func noDataIsAResponseNotAnError() async {
        let rig = Rig { _ in MockTransport.reply("NO DATA") }
        defer { rig.finish() }
        let result = await run(rig, "0105")
        guard case .success(let reply)? = result else { Issue.record("no reply"); return }
        #expect(reply.response == .noData)
    }

    @Test func silenceTimesOut() async {
        let rig = Rig { _ in nil }
        defer { rig.finish() }
        let result = await run(rig, "010C")
        guard case .failure(let e)? = result else { Issue.record("expected failure"); return }
        #expect(e == .timeout)
    }

    @Test func stoppedIsRetriedOnce() async {
        let calls = Box(0)
        let rig = Rig { cmd in
            guard cmd == "010C" else { return nil }
            calls.value += 1
            return calls.value == 1 ? MockTransport.reply("STOPPED") : MockTransport.reply("41 0C 0F A0")
        }
        defer { rig.finish() }
        let result = await run(rig, "010C")
        guard case .success(let reply)? = result else { Issue.record("no reply"); return }
        #expect(reply.response == .data([[0x41, 0x0C, 0x0F, 0xA0]]))
        #expect(calls.value == 2)
    }

    @Test func stoppedTwiceFails() async {
        let rig = Rig { _ in MockTransport.reply("STOPPED") }
        defer { rig.finish() }
        let result = await run(rig, "010C")
        guard case .failure(let e)? = result else { Issue.record("expected failure"); return }
        #expect(e == .stoppedTwice)
        #expect(rig.transport.sent.count == 2)
    }

    @Test func requestsAreSerialisedAndKeepTheirOwnReplies() async {
        let rig = Rig { cmd in
            switch cmd {
            case "010C": MockTransport.reply("41 0C 1A F8")
            case "010D": MockTransport.reply("41 0D 32")
            default: nil
            }
        }
        defer { rig.finish() }
        let a = Box<Result<ELMReply, ELMError>?>(nil)
        let b = Box<Result<ELMReply, ELMError>?>(nil)
        let client = rig.client
        let ta = Task { a.value = await client.request("010C", timeout: .seconds(1)) }
        let tb = Task { b.value = await client.request("010D", timeout: .seconds(1)) }
        _ = await pump(rig.time, seconds: 10) { a.value != nil && b.value != nil }
        ta.cancel(); tb.cancel()
        guard case .success(let ra)? = a.value, case .success(let rb)? = b.value else {
            Issue.record("missing replies"); return
        }
        #expect(ra.response == .data([[0x41, 0x0C, 0x1A, 0xF8]]))
        #expect(rb.response == .data([[0x41, 0x0D, 0x32]]))
        #expect(Set(rig.transport.sent) == ["010C", "010D"])
        #expect(rig.transport.sent.count == 2)
    }

    @Test func abortFailsPendingRequest() async {
        let rig = Rig { _ in nil }
        defer { rig.finish() }
        let done = Box<Result<ELMReply, ELMError>?>(nil)
        let client = rig.client
        let task = Task { done.value = await client.request("010C", timeout: .seconds(30)) }
        let transport = rig.transport
        _ = await pump(rig.time, seconds: 2, step: 0.01) { transport.sent.count == 1 }
        await client.abort()
        _ = await pump(rig.time, seconds: 3, step: 0.01) { done.value != nil }
        task.cancel()
        guard case .failure(let e)? = done.value else { Issue.record("expected failure"); return }
        #expect(e == .disconnected)
        // New requests fail until reset.
        let after = await client.request("010D", timeout: .seconds(1))
        guard case .failure(let e2) = after else { Issue.record("expected failure"); return }
        #expect(e2 == .disconnected)
    }
}

@Suite("OBDSession", .timeLimit(.minutes(1)))
struct OBDSessionTests {
    private static func responder(_ cmd: String) -> [[UInt8]]? {
        let r = MockTransport.reply
        switch cmd {
        case "ATZ": return r("ELM327 v1.5")
        case "ATDPN": return r("A6")
        case "ATRV": return r("12.6V")
        case "0100": return r("41 00 BE 1F A8 13")
        case "0120": return r("41 20 00 00 00 00")
        case "010C": return r("41 0C 1A F8")
        case "010D": return r("41 0D 32")
        case "0105": return r("41 05 69")
        case "0104": return r("NO DATA")
        default:
            if cmd.hasPrefix("AT") { return r("OK") }
            return r("NO DATA")
        }
    }

    private func collect(_ session: OBDSession, into box: Box<[SessionEvent]>) -> Task<Void, Never> {
        Task {
            for await e in session.events { box.value.append(e) }
        }
    }

    /// Drives the session on virtual time (no wall-clock deadlines) until the condition holds.
    private func waitUntil(_ time: ManualTimeSource, _ transport: MockTransport, seconds: Double = 120,
                           _ condition: @Sendable () -> Bool) async -> Bool {
        await pumpSession(time, transport, seconds: seconds) { condition() }
    }

    private static func hasSample(_ events: [SessionEvent], _ id: MetricID, value: Double, tolerance: Double = 0.01) -> Bool {
        events.contains { e in
            if case .sample(let s) = e, s.key == .standard(id), abs(s.value - value) <= tolerance { return true }
            return false
        }
    }

    @Test func connectsLearnsProtocolAndPolls() async {
        let transport = MockTransport(responder: Self.responder)
        let time = ManualTimeSource()
        let session = OBDSession(transport: transport, settings: SessionSettings(), time: time)
        let events = Box<[SessionEvent]>([])
        let collector = collect(session, into: events)
        await session.start()

        let ok = await waitUntil(time, transport) {
            let e = events.value
            return Self.hasSample(e, .rpm, value: 1726) && Self.hasSample(e, .coolant, value: 65)
        }
        await session.stop()
        collector.cancel()

        #expect(ok)
        let all = events.value
        #expect(all.contains { if case .protocolLearned(.can11_500) = $0 { return true } else { return false } })
        #expect(Self.hasSample(all, .speed, value: 50))
        // 0142 is not supported by the bitmap, so voltage comes from ATRV.
        #expect(Self.hasSample(all, .voltage, value: 12.6))
        // ATDPN was asked during negotiation.
        #expect(transport.sent.contains("ATDPN"))
        // Init order.
        let sent = transport.sent
        if let z = sent.firstIndex(of: "ATZ"), let p = sent.firstIndex(of: "ATSP0"), let q = sent.firstIndex(of: "0100") {
            #expect(z < p && p < q)
        } else {
            Issue.record("init commands missing: \(sent)")
        }
    }

    @Test func neverPollsUnsupportedPIDs() async {
        let transport = MockTransport(responder: Self.responder)
        let time = ManualTimeSource()
        let session = OBDSession(transport: transport, settings: SessionSettings(), time: time)
        let events = Box<[SessionEvent]>([])
        let collector = collect(session, into: events)
        await session.start()
        _ = await waitUntil(time, transport) { Self.hasSample(events.value, .rpm, value: 1726) }
        // Keep polling for 10 more virtual seconds; the unsupported PIDs must still never be sent.
        await pumpSession(time, transport, seconds: 10) { false }
        await session.stop()
        collector.cancel()

        // The bitmaps do not include 0x42 and 0x40 is not advertised, so neither is ever sent.
        #expect(!transport.sent.contains("0142"))
        #expect(!transport.sent.contains("0140"))
    }

    @Test func repeatedNoDataDemotesPID() async {
        let transport = MockTransport(responder: Self.responder)
        let time = ManualTimeSource()
        let session = OBDSession(transport: transport, settings: SessionSettings(), time: time)
        let events = Box<[SessionEvent]>([])
        let collector = collect(session, into: events)
        await session.start()

        let ok = await waitUntil(time, transport) {
            events.value.contains { if case .unsupported(.standard(.load)) = $0 { return true } else { return false } }
        }
        await session.stop()
        collector.cancel()
        #expect(ok)
        // No sample was ever invented for it.
        #expect(!events.value.contains { if case .sample(let s) = $0, s.key == .standard(.load) { return true } else { return false } })
    }

    @Test func rememberedProtocolIsUsed() async {
        let transport = MockTransport(responder: Self.responder)
        let time = ManualTimeSource()
        let session = OBDSession(transport: transport, settings: SessionSettings(rememberedProtocol: .kwpFast), time: time)
        let events = Box<[SessionEvent]>([])
        let collector = collect(session, into: events)
        await session.start()
        _ = await waitUntil(time, transport) { Self.hasSample(events.value, .rpm, value: 1726) }
        await session.stop()
        collector.cancel()
        #expect(transport.sent.contains("ATSP5"))
    }

    @Test func rawWriteServiceIsRejected() async {
        let transport = MockTransport(responder: Self.responder)
        let time = ManualTimeSource()
        let session = OBDSession(transport: transport, settings: SessionSettings(), time: time)
        let events = Box<[SessionEvent]>([])
        let collector = collect(session, into: events)
        await session.start()
        _ = await waitUntil(time, transport) { Self.hasSample(events.value, .rpm, value: 1726) }
        var rejected = false
        do { _ = try await session.sendRaw("2E1234") } catch {
            if case .rejected(.writeService(0x2E)) = error { rejected = true }
        }
        await session.stop()
        collector.cancel()
        #expect(rejected)
        #expect(!transport.sent.contains("2E1234"))
    }

    @Test func clearRefusedWhileEngineRunning() async {
        let transport = MockTransport(responder: Self.responder)
        let time = ManualTimeSource()
        let session = OBDSession(transport: transport, settings: SessionSettings(), time: time)
        let events = Box<[SessionEvent]>([])
        let collector = collect(session, into: events)
        await session.start()
        _ = await waitUntil(time, transport) { Self.hasSample(events.value, .rpm, value: 1726) }
        let outcome = Box<ClearDTCError?>(nil)
        let done = Box(false)
        let clearTask = Task {
            do { try await session.clearDTCs(confirmed: true) }
            catch let e as ClearDTCError { outcome.value = e }
            catch { }
            done.value = true
        }
        _ = await waitUntil(time, transport) { done.value }
        clearTask.cancel()
        let refusal = outcome.value
        await session.stop()
        collector.cancel()
        #expect(refusal == .engineRunning)
        #expect(!transport.sent.contains("04"))
    }

    // MARK: Negotiation recovery (real-car bug: all-zero 0100 bitmap)

    private static let realBitmap = "41 00 BE 1F A8 13"
    private static let zeroBitmap = "41 00 00 00 00 00"

    /// Common answers once a protocol works.
    private static func carReply(_ cmd: String, atdpn: String) -> [[UInt8]]? {
        let r = MockTransport.reply
        switch cmd {
        case "ATZ": return r("ELM327 v2.3")
        case "ATDPN": return r(atdpn)
        case "ATRV": return r("12.6V")
        case "0120": return r("41 20 00 00 00 00")
        case "010C": return r("41 0C 1A F8")
        case "010D": return r("41 0D 32")
        case "0105": return r("41 05 69")
        default:
            if cmd.hasPrefix("AT") { return r("OK") }
            return r("NO DATA")
        }
    }

    @Test func zeroBitmapOnProtocol3FallsThroughTo5AndIsRemembered() async {
        let current = Box("")
        let transport = MockTransport { cmd in
            if cmd.hasPrefix("ATSP") { current.value = cmd }
            if cmd == "0100" {
                switch current.value {
                case "ATSP3": return MockTransport.reply(Self.zeroBitmap)
                case "ATSP5": return MockTransport.reply(Self.realBitmap)
                default: return MockTransport.reply("UNABLE TO CONNECT")
                }
            }
            return Self.carReply(cmd, atdpn: "5")
        }
        let time = ManualTimeSource()
        let session = OBDSession(transport: transport, settings: SessionSettings(), time: time)
        let events = Box<[SessionEvent]>([])
        let collector = collect(session, into: events)
        await session.start()
        let ok = await waitUntil(time, transport) { Self.hasSample(events.value, .rpm, value: 1726) }
        await session.stop()
        collector.cancel()
        #expect(ok)
        let all = events.value
        #expect(all.contains { if case .protocolLearned(.kwpFast) = $0 { return true } else { return false } })
        #expect(!all.contains { if case .protocolLearned(.iso9141) = $0 { return true } else { return false } })
        #expect(transport.sent.contains("ATDPN"))
        let diagnosed = all.contains { if case .diagnostics(let d) = $0 { return d.protocolDescription?.contains("ATDPN 5") == true } else { return false } }
        #expect(diagnosed)
    }

    @Test func staleRememberedProtocolRecoversInSameSession() async {
        let current = Box("")
        let transport = MockTransport { cmd in
            if cmd.hasPrefix("ATSP") { current.value = cmd }
            if cmd == "0100" {
                return current.value == "ATSP0" ? MockTransport.reply(Self.realBitmap) : MockTransport.reply("NO DATA")
            }
            return Self.carReply(cmd, atdpn: "A6")
        }
        let time = ManualTimeSource()
        let session = OBDSession(transport: transport, settings: SessionSettings(rememberedProtocol: .kwpFast), time: time)
        let events = Box<[SessionEvent]>([])
        let collector = collect(session, into: events)
        await session.start()
        let ok = await waitUntil(time, transport) { Self.hasSample(events.value, .rpm, value: 1726) }
        let sent = transport.sent
        await session.stop()
        collector.cancel()
        #expect(ok)
        #expect(sent.filter { $0 == "ATZ" }.count == 2)   // one restart inside the same negotiation, no reconnect
        #expect(transport.openCount == 1)
        if let a = sent.firstIndex(of: "ATSP5"), let b = sent.firstIndex(of: "ATSP0") { #expect(a < b) } else {
            Issue.record("expected ATSP5 then ATSP0: \(sent)")
        }
        #expect(events.value.contains { if case .protocolLearned(.can11_500) = $0 { return true } else { return false } })
    }

    @Test func directProbeWorksWhenEveryBitmapIsZero() async {
        let transport = MockTransport { cmd in
            if cmd == "0100" { return MockTransport.reply(Self.zeroBitmap) }
            return Self.carReply(cmd, atdpn: "3")
        }
        let time = ManualTimeSource()
        let session = OBDSession(transport: transport, settings: SessionSettings(), time: time)
        let events = Box<[SessionEvent]>([])
        let collector = collect(session, into: events)
        await session.start()
        let ok = await waitUntil(time, transport) {
            Self.hasSample(events.value, .rpm, value: 1726) && Self.hasSample(events.value, .speed, value: 50)
        }
        let sent = transport.sent
        await session.stop()
        collector.cancel()
        #expect(ok)
        #expect(sent.contains("010C") && sent.contains("010D"))
        #expect(transport.openCount == 1)
        // Direct-probe results are never remembered as a learned protocol.
        #expect(!events.value.contains { if case .protocolLearned = $0 { return true } else { return false } })
    }
}
