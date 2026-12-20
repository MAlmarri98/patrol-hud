// SerialCharacteristicSelectorTests.swift (WP6).
import Testing
@testable import PatrolHUD

struct SerialCharacteristicSelectorTests {
    typealias C = CharacteristicInfo

    private func c(_ s: String, _ u: String, _ p: Set<C.Prop>) -> C { C(service: s, uuid: u, properties: p) }

    @Test func emptyInputYieldsNoCandidates() {
        #expect(SerialCharacteristicSelector.rank([]).isEmpty)
    }

    @Test func singleNotifyWriteCharacteristic() {
        let ffe1 = c("FFE0", "FFE1", [.notify, .writeWithoutResponse])
        let r = SerialCharacteristicSelector.rank([ffe1])
        #expect(r.count == 1)
        #expect(r[0].write == ffe1)
        #expect(r[0].notify == ffe1)
    }

    @Test func notifyWritePairInOneService() {
        let n = c("FFF0", "FFF1", [.notify])
        let w = c("FFF0", "FFF2", [.write, .writeWithoutResponse])
        let r = SerialCharacteristicSelector.rank([n, w])
        #expect(r.count == 1)
        #expect(r[0].notify == n)
        #expect(r[0].write == w)
    }

    @Test func sigServicesAreSkipped() {
        let sig = [
            c("1800", "2A00", [.read, .write, .notify]),
            c("180A", "2A29", [.read]),
            c("180F", "2A19", [.read, .notify]),
            c("0000180A-0000-1000-8000-00805F9B34FB", "2A24", [.read, .notify, .write]),
        ]
        #expect(SerialCharacteristicSelector.rank(sig).isEmpty)
    }

    @Test func singleBeatsPairAndKnownServiceBeatsUnknown() {
        let unknownSingle = c("AAAA", "AAA1", [.notify, .write])
        let pairN = c("FFF0", "FFF1", [.notify])
        let pairW = c("FFF0", "FFF2", [.writeWithoutResponse])
        let knownSingle = c("FFE0", "FFE1", [.notify, .writeWithoutResponse])
        let r = SerialCharacteristicSelector.rank([pairN, pairW, unknownSingle, knownSingle])
        #expect(r.count == 3)
        #expect(r[0].notify == knownSingle)
        #expect(r[1].notify == unknownSingle)
        #expect(r[2].notify == pairN && r[2].write == pairW)
    }

    @Test func fullLengthUUIDIsNormalised() {
        #expect(SerialCharacteristicSelector.normalized("0000ffe0-0000-1000-8000-00805f9b34fb") == "FFE0")
        #expect(SerialCharacteristicSelector.normalized("ffe0") == "FFE0")
        let custom = "E7810A71-73AE-499D-8C15-FAA9AEF0C3F2"
        #expect(SerialCharacteristicSelector.normalized(custom.lowercased()) == custom)
    }

    @Test func readOnlyAndWriteOnlyServicesYieldNothing() {
        #expect(SerialCharacteristicSelector.rank([c("FFF0", "FFF1", [.read])]).isEmpty)
        #expect(SerialCharacteristicSelector.rank([c("FFF0", "FFF2", [.write])]).isEmpty)
    }

    @Test func unknownServiceIsStillUsed() {
        let n = c("12345678-0000-0000-0000-000000000001", "AA", [.indicate])
        let w = c("12345678-0000-0000-0000-000000000001", "BB", [.write])
        #expect(SerialCharacteristicSelector.rank([n, w]).count == 1)
    }
}
