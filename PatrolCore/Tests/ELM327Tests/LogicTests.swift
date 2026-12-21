import Testing
import Foundation
import PIDDecoding
@testable import ELM327

private let ok = Result<ELMResponse, ELMError>.success(.ok)
private let positive0100 = Result<ELMResponse, ELMError>.success(.data([[0x41, 0x00, 0xBE, 0x1F, 0xA8, 0x13]]))

private func command(_ step: NegotiationMachine.Step) -> String? {
    if case .send(let c, _) = step { return c }
    return nil
}

private func timeout(_ step: NegotiationMachine.Step) -> Duration? {
    if case .send(_, let t) = step { return t }
    return nil
}

/// Runs the machine against a scripted adapter. `answer` returns the result for each command sent.
private func run(remembered: OBDProtocol?, answer: (String) -> Result<ELMResponse, ELMError>)
    -> (final: NegotiationMachine.Step, sent: [String], timeouts: [Duration]) {
    var m = NegotiationMachine(remembered: remembered)
    var step = m.start()
    var sent: [String] = []
    var timeouts: [Duration] = []
    var guardCount = 0
    while case .send(let c, let t) = step, guardCount < 200 {
        guardCount += 1
        sent.append(c)
        timeouts.append(t)
        step = m.next(after: answer(c))
    }
    return (step, sent, timeouts)
}

@Suite("NegotiationMachine")
struct NegotiationMachineTests {
    @Test func initSequenceOrder() {
        var m = NegotiationMachine(remembered: nil)
        var step = m.start()
        #expect(command(step) == "ATZ")
        step = m.next(after: .success(.text("ELM327 v1.5")))
        #expect(command(step) == "ATE0")
        step = m.next(after: ok)
        #expect(command(step) == "ATL0")
        step = m.next(after: ok)
        #expect(command(step) == "ATS0")
        step = m.next(after: ok)
        #expect(command(step) == "ATH0")
        step = m.next(after: ok)
        #expect(command(step) == "ATSP0")
        step = m.next(after: ok)
        #expect(command(step) == "0100")
        step = m.next(after: positive0100)
        #expect(command(step) == "ATDPN")
        let last = m.next(after: .success(.text("A6")))
        #expect(last == .succeeded(.can11_500))
    }

    @Test func atdpnIsAlwaysAsked() {
        let r = run(remembered: nil) { c in
            switch c {
            case "ATZ": .success(.text("ELM327 v1.5"))
            case "0100": positive0100
            case "ATDPN": .success(.text("A3"))
            default: ok
            }
        }
        #expect(r.sent.last == "ATDPN")
        #expect(r.final == .succeeded(.iso9141))
    }

    @Test func atzTimeoutTolerated() {
        var m = NegotiationMachine(remembered: nil)
        _ = m.start()
        let step = m.next(after: .failure(.timeout))
        #expect(command(step) == "ATE0")
    }

    @Test func silentAdapterFailsAtATE0() {
        var m = NegotiationMachine(remembered: nil)
        _ = m.start()
        _ = m.next(after: .failure(.timeout))
        guard case .failed = m.next(after: .failure(.timeout)) else {
            Issue.record("expected failure")
            return
        }
    }

    @Test func linkLossFailsImmediately() {
        var m = NegotiationMachine(remembered: nil)
        _ = m.start()
        guard case .failed = m.next(after: .failure(.disconnected)) else {
            Issue.record("expected failure")
            return
        }
    }

    @Test func fallbackOrderIs3To9() {
        let r = run(remembered: nil) { c in
            switch c {
            case "ATZ": .success(.text("ELM327 v1.5"))
            case "0100": .success(.unableToConnect)
            default: ok
            }
        }
        let sp = r.sent.filter { $0.hasPrefix("ATSP") }
        #expect(sp == ["ATSP0", "ATSP3", "ATSP4", "ATSP5", "ATSP6", "ATSP7", "ATSP8", "ATSP9"])
        guard case .failed = r.final else { Issue.record("expected failure"); return }
    }

    @Test func fallbackFindsKLine() {
        let current = Box("")
        let r = run(remembered: nil) { c in
            if c.hasPrefix("ATSP") { current.value = c }
            switch c {
            case "ATZ": return .success(.text("ELM327 v1.5"))
            case "0100": return current.value == "ATSP5" ? positive0100 : .success(.busInitError)
            default: return ok
            }
        }
        #expect(r.final == .succeeded(.kwpFast))
        #expect(r.sent.filter { $0.hasPrefix("ATSP") } == ["ATSP0", "ATSP3", "ATSP4", "ATSP5"])
    }

