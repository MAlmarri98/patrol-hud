import Foundation
import Testing
import PIDDecoding
@testable import ELM327

/// Page 2 graph reads on the Patrol: counted over 60 s of a manual clock that each request moves by 0.1 s.
@Suite struct ConsultBackgroundPollTests {
    private final class ManualTime: TimeSource, @unchecked Sendable {
        private let lock = NSLock()
        private var date = Date(timeIntervalSince1970: 1_800_000_000)
        private var log: [(Date, String)] = []
        func now() -> Date { lock.withLock { date } }
        func sleep(for duration: Duration) async throws { try await Task.sleep(for: duration) }
        func request(_ cmd: String) { lock.withLock { log.append((date, cmd)); date += 0.1 } }
        var requests: [(Date, String)] { lock.withLock { log } }
    }

    private static let fast: [UInt16] = [0x1201, 0x1102]
    private static let slow: [UInt16] = [0x1101, 0x1103]

    private func transport(_ time: ManualTime, rejecting: Set<String> = [], silent: Set<String> = []) -> MockTransport {
        let starts = Box(0)
        return MockTransport { cmd in
            if cmd == "ATZ" { return MockTransport.reply("ELM327 v2.3") }
            if cmd.hasPrefix("AT") { return MockTransport.reply("OK") }
            if cmd == ConsultIISession.startRequest, starts.value == 0 {
                starts.value = 1
                return MockTransport.reply("BUS INIT: OK\r85FC10621201006A70")
            }
            time.request(cmd)
            if rejecting.contains(cmd) { return MockTransport.reply("83FC107F221242") }
            if silent.contains(cmd) { return MockTransport.reply("NO DATA") }
            return MockTransport.reply(ConsultIISessionTests.genericReply(cmd))
        }
    }

    private func waitFor(seconds: Double = 30, _ cond: @Sendable () async -> Bool) async -> Bool {
        let end = ContinuousClock.now + .seconds(seconds)
        while ContinuousClock.now < end {
            if await cond() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return false
    }

    /// Requests sent in 60 s after the background list was set.
    private func minute(background: [UInt16], resend: Bool = false) async -> [String] {
        let time = ManualTime()
        let session = ConsultIISession(transport: transport(time), time: time, requestTimeout: .seconds(2),
                                       fastIDs: Self.fast, slowIDs: Self.slow, onceIDs: [])
        await session.setPollIDs(fast: Self.fast, slow: Self.slow, background: background)
        await session.start()
        let start = time.now()
        let done = await waitFor {
            if resend { await session.setPollIDs(fast: Self.fast, slow: Self.slow, background: background) }
            return time.now().timeIntervalSince(start) >= 61
        }
        await session.stop()
        #expect(done)
        return time.requests.filter { $0.0.timeIntervalSince(start) < 60 }.map(\.1)
    }

    private static let twelve: [UInt16] = (0...11).map { 0x1210 + $0 }
    private func command(_ id: UInt16) -> String { String(format: "22%04X1", Int(id)) }

    @Test(arguments: [(1, 6), (3, 18), (12, 30)])
    func readsPerMinute(ids: Int, expected: Int) async {
        let list = Array(Self.twelve.prefix(ids))
        let names = Set(list.map(command))
        let sent = await minute(background: list)
        let reads = sent.filter(names.contains).count
        print("BACKGROUND \(ids) ids: \(reads) reads of \(sent.count) requests in 60 s")
        #expect(abs(reads - expected) <= 1)
        #expect(reads <= 30)
        // Never two in one cycle.
        #expect(!zip(sent, sent.dropFirst()).contains { names.contains($0) && names.contains($1) })
        // Every id gets its turn.
        #expect(Set(sent.filter(names.contains)) == names)
    }

    @Test func noGraphsMeansNoExtraRequests() async {
        let sent = await minute(background: [])
        print("BACKGROUND 0 ids: \(sent.count) requests in 60 s")
        #expect(Set(sent) == Set((Self.fast + Self.slow).map(command)))
    }

    @Test func sendingTheSameListAgainAddsNoReads() async {
        let sent = await minute(background: [0x1210], resend: true)
        #expect(abs(sent.filter { $0 == command(0x1210) }.count - 6) <= 1)
    }

    @Test func refusedIDs() async {
        let time = ManualTime()
        let session = ConsultIISession(
            transport: transport(time, rejecting: ["2212101"], silent: ["2212111"]), time: time,
            requestTimeout: .seconds(2), fastIDs: [0x1201], slowIDs: [0x1210, 0x1211, 0x1101], onceIDs: [])
        await session.start()
        let found = await waitFor { await session.refusedIDs() == [0x1210, 0x1211] }
        #expect(found)
        let rate = await waitFor { await session.requestRate() != nil }
        #expect(rate)
        await session.stop()
    }
}
