import Testing
import Foundation
@testable import ELM327

@Suite struct ConsultProbeTests {
    @Test func scriptCommandsAllPassSafetyFilter() {
        let all = ProbeScript.fullSequence()
        #expect(all.count == ProbeScript.totalSteps)
        for c in all {
            let r = ProbeSafety.validate(c)
            #expect({ if case .success = r { true } else { false } }(), "rejected: \(c)")
        }
    }

    @Test func scriptStructure() {
        // init 8 + baseline 5 + default 12 + 4 targets x 2 forms x (1+6) + 3 IIA x (2+5) + restore 1
        #expect(ProbeScript.totalSteps == 8 + 5 + 12 + 56 + 21 + 1)
        let all = ProbeScript.fullSequence()
        #expect(Array(all.prefix(8)) == ["ATZ", "ATE0", "ATL0", "ATS1", "ATH1", "ATAL", "ATSTFF", "ATSP3"])
        #expect(Array(all[8..<13]) == ["0100", "ATDPN", "0900", "0902", "03"])
        #expect(all.last == "ATIIA33")
        #expect(!all.contains("ATSP5") && !all.contains("ATSP4") && !all.contains("ATFI"))
        let header = ProbeSafety.validate(ProbeScript.headerCommand(form: "68", target: "10"))
        #expect(header == .success("ATSH6810F1"))
        let blocks = ProbeScript.blocks()
        #expect(blocks[1].steps[0].timeout == 8)   // first request after ATSP3
        #expect(blocks[2].steps[0].timeout == 3)
        #expect(blocks.filter(\.stopOnNoData).count == 8)
        #expect(blocks.contains { $0.title == "5-baud init address 12" && $0.steps[1].command == "ATPC" })
        #expect(blocks[2].steps[0].isConsultRequest)
        #expect(!blocks[1].steps[0].isConsultRequest)
    }

    @Test func blockTrackerRules() {
        var t = ProbeBlockTracker(stopOnNoData: true)
        let t1 = t.record(raw: "NO DATA")
        let t2 = t.record(raw: nil)
        #expect(!t1)
        #expect(t2)
        var u = ProbeBlockTracker(stopOnNoData: false)
        let u1 = u.record(raw: "NO DATA")
        let u2 = u.record(raw: "NO DATA")
        let u3 = u.record(raw: "BUS INIT: ...ERROR")
        let u4 = u.record(raw: "BUS INIT: ...ERROR")
        #expect(!u1 && !u2 && !u3)
        #expect(u4)
        var v = ProbeBlockTracker(stopOnNoData: true)
        let v1 = v.record(raw: "NO DATA")
        let v2 = v.record(raw: "61 01 00")
        let v3 = v.record(raw: "NO DATA")
        #expect(!v1 && !v2 && !v3)
    }

    @Test func safetyRejectsWriteServices() {
        for hex in ["04", "14", "2E 01", "2F 01", "30 01", "31 01", "3B 01", "27 01", "11 01", "10 02", "10 03", "10"] {
            let r = ProbeSafety.validate(hex)
            #expect({ if case .failure = r { true } else { false } }(), "should reject \(hex)")
        }
        for hex in ["01 00", "03", "09 00", "09 02", "1A 80", "21 01", "22 12 01", "3E 01"] {
            let r = ProbeSafety.validate(hex)
            #expect({ if case .success = r { true } else { false } }(), "should allow \(hex)")
        }
        #expect(ProbeSafety.validate("2E01") == .failure(.forbiddenService(0x2E)))
        #expect(ProbeSafety.validate("1085") == .success("1085"))
        #expect(ProbeSafety.validate("1002") == .failure(.forbiddenSubFunction(0x02)))
        #expect(ProbeSafety.validate("8101") == .failure(.malformed))
        #expect(ProbeSafety.validate("") == .failure(.malformed))
        #expect(ProbeSafety.validate("2") == .failure(.malformed))
    }

