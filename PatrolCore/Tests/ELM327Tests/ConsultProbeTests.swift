import Testing
import Foundation
@testable import ELM327

@Suite struct ConsultProbeTests {
    @Test func scriptCommandsAllPassSafetyFilter() {
        let all = ProbeScript.fullSequence()
        #expect(all.count > 100)
        for c in all {
            let r = ProbeSafety.validate(c)
            #expect({ if case .success = r { true } else { false } }(), "rejected: \(c)")
        }
    }

    @Test func scriptStructure() {
        #expect(ProbeScript.protocols == [5, 4])
        #expect(ProbeScript.addresses == ["10", "11", "12", "15", "01", "18", "1A", "28"])
        #expect(ProbeScript.requests.count == 16)
        #expect(ProbeScript.requests.first == "81")
        #expect(ProbeScript.requests.last == "3E 01")
        #expect(ProbeScript.initCommands == ["ATZ", "ATE0", "ATL0", "ATS1", "ATH1", "ATAL", "ATSTFF"])
        let header = ProbeSafety.validate(ProbeScript.headerCommand(form: "81", address: "10"))
        #expect(header == .success("ATSH8110F1"))
    }

    @Test func safetyRejectsWriteServices() {
        for hex in ["04", "14", "2E 01", "2F 01", "30 01", "31 01", "3B 01", "27 01", "11 01", "10 02", "10 03", "10"] {
            let r = ProbeSafety.validate(hex)
            #expect({ if case .failure = r { true } else { false } }(), "should reject \(hex)")
        }
        #expect(ProbeSafety.validate("2E01") == .failure(.forbiddenService(0x2E)))
        #expect(ProbeSafety.validate("1085") == .success("1085"))
        #expect(ProbeSafety.validate("1002") == .failure(.forbiddenSubFunction(0x02)))
        #expect(ProbeSafety.validate("8101") == .failure(.malformed))
        #expect(ProbeSafety.validate("") == .failure(.malformed))
        #expect(ProbeSafety.validate("2") == .failure(.malformed))
    }

    @Test func safetyATAllowlist() {
        for ok in ["ATZ", "atz", "ATE0", "ATL0", "ATS1", "ATH1", "ATAL", "ATST FF", "ATSP5", "ATSP4", "ATFI", "ATSH 81 10 F1", "ATDPN", "ATI"] {
            let r = ProbeSafety.validate(ok)
            #expect({ if case .success = r { true } else { false } }(), "should allow \(ok)")
        }
        for bad in ["ATPP 0C SV 00", "ATBRD 23", "ATMA", "ATWM 1234", "ATRV", "ATIIA 10", "ATSH12", "ATSP", "ATWS", "ATD"] {
            let r = ProbeSafety.validate(bad)
            #expect({ if case .failure = r { true } else { false } }(), "should reject \(bad)")
        }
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