    @Test func fallbackAfterTimeoutsOnKLine() {
        let current = Box("")
        let r = run(remembered: nil) { c in
            if c.hasPrefix("ATSP") { current.value = c }
            switch c {
            case "ATZ": return .success(.text("ELM327 v1.5"))
            case "0100":
                if current.value == "ATSP8" { return positive0100 }
                return .failure(.timeout)
            default: return ok
            }
        }
        #expect(r.final == .succeeded(.can11_250))
    }

    @Test func kLineProbesGetLongTimeout() {
        let r = run(remembered: nil) { c in
            switch c {
            case "ATZ": .success(.text("ELM327 v1.5"))
            case "0100": .success(.noData)
            default: ok
            }
        }
        var longProbes = 0
        for (i, c) in r.sent.enumerated() where c == "0100" && r.timeouts[i] >= .seconds(10) { longProbes += 1 }
        // auto + protocols 3, 4, 5 all need >= 10 s
        #expect(longProbes >= 4)
    }

    @Test func rememberedProtocolTriedFirst() {
        let r = run(remembered: .kwpFast) { c in
            switch c {
            case "ATZ": .success(.text("ELM327 v1.5"))
            case "0100": positive0100
            default: ok
            }
        }
        #expect(r.sent == ["ATZ", "ATE0", "ATL0", "ATS0", "ATH0", "ATSP5", "0100"])
        #expect(r.final == .succeeded(.kwpFast))
    }

    @Test func rememberedFailureFallsBackToAuto() {
        let current = Box("")
        let r = run(remembered: .kwpFast) { c in
            if c.hasPrefix("ATSP") { current.value = c }
            switch c {
            case "ATZ": return .success(.text("ELM327 v1.5"))
            case "0100": return current.value == "ATSP0" ? positive0100 : .success(.unableToConnect)
            case "ATDPN": return .success(.text("A6"))
            default: return ok
            }
        }
        #expect(r.sent.contains("ATSP5"))
        #expect(r.sent.contains("ATSP0"))
        #expect(r.final == .succeeded(.can11_500))
    }

    @Test func rememberedAutoIsIgnored() {
        var m = NegotiationMachine(remembered: .auto)
        _ = m.start()
        _ = m.next(after: .success(.text("v")))
        for _ in 0..<3 { _ = m.next(after: ok) }
        let step = m.next(after: ok)
        #expect(command(step) == "ATSP0")
    }

    @Test func atdpnGarbageDefaultsToAuto() {
        let r = run(remembered: nil) { c in
            switch c {
            case "ATZ": .success(.text("ELM327 v1.5"))
            case "0100": positive0100
            case "ATDPN": .success(.text("???"))
            default: ok
            }
        }
        #expect(r.final == .succeeded(.auto))
    }

    @Test func zeroBitmapOnProtocol3FallsThroughTo5() {
        let current = Box("")
        let zero = Result<ELMResponse, ELMError>.success(.data([[0x41, 0x00, 0x00, 0x00, 0x00, 0x00]]))
        var m = NegotiationMachine(remembered: nil)
        var step = m.start()
        var sent: [String] = []
        while case .send(let c, _) = step, sent.count < 200 {
            sent.append(c)
            if c.hasPrefix("ATSP") { current.value = c }
            let answer: Result<ELMResponse, ELMError>
            switch c {
            case "ATZ": answer = .success(.text("ELM327 v2.3"))
            case "0100":
                switch current.value {
                case "ATSP3": answer = zero
                case "ATSP5": answer = positive0100
                default: answer = .success(.noData)
                }
            default: answer = ok
            }
            step = m.next(after: answer)
        }
        #expect(step == .succeeded(.kwpFast))
        #expect(sent.filter { $0.hasPrefix("ATSP") } == ["ATSP0", "ATSP3", "ATSP4", "ATSP5"])
        #expect(m.emptyBitmapProtocols == [.iso9141])
    }

    @Test func zeroBitmapOnRememberedProtocolRestartsWithAuto() {
        let current = Box("")
        let zero = Result<ELMResponse, ELMError>.success(.data([[0x41, 0x00, 0x00, 0x00, 0x00, 0x00]]))
        let r = run(remembered: .iso9141) { c in
            if c.hasPrefix("ATSP") { current.value = c }
            switch c {
            case "ATZ": return .success(.text("ELM327 v2.3"))
            case "0100": return current.value == "ATSP0" ? positive0100 : zero
            case "ATDPN": return .success(.text("A6"))
            default: return ok
            }
        }
        #expect(r.sent.contains("ATSP3"))
        #expect(r.final == .succeeded(.can11_500))
    }