    @Test func safetyATAllowlist() {
        for ok in ["ATZ", "atz", "ATE0", "ATL0", "ATS1", "ATH1", "ATAL", "ATST FF", "ATSTFF", "ATSP3", "ATSP5",
                   "ATFI", "ATSH 68 10 F1", "ATSH C1 12 F1", "ATDPN", "ATI", "ATIIA 10", "ATIIA33", "ATPC"] {
            let r = ProbeSafety.validate(ok)
            #expect({ if case .success = r { true } else { false } }(), "should allow \(ok)")
        }
        for bad in ["ATPP 0C SV 00", "ATBRD 23", "ATMA", "ATWM 1234", "ATRV", "ATIIA 1", "ATIIA 123", "ATIIAZZ",
                    "ATSH12", "ATSP", "ATWS", "ATD", "ATPCX"] {
            let r = ProbeSafety.validate(bad)
            #expect({ if case .failure = r { true } else { false } }(), "should reject \(bad)")
        }
    }

    @Test func positiveDetectionObdServices() {
        #expect(ProbeReply.classify(request: "0100", raw: "41 00 00 00 00 00") == .positive)
        #expect(ProbeReply.classify(request: "0100", raw: "48 6B 33 41 00 00 00 00 00 AA") == .positive)
        #expect(ProbeReply.classify(request: "03", raw: "48 6B 33 43 00 00 AA") == .positive)
        #expect(ProbeReply.classify(request: "09 02", raw: "49 02 01 41 42") == .positive)
        #expect(ProbeReply.classify(request: "21 01", raw: "48 6B 33 41 00 00") == .other)
    }

    @Test func positiveDetectionWithHeaders() {
        #expect(ProbeReply.classify(request: "1A 80", raw: "83 F1 10 5A 80 01 6B") == .positive)
        #expect(ProbeReply.classify(request: "81", raw: "83 F1 10 C1 E9 8F 3B") == .positive)
        #expect(ProbeReply.classify(request: "21 01", raw: "SEARCHING...\n84 F1 10 61 01 00 00 AA") == .positive)
        #expect(ProbeReply.classify(request: "3E 01", raw: "82 F1 10 7E 01 00") == .positive)
        #expect(ProbeReply.classify(request: "22 12 01", raw: "61 01 00") == .other)
    }

    @Test func positiveDetectionWithoutHeadersAndLongFormat() {
        #expect(ProbeReply.classify(request: "21 01", raw: "61 01 AA BB") == .positive)
        #expect(ProbeReply.classify(request: "10 81", raw: "50 81") == .positive)
        #expect(ProbeReply.classify(request: "10 C0", raw: "80 F1 10 05 50 C0 01 02 03 00") == .positive)
    }

    @Test func negativeAndNoReply() {
        #expect(ProbeReply.classify(request: "21 01", raw: "83 F1 10 7F 21 12 00") == .negative(code: 0x12))
        #expect(ProbeReply.classify(request: "21 01", raw: "NO DATA") == .noReply)
        #expect(ProbeReply.classify(request: "81", raw: "BUS INIT: ERROR") == .noReply)
        #expect(ProbeReply.classify(request: "81", raw: "?") == .noReply)
        #expect(ProbeReply.classify(request: "81", raw: "") == .noReply)
        #expect(ProbeReply.classify(request: "81", raw: "BUS INIT: ...OK") == .other)
    }

    @Test func logFormatting() {
        let entries = [ProbeLogEntry(kind: .tx, offset: 0.5, text: "ATZ"),
                       ProbeLogEntry(kind: .rx, offset: 1.25, text: "ELM327 v2.3"),
                       ProbeLogEntry(kind: .note, offset: 2, text: "skip")]
        #expect(ProbeLogFormatter.line(entries[0]) == "[+   0.500s] > ATZ")
        let text = ProbeLogFormatter.format(entries: entries, startedAt: Date(timeIntervalSince1970: 0),
                                            totalSeconds: 12.34, outcome: "no positive reply")
        #expect(text.contains("Outcome: no positive reply"))
        #expect(text.contains("Total time: 12.3 s"))
        #expect(text.contains("< ELM327 v2.3"))
        #expect(text.contains("# skip"))
    }
}
