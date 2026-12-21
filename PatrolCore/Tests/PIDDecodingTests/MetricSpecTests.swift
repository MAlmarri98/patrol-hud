import Testing
import Foundation
@testable import PIDDecoding

@Suite("Standard PID formulas")
struct MetricSpecTests {
    private func decode(_ id: MetricID, _ bytes: [UInt8]) -> Double? {
        StandardPIDs.spec(id).decode(bytes)
    }

    @Test func rpm() {
        #expect(decode(.rpm, [0x00, 0x00]) == 0)
        #expect(decode(.rpm, [0x1A, 0xF8]) == 1726)      // (256*26+248)/4
        #expect(decode(.rpm, [0x0B, 0xB8]) == 750)
        #expect(decode(.rpm, [0xFF, 0xFF]) == 16383.75)
        #expect(decode(.rpm, [0x00, 0x01]) == 0.25)
    }

    @Test func coolant() {
        #expect(decode(.coolant, [0x00]) == -40)
        #expect(decode(.coolant, [0x28]) == 0)
        #expect(decode(.coolant, [0x69]) == 65)
        #expect(decode(.coolant, [0xFF]) == 215)
    }

    @Test func speed() {
        #expect(decode(.speed, [0x00]) == 0)
        #expect(decode(.speed, [0x50]) == 80)
        #expect(decode(.speed, [0xFF]) == 255)
    }

    @Test func voltage() {
        #expect(decode(.voltage, [0x00, 0x00]) == 0)
        #expect(decode(.voltage, [0x38, 0x40]) == 14.4)   // 14400 mV
        #expect(decode(.voltage, [0x31, 0x38]) == 12.6)
        #expect(decode(.voltage, [0xFF, 0xFF]) == 65.535)
    }

    @Test func loadAndThrottle() {
        for id in [MetricID.load, .throttle] {
            #expect(decode(id, [0x00]) == 0)
            #expect(decode(id, [0xFF]) == 100)
            let half = decode(id, [0x80])
            #expect(half != nil && abs(half! - 50.196) < 0.001)
        }
    }

    @Test func intakeTemp() {
        #expect(decode(.intakeTemp, [0x00]) == -40)
        #expect(decode(.intakeTemp, [0x3C]) == 20)
    }

    @Test func maf() {
        #expect(decode(.maf, [0x00, 0x00]) == 0)
        #expect(decode(.maf, [0x01, 0xF4]) == 5)          // 500/100
        #expect(decode(.maf, [0xFF, 0xFF]) == 655.35)
    }

    @Test func timing() {
        #expect(decode(.timing, [0x00]) == -64)
        #expect(decode(.timing, [0x80]) == 0)
        #expect(decode(.timing, [0xA0]) == 16)
        #expect(decode(.timing, [0xFF]) == 63.5)
    }

    @Test func fuelTrims() {
        for id in [MetricID.stft1, .ltft1] {
            #expect(decode(id, [0x80]) == 0)
            #expect(decode(id, [0x00]) == -100)
            #expect(decode(id, [0xFF]) == 99.21875)
            #expect(decode(id, [0x90]) == 12.5)
        }
    }

    @Test func tooFewBytesIsNil() {
        #expect(decode(.rpm, []) == nil)
        #expect(decode(.rpm, [0x1A]) == nil)
        #expect(decode(.voltage, [0x38]) == nil)
        #expect(decode(.maf, [0x01]) == nil)
        #expect(decode(.speed, []) == nil)
    }

    @Test func extraTrailingBytesIgnored() {
        #expect(decode(.speed, [0x50, 0xAA, 0xBB]) == 80)
        #expect(decode(.rpm, [0x1A, 0xF8, 0x00, 0x00]) == 1726)
    }