    @Test func allZeroBitmapsFailButReportCandidates() {
        let zero = Result<ELMResponse, ELMError>.success(.data([[0x41, 0x00, 0x00, 0x00, 0x00, 0x00]]))
        var m = NegotiationMachine(remembered: nil)
        var step = m.start()
        var n = 0
        while case .send(let c, _) = step, n < 200 {
            n += 1
            step = m.next(after: c == "0100" ? zero : (c == "ATZ" ? .success(.text("v")) : ok))
        }
        guard case .failed = step else { Issue.record("expected failure"); return }
        #expect(m.emptyBitmapProtocols.count == 7)
    }

    @Test func rejectedATSP0Fails() {
        let r = run(remembered: nil) { c in
            c == "ATZ" ? .success(.text("v")) : (c == "ATSP0" ? .success(.unknownCommand) : ok)
        }
        guard case .failed = r.final else { Issue.record("expected failure"); return }
    }
}

@Suite("PollScheduler")
struct PollSchedulerTests {
    private func items() -> [PollItem] {
        [
            PollItem(key: .standard(.rpm), command: "010C", pollClass: .fast),
            PollItem(key: .standard(.speed), command: "010D", pollClass: .medium),
            PollItem(key: .standard(.coolant), command: "0105", pollClass: .slow),
            PollItem(key: .standard(.voltage), command: "0142", pollClass: .slow),
            PollItem(key: .standard(.intakeTemp), command: "010F", pollClass: .verySlow),
        ]
    }

    /// Simulates 5 requests per second for `seconds`.
    private func simulate(_ scheduler: inout PollScheduler, seconds: Double, rate: Double = 5) -> [MetricKey: Int] {
        var counts: [MetricKey: Int] = [:]
        var now = Date(timeIntervalSince1970: 1_000_000)
        let dt = 1 / rate
        for _ in 0..<Int(seconds * rate) {
            guard let item = scheduler.next(now: now) else { break }
            counts[item.key, default: 0] += 1
            now = now.addingTimeInterval(dt)
            scheduler.didComplete(item, at: now)
        }
        return counts
    }

    @Test func emptyReturnsNil() {
        var s = PollScheduler(items: [])
        #expect(s.isEmpty)
        #expect(s.next(now: Date()) == nil)
    }

    @Test func rpmPolledMostThenSpeedThenSlow() {
        var s = PollScheduler(items: items())
        let c = simulate(&s, seconds: 60)
        let rpm = c[.standard(.rpm)] ?? 0
        let speed = c[.standard(.speed)] ?? 0
        let coolant = c[.standard(.coolant)] ?? 0
        let iat = c[.standard(.intakeTemp)] ?? 0
        #expect(rpm >= speed)
        #expect(speed > coolant)
        #expect(coolant > 0)
        #expect(iat > 0)
        #expect(coolant >= iat)
    }

    @Test func slowItemsAreNotStarved() {
        var s = PollScheduler(items: items())
        let c = simulate(&s, seconds: 30)
        for item in items() { #expect((c[item.key] ?? 0) > 0) }
        // Slow items run about every 3 s over 30 s.
        #expect((c[.standard(.voltage)] ?? 0) >= 5)
    }

    @Test func removedItemIsNeverReturned() {
        var s = PollScheduler(items: items())
        s.remove(.standard(.voltage))
        let c = simulate(&s, seconds: 20)
        #expect(c[.standard(.voltage)] == nil)
        #expect((c[.standard(.coolant)] ?? 0) > 0)
    }

    @Test func onlyOneFastItemStillWorks() {
        var s = PollScheduler(items: [PollItem(key: .standard(.rpm), command: "010C", pollClass: .fast)])
        let c = simulate(&s, seconds: 5)
        #expect(c[.standard(.rpm)] == 25)
    }

    @Test func onlySlowItemsStillReturnedWhenNotDue() {
        var s = PollScheduler(items: [PollItem(key: .standard(.coolant), command: "0105", pollClass: .slow)])
        let c = simulate(&s, seconds: 2)
        #expect((c[.standard(.coolant)] ?? 0) > 0)
    }
}

@Suite("SampleRateMeter")
struct SampleRateMeterTests {
    @Test func emptyIsZero() {
        let m = SampleRateMeter()
        #expect(m.rate(nil, now: Date()) == 0)
        #expect(m.rate(.standard(.rpm), now: Date()) == 0)
    }

