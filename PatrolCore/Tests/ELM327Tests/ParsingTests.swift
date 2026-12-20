import Testing
import Foundation
import PIDDecoding
@testable import ELM327

@Suite("ResponseAccumulator")
struct ResponseAccumulatorTests {
    @Test func singleResponse() {
        var a = ResponseAccumulator()
        let out = a.append(Array("41 0C 1A F8\r\r>".utf8))
        #expect(out.count == 1)
        #expect(out[0].contains("41 0C 1A F8"))
    }

    @Test func splitAcrossChunks() {
        var a = ResponseAccumulator()
        #expect(a.append(Array("41 0C ".utf8)).isEmpty)
        #expect(a.hasPartial)
        #expect(a.append(Array("1A F8\r".utf8)).isEmpty)
        let out = a.append(Array("\r>".utf8))
        #expect(out.count == 1)
        #expect(out[0].contains("1A F8"))
        #expect(!a.hasPartial)
    }

    @Test func splitInsideByte() {
        var a = ResponseAccumulator()
        _ = a.append(Array("41 0C 1".utf8))
        let out = a.append(Array("A F8\r\r>".utf8))
        #expect(out.count == 1)
        #expect(out[0].contains("1A F8"))
    }

    @Test func twoResponsesInOneChunk() {
        var a = ResponseAccumulator()
        let out = a.append(Array("OK\r\r>OK\r\r>".utf8))
        #expect(out.count == 2)
    }

    @Test func nullBytesStripped() {
        var a = ResponseAccumulator()
        let out = a.append([0x4F, 0x00, 0x4B, 0x0D, 0x0D, 0x3E])
        #expect(out.count == 1)
        #expect(out[0].contains("OK"))
        #expect(!out[0].contains("\u{0}"))
    }

    @Test func resetDropsPartial() {
        var a = ResponseAccumulator()
        _ = a.append(Array("garb".utf8))
        a.reset()
        let out = a.append(Array("OK\r>".utf8))
        #expect(out.count == 1)
        #expect(!out[0].contains("garb"))
    }
}

@Suite("ResponseParser")
struct ResponseParserTests {
    @Test func rpmSpaced() {
        #expect(ResponseParser.parse("41 0C 1A F8\n", for: "010C") == .data([[0x41, 0x0C, 0x1A, 0xF8]]))
    }

    @Test func unspacedHex() {
        #expect(ResponseParser.parse("410C1AF8", for: "010C") == .data([[0x41, 0x0C, 0x1A, 0xF8]]))
    }

    @Test func echoStripped() {
        #expect(ResponseParser.parse("010C\n41 0C 1A F8", for: "010C") == .data([[0x41, 0x0C, 0x1A, 0xF8]]))
    }

    @Test func searchingStripped() {
        let raw = "SEARCHING...\n41 00 BE 1F A8 13"
        #expect(ResponseParser.parse(raw, for: "0100") == .data([[0x41, 0x00, 0xBE, 0x1F, 0xA8, 0x13]]))
    }

    @Test func busInitOKStripped() {
        let raw = "BUS INIT: OK\n41 00 BE 1F A8 13"
        #expect(ResponseParser.parse(raw, for: "0100") == .data([[0x41, 0x00, 0xBE, 0x1F, 0xA8, 0x13]]))
    }

    @Test func busInitError() {
        #expect(ResponseParser.parse("BUS INIT: ...ERROR", for: "0100") == .busInitError)
        #expect(ResponseParser.parse("BUS INIT: ERROR", for: "0100") == .busInitError)
    }

    @Test func noData() {
        #expect(ResponseParser.parse("NO DATA", for: "0142") == .noData)
    }

    @Test func unableToConnect() {
        #expect(ResponseParser.parse("SEARCHING...\nUNABLE TO CONNECT", for: "0100") == .unableToConnect)
    }

    @Test func stopped() {
        #expect(ResponseParser.parse("STOPPED", for: "010C") == .stopped)
    }

    @Test func otherAdapterConditions() {
        #expect(ResponseParser.parse("CAN ERROR", for: "010C") == .canError)
        #expect(ResponseParser.parse("BUFFER FULL", for: "010C") == .bufferFull)
        #expect(ResponseParser.parse("BUS BUSY", for: "010C") == .busBusy)
    }

    @Test func unknownCommand() {
        #expect(ResponseParser.parse("?", for: "ATXX") == .unknownCommand)
        #expect(ResponseParser.parse("?", for: "010C") == .unknownCommand)
    }

    @Test func atOK() {
        #expect(ResponseParser.parse("OK", for: "ATE0") == .ok)
        #expect(ResponseParser.parse("ATE0\nOK", for: "ATE0") == .ok)
    }

    @Test func atText() {
        #expect(ResponseParser.parse("ELM327 v1.5", for: "ATI") == .text("ELM327 v1.5"))
        #expect(ResponseParser.parse("12.6V", for: "ATRV") == .text("12.6V"))
        #expect(ResponseParser.parse("A6", for: "ATDPN") == .text("A6"))
    }