    @Test func catalogueIsComplete() {
        #expect(StandardPIDs.all.count == MetricID.allCases.count)
        for id in MetricID.allCases {
            #expect(StandardPIDs.all.filter { $0.id == id }.count == 1)
        }
        // PID codes are unique and match the spec.
        let codes = StandardPIDs.all.map(\.pid.code)
        #expect(Set(codes).count == codes.count)
        #expect(StandardPIDs.spec(.rpm).pid.command == "010C")
        #expect(StandardPIDs.spec(.coolant).pid.command == "0105")
        #expect(StandardPIDs.spec(.speed).pid.command == "010D")
        #expect(StandardPIDs.spec(.voltage).pid.command == "0142")
        #expect(StandardPIDs.spec(.load).pid.command == "0104")
        #expect(StandardPIDs.spec(.intakeTemp).pid.command == "010F")
        #expect(StandardPIDs.spec(.throttle).pid.command == "0111")
        #expect(StandardPIDs.spec(.maf).pid.command == "0110")
        #expect(StandardPIDs.spec(.timing).pid.command == "010E")
        #expect(StandardPIDs.spec(.stft1).pid.command == "0106")
        #expect(StandardPIDs.spec(.ltft1).pid.command == "0107")
    }

    @Test func lookupByCode() {
        #expect(StandardPIDs.spec(forCode: 0x0C)?.id == .rpm)
        #expect(StandardPIDs.spec(forCode: 0x42)?.id == .voltage)
        #expect(StandardPIDs.spec(forCode: 0x99) == nil)
    }

    @Test func pollClasses() {
        #expect(StandardPIDs.spec(.rpm).pollClass == .fast)
        #expect(StandardPIDs.spec(.speed).pollClass == .medium)
        #expect(StandardPIDs.spec(.coolant).pollClass == .slow)
        #expect(StandardPIDs.spec(.voltage).pollClass == .slow)
    }
}

@Suite("Supported PID bitmaps")
struct SupportedPIDsTests {
    @Test func mergeBase00() {
        var s = SupportedPIDs()
        #expect(s.isEmpty)
        // BE 1F A8 13 -> PIDs 01,03,04,05,06,07,0C,0D,0E,0F,10,11,13,15,1C,1F... plus 0x20 flag
        s.merge(base: 0x00, bitmap: [0xBE, 0x1F, 0xA8, 0x13])
        #expect(s.supports(0x01))
        #expect(!s.supports(0x02))
        #expect(s.supports(0x04))
        #expect(s.supports(0x05))
        #expect(s.supports(0x0C))
        #expect(s.supports(0x0D))
        #expect(s.supports(0x11))
        #expect(!s.supports(0x12))
        #expect(s.supports(0x13))
        #expect(s.supports(0x20))   // last bit = next bitmap supported
        #expect(!s.isEmpty)
    }

    @Test func mergeBase20And40() {
        var s = SupportedPIDs()
        s.merge(base: 0x20, bitmap: [0x80, 0x00, 0x00, 0x01])
        #expect(s.supports(0x21))
        #expect(s.supports(0x40))
        #expect(!s.supports(0x22))
        s.merge(base: 0x40, bitmap: [0x00, 0x00, 0x00, 0x00])
        #expect(!s.supports(0x41))
    }

    @Test func shouldQuery() {
        var s = SupportedPIDs()
        s.merge(base: 0x00, bitmap: [0x00, 0x00, 0x00, 0x01])
        #expect(s.shouldQuery(nextBase: 0x20))
        #expect(!s.shouldQuery(nextBase: 0x40))
    }

    @Test func shortBitmapIgnored() {
        var s = SupportedPIDs()
        s.merge(base: 0x00, bitmap: [0xFF, 0xFF])
        #expect(s.isEmpty)
    }

    @Test func badBaseIgnored() {
        var s = SupportedPIDs()
        s.merge(base: 0x05, bitmap: [0xFF, 0xFF, 0xFF, 0xFF])
        #expect(s.isEmpty)
    }