    @Test func steadyRate() {
        var m = SampleRateMeter()
        let t0 = Date(timeIntervalSince1970: 1000)
        for i in 0..<100 {   // 10 Hz for 10 s
            m.record(.standard(.rpm), at: t0.addingTimeInterval(Double(i) * 0.1))
        }
        let now = t0.addingTimeInterval(9.9)
        let r = m.rate(.standard(.rpm), now: now)
        #expect(abs(r - 10) < 1)
    }

    @Test func perKeyAndTotal() {
        var m = SampleRateMeter()
        let t0 = Date(timeIntervalSince1970: 1000)
        for i in 0..<50 {   // 5 s, rpm every 0.1 s, speed every 0.5 s
            let t = t0.addingTimeInterval(Double(i) * 0.1)
            m.record(.standard(.rpm), at: t)
            if i % 5 == 0 { m.record(.standard(.speed), at: t) }
        }
        let now = t0.addingTimeInterval(4.9)
        let rpm = m.rate(.standard(.rpm), now: now)
        let speed = m.rate(.standard(.speed), now: now)
        let total = m.rate(nil, now: now)
        #expect(rpm > speed)
        #expect(abs(total - (rpm + speed)) < 0.5)
    }

    @Test func oldSamplesExpire() {
        var m = SampleRateMeter()
        let t0 = Date(timeIntervalSince1970: 1000)
        m.record(.standard(.rpm), at: t0)
        #expect(m.rate(.standard(.rpm), now: t0.addingTimeInterval(30)) == 0)
    }
}

@Suite("BackoffPolicy")
struct BackoffPolicyTests {
    @Test func doublesWithoutJitter() {
        var b = BackoffPolicy(base: .seconds(1), max: .seconds(60), jitter: 0)
        let seconds = (0..<5).map { _ in b.nextDelay().timeInterval }
        #expect(seconds == [1, 2, 4, 8, 16])
    }

    @Test func cappedAtMax() {
        var b = BackoffPolicy(base: .seconds(1), max: .seconds(10), jitter: 0.2)
        for _ in 0..<40 { #expect(b.nextDelay().timeInterval <= 10) }
    }

    @Test func jitterWithinBounds() {
        for _ in 0..<50 {
            var b = BackoffPolicy(base: .seconds(2), max: .seconds(60), jitter: 0.2)
            let d = b.nextDelay().timeInterval
            #expect(d >= 1.6 && d <= 2.4)
        }
    }

    @Test func resetRestarts() {
        var b = BackoffPolicy(base: .seconds(1), max: .seconds(60), jitter: 0)
        _ = b.nextDelay(); _ = b.nextDelay(); _ = b.nextDelay()
        b.reset()
        #expect(b.nextDelay().timeInterval == 1)
    }
}

@Suite("RawCommandPolicy")
struct RawCommandPolicyTests {
    private func accepted(_ s: String) -> RawCommand? {
        if case .success(let c) = RawCommandPolicy.validate(s) { return c }
        return nil
    }

    private func rejection(_ s: String) -> RawRejection? {
        if case .failure(let r) = RawCommandPolicy.validate(s) { return r }
        return nil
    }

    @Test func readServicesAllowed() {
        for s in ["0100", "010C", "03", "07", "0902", "0A", "2101", "221234", "0600", "0200"] {
            #expect(accepted(s) != nil, "\(s) should be allowed")
        }
    }

    @Test func normalisation() {
        #expect(accepted(" 01 0c ")?.text == "010C")
        #expect(accepted("atrv")?.text == "ATRV")
        #expect(accepted("atdpn")?.requiresReinit == false)
    }

    @Test func clearUsesDedicatedFlow() {
        #expect(rejection("04") == .clearUseDedicatedFlow)
    }

    @Test func writeServicesRejected() {
        for s in ["08", "10", "11", "14", "27", "2E", "2F", "31", "34", "35", "36", "37", "3B", "3D", "2E1234", "1002"] {
            guard let r = rejection(s), case .writeService = r else { Issue.record("\(s) was not rejected as write service"); continue }
        }
    }

    @Test func dangerousATRejected() {
        for s in ["ATPP 0C SV 55", "ATPPS", "ATBRD 23", "ATBRT 10", "ATMA", "ATMR 7E8", "ATMT 20", "ATWM 1234", "ATPB 01"] {
            guard let r = rejection(s), case .forbiddenAT = r else { Issue.record("\(s) not rejected"); continue }
        }
    }