    @Test func multipleEcuLines() {
        let raw = "41 0C 1A F8\n41 0C 1B 00"
        #expect(ResponseParser.parse(raw, for: "010C") == .data([[0x41, 0x0C, 0x1A, 0xF8], [0x41, 0x0C, 0x1B, 0x00]]))
    }

    @Test func canMultiFrameVIN() {
        let raw = "013\n0: 49 02 01 57 41 55\n1: 5A 5A 5A 38 4B 39 41\n2: 31 32 33 34 35 36"
        let r = ResponseParser.parse(raw, for: "0902")
        guard case .data(let lines) = r else { Issue.record("expected data, got \(r)"); return }
        #expect(lines.count == 1)
        #expect(lines[0].starts(with: [0x49, 0x02, 0x01, 0x57]))
        #expect(lines[0].count == 19)
    }

    @Test func canMultiFrameDTCs() {
        let raw = "00A\n0: 43 04 01 33 04 20\n1: 01 05 C1 00"
        let r = ResponseParser.parse(raw, for: "03")
        guard case .data(let lines) = r else { Issue.record("expected data, got \(r)"); return }
        let dtcs = DTC.decodeResponses(lines, kind: .stored)
        #expect(dtcs.map(\.code) == ["P0133", "P0420", "P0105", "U0100"])
    }

    @Test func mode03Prefix() {
        #expect(ResponseParser.parse("43 00", for: "03") == .data([[0x43, 0x00]]))
        #expect(ResponseParser.parse("47 00", for: "07") == .data([[0x47, 0x00]]))
    }

    @Test func mismatchIsFlagged() {
        // A late answer to a previous request must not be accepted for 0105.
        #expect(ResponseParser.parse("41 0C 1A F8", for: "0105") == .error(ResponseParser.mismatchMessage))
    }

    @Test func negativeResponse() {
        let r = ResponseParser.parse("7F 22 11", for: "221234")
        guard case .error(let message) = r else { Issue.record("expected error"); return }
        #expect(message.contains("7F"))
        #expect(message != ResponseParser.mismatchMessage)
    }

    @Test func mode22UsesThreeByteId() {
        #expect(ResponseParser.parse("62 12 34 56", for: "221234") == .data([[0x62, 0x12, 0x34, 0x56]]))
        #expect(ResponseParser.parse("62 12 99 56", for: "221234") == .error(ResponseParser.mismatchMessage))
    }

    @Test func nonHexJunkIsError() {
        let r = ResponseParser.parse("GARBAGE!", for: "010C")
        guard case .error = r else { Issue.record("expected error"); return }
    }

    @Test func lowercaseAccepted() {
        #expect(ResponseParser.parse("41 0c 1a f8", for: "010C") == .data([[0x41, 0x0C, 0x1A, 0xF8]]))
    }
}

@Suite("OBDProtocol")
struct OBDProtocolTests {
    @Test func atdpnParsing() {
        #expect(OBDProtocol(atdpn: "A6") == .can11_500)
        #expect(OBDProtocol(atdpn: "6") == .can11_500)
        #expect(OBDProtocol(atdpn: " a3\r") == .iso9141)
        #expect(OBDProtocol(atdpn: "A5") == .kwpFast)
        #expect(OBDProtocol(atdpn: "4") == .kwpSlow)
        #expect(OBDProtocol(atdpn: "0") == .auto)
        #expect(OBDProtocol(atdpn: "") == nil)
        #expect(OBDProtocol(atdpn: "AUTO") == nil)
        #expect(OBDProtocol(atdpn: "ZZ") == nil)
        #expect(OBDProtocol(atdpn: "B") == nil)
    }

    @Test func classification() {
        for p in [OBDProtocol.iso9141, .kwpSlow, .kwpFast] {
            #expect(p.isKLine)
            #expect(!p.isCAN)
        }
        for p in [OBDProtocol.can11_500, .can29_500, .can11_250, .can29_250] {
            #expect(p.isCAN)
            #expect(!p.isKLine)
        }
        #expect(!OBDProtocol.j1850pwm.isCAN)
        #expect(!OBDProtocol.auto.isCAN)
    }

    @Test func timeouts() {
        #expect(OBDProtocol.iso9141.initTimeout >= .seconds(10))
        #expect(OBDProtocol.kwpSlow.initTimeout >= .seconds(10))
        #expect(OBDProtocol.can11_500.initTimeout < OBDProtocol.kwpSlow.initTimeout)
        #expect(OBDProtocol.kwpFast.requestTimeout > OBDProtocol.can11_500.requestTimeout)
    }

    @Test func headers() {
        #expect(OBDProtocol.auto.defaultHeader == nil)
        #expect(OBDProtocol.can11_500.defaultHeader == "7DF")
        #expect(OBDProtocol.iso9141.defaultHeader == "686AF1")
        #expect(OBDProtocol.kwpFast.defaultHeader == "C133F1")
    }

    @Test func codable() throws {
        let data = try JSONEncoder().encode(OBDProtocol.kwpFast)
        #expect(try JSONDecoder().decode(OBDProtocol.self, from: data) == .kwpFast)
    }
}