    @Test func allCodesSorted() {
        var s = SupportedPIDs()
        s.merge(base: 0x00, bitmap: [0x08, 0x00, 0x00, 0x00])  // PID 05 only
        s.merge(base: 0x20, bitmap: [0x40, 0x00, 0x00, 0x00])  // PID 22
        #expect(s.allCodes == [0x05, 0x22])
    }

    @Test func codableRoundTrip() throws {
        var s = SupportedPIDs()
        s.merge(base: 0x00, bitmap: [0xBE, 0x1F, 0xA8, 0x13])
        let data = try JSONEncoder().encode(s)
        let back = try JSONDecoder().decode(SupportedPIDs.self, from: data)
        #expect(back == s)
    }
}

@Suite("DTC decoding")
struct DTCTests {
    @Test func letters() {
        #expect(DTC.decode(0x01, 0x33, kind: .stored)?.code == "P0133")
        #expect(DTC.decode(0x41, 0x23, kind: .stored)?.code == "C0123")
        #expect(DTC.decode(0x81, 0x23, kind: .stored)?.code == "B0123")
        #expect(DTC.decode(0xC1, 0x23, kind: .stored)?.code == "U0123")
        #expect(DTC.decode(0x34, 0x56, kind: .pending)?.code == "P3456")
        #expect(DTC.decode(0x0A, 0xBC, kind: .stored)?.code == "P0ABC")
        #expect(DTC.decode(0x01, 0x05, kind: .stored)?.code == "P0105")
    }

    @Test func zeroPairIsNil() {
        #expect(DTC.decode(0, 0, kind: .stored) == nil)
    }

    @Test func kindPreserved() {
        #expect(DTC.decode(0x01, 0x33, kind: .pending)?.kind == .pending)
    }

    @Test func canResponseWithCount() {
        let dtcs = DTC.decodeResponse([0x43, 0x02, 0x01, 0x33, 0x04, 0x20], kind: .stored)
        #expect(dtcs.map(\.code) == ["P0133", "P0420"])
    }

    @Test func nonCANResponsePadded() {
        let dtcs = DTC.decodeResponse([0x43, 0x01, 0x33, 0x04, 0x20, 0x00, 0x00], kind: .stored)
        #expect(dtcs.map(\.code) == ["P0133", "P0420"])
    }

    @Test func noCodesCAN() {
        #expect(DTC.decodeResponse([0x43, 0x00], kind: .stored).isEmpty)
    }

    @Test func noCodesNonCAN() {
        #expect(DTC.decodeResponse([0x43, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00], kind: .stored).isEmpty)
    }

    @Test func tooShort() {
        #expect(DTC.decodeResponse([], kind: .stored).isEmpty)
        #expect(DTC.decodeResponse([0x43], kind: .stored).isEmpty)
    }

    @Test func duplicatesRemoved() {
        let dtcs = DTC.decodeResponse([0x47, 0x02, 0x01, 0x33, 0x01, 0x33], kind: .pending)
        #expect(dtcs.map(\.code) == ["P0133"])
    }

    @Test func multipleEcusDeduped() {
        let a: [UInt8] = [0x43, 0x01, 0x01, 0x33]
        let b: [UInt8] = [0x43, 0x02, 0x01, 0x33, 0xC1, 0x00]
        let dtcs = DTC.decodeResponses([a, b], kind: .stored)
        #expect(dtcs.map(\.code) == ["P0133", "U0100"])
    }
}

@Suite struct ExtraStandardPIDTests {
    @Test func oilBoostBaro() {
        #expect(StandardPIDs.spec(.oilTemp).decode([0x82]) == 90)
        #expect(StandardPIDs.spec(.boost).decode([150]) == 150)
        #expect(StandardPIDs.spec(.baro).decode([101]) == 101)
        #expect(StandardPIDs.spec(.oilTemp).pid.code == 0x5C)
        #expect(StandardPIDs.spec(.boost).pid.code == 0x0B)
        #expect(StandardPIDs.spec(.baro).pid.code == 0x33)
    }
}