    @Test func harmlessATAllowed() {
        for s in ["ATI", "ATRV", "ATDP", "ATDPN", "ATSP0", "ATSH 7E0", "ATAT1"] {
            #expect(accepted(s) != nil, "\(s) should be allowed")
        }
    }

    @Test func reinitFlag() {
        #expect(accepted("ATZ")?.requiresReinit == true)
        #expect(accepted("ATE1")?.requiresReinit == true)
        #expect(accepted("ATH1")?.requiresReinit == true)
        #expect(accepted("ATL1")?.requiresReinit == true)
        #expect(accepted("ATS1")?.requiresReinit == true)
        #expect(accepted("ATRV")?.requiresReinit == false)
    }

    @Test func malformed() {
        for s in ["", "   ", "AT", "XYZ", "0", "01 0G", "01010101010101010101"] {
            #expect(rejection(s) == .malformed, "\(s) should be malformed")
        }
    }
}

@Suite("ClearDTCGuard")
struct ClearDTCGuardTests {
    private let now = Date(timeIntervalSince1970: 5000)

    private func sample(_ v: Double, age: TimeInterval = 0.5, key: MetricKey = .standard(.rpm)) -> Sample {
        Sample(key: key, value: v, date: now.addingTimeInterval(-age))
    }

    /// nil means the guard allowed the clear.
    private func refusal(_ s: Sample?, confirmed: Bool) -> ClearDTCError? {
        if case .failure(let e) = ClearDTCGuard.check(lastRPM: s, confirmed: confirmed, now: now) { return e }
        return nil
    }

    @Test func engineOffAndConfirmedSucceeds() {
        #expect(refusal(sample(0), confirmed: true) == nil)
        #expect(refusal(sample(99), confirmed: true) == nil)
    }

    @Test func engineRunningRefused() {
        #expect(refusal(sample(800), confirmed: true) == .engineRunning)
        #expect(refusal(sample(100), confirmed: true) == .engineRunning)
    }

    @Test func noSampleIsUnknown() {
        #expect(refusal(nil, confirmed: true) == .engineStateUnknown)
    }

    @Test func staleSampleIsUnknown() {
        #expect(refusal(sample(0, age: 3), confirmed: true) == .engineStateUnknown)
    }

    @Test func wrongMetricIsUnknown() {
        #expect(refusal(sample(0, key: .standard(.speed)), confirmed: true) == .engineStateUnknown)
    }

    @Test func notConfirmedRefused() {
        #expect(refusal(sample(0), confirmed: false) == .notConfirmed)
    }

    @Test func runningCheckedBeforeConfirmation() {
        #expect(refusal(sample(900), confirmed: false) == .engineRunning)
    }

    @Test func preferredCAN500TriedFirstThenAutoFallback() {
        var settings = SessionSettings()
        settings.preferredProtocol = .can11_500
        let start = settings.initialProtocol(current: nil, rememberedForgotten: false)
        #expect(start == .can11_500)
        let current = Box("")
        let r = run(remembered: start) { c in
            if c.hasPrefix("ATSP") { current.value = c }
            switch c {
            case "ATZ": return .success(.text("ELM327 v1.5"))
            case "0100": return current.value == "ATSP0" ? positive0100 : .success(.unableToConnect)
            case "ATDPN": return .success(.text("A6"))
            default: return ok
            }
        }
        let sp = r.sent.filter { $0.hasPrefix("ATSP") }
        #expect(sp.first == "ATSP6")
        #expect(sp.contains("ATSP0"))
        guard case .succeeded = r.final else { Issue.record("expected success"); return }
    }

    @Test func initialProtocolPrecedence() {
        var s = SessionSettings()
        #expect(s.initialProtocol(current: nil, rememberedForgotten: false) == nil)
        s.preferredProtocol = .can11_500
        #expect(s.initialProtocol(current: nil, rememberedForgotten: false) == .can11_500)
        #expect(s.initialProtocol(current: nil, rememberedForgotten: true) == nil)
        s.rememberedProtocol = .kwpFast
        #expect(s.initialProtocol(current: nil, rememberedForgotten: false) == .kwpFast)
        #expect(s.initialProtocol(current: .can11_250, rememberedForgotten: false) == .can11_250)
        #expect(s.preferredProtocol == .can11_500)
    }
}
