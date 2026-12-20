// FormatterBandPeakTests.swift (WP3).
import Foundation
import Testing
import PIDDecoding
@testable import VehicleState

@Suite struct FormatterTests {
    private func fresh(_ v: Double) -> Reading { Reading(value: v, date: at(0), status: .fresh) }

    @Test func freshValueFormatting() {
        #expect(ReadingFormatter.string(fresh(750.4), decimals: 0) == "750")
        #expect(ReadingFormatter.string(fresh(14.123), decimals: 1) == "14.1")
        #expect(ReadingFormatter.string(fresh(14.15), decimals: 2) == "14.15")
        #expect(ReadingFormatter.string(fresh(-40), decimals: 0) == "-40")
    }

    @Test func nonFreshIsDashes() {
        for status in [Reading.Status.stale, .unsupported, .missing] {
            let r = Reading(value: 123, date: at(0), status: status)
            #expect(ReadingFormatter.string(r, decimals: 0) == "--")
        }
        #expect(ReadingFormatter.string(.missing, decimals: 1) == "--")
        #expect(ReadingFormatter.string(Reading(value: nil, date: nil, status: .fresh), decimals: 0) == "--")
    }

    @Test func nonFiniteIsDashes() {
        #expect(ReadingFormatter.string(fresh(.nan), decimals: 0) == "--")
        #expect(ReadingFormatter.string(fresh(.infinity), decimals: 0) == "--")
    }

    @Test func negativeZeroNeverShown() {
        #expect(ReadingFormatter.string(fresh(-0.0), decimals: 0) == "0")
        #expect(ReadingFormatter.string(fresh(-0.04), decimals: 1) == "0.0")
    }

    @Test func decimalsAreClamped() {
        #expect(ReadingFormatter.string(fresh(1.5), decimals: -3) == "2")
        #expect(ReadingFormatter.number(1, decimals: 99) == "1.000000")
    }
}

@Suite struct RPMBandTests {
    let p = EngineProfile.petrol48   // idleMax 1000, highMin 4000

    @Test func classification() {
        #expect(RPMBand.classify(0, profile: p) == .idle)
        #expect(RPMBand.classify(750, profile: p) == .idle)
        #expect(RPMBand.classify(1000, profile: p) == .idle)
        #expect(RPMBand.classify(1000.5, profile: p) == .cruise)
        #expect(RPMBand.classify(2500, profile: p) == .cruise)
        #expect(RPMBand.classify(3999, profile: p) == .cruise)
        #expect(RPMBand.classify(4000, profile: p) == .high)
        #expect(RPMBand.classify(6500, profile: p) == .high)
    }

    @Test func nilAndInvalidAreNil() {
        #expect(RPMBand.classify(nil, profile: p) == nil)
        #expect(RPMBand.classify(.nan, profile: p) == nil)
        #expect(RPMBand.classify(-5, profile: p) == nil)
    }

    @Test func dieselProfileUsesItsOwnLimits() {
        let d = EngineProfile.diesel30
        #expect(RPMBand.classify(950, profile: d) == .cruise)
        #expect(RPMBand.classify(3000, profile: d) == .high)
    }

    @Test func profilesAreSane() {
        for p in [EngineProfile.petrol48, .petrol45, .diesel30] {
            #expect(p.idleMaxRPM < p.highMinRPM)
            #expect(p.highMinRPM < p.redlineRPM)
            #expect(p.redlineRPM < p.gaugeMaxRPM)
        }
    }
}

@Suite struct PeakHoldTests {
    @Test func holdsPeakThenFollows() {
        var h = PeakHold(hold: .seconds(3))
        #expect(h.update(3000, at: at(0)) == 3000)
        #expect(h.update(2000, at: at(1)) == 3000)
        #expect(h.update(2500, at: at(2.9)) == 3000)
        #expect(h.update(2400, at: at(3.0)) == 2400)
        #expect(h.update(2300, at: at(3.5)) == 2400)
    }

    @Test func higherValueReplacesPeakAndRestartsHold() {
        var h = PeakHold(hold: .seconds(3))
        _ = h.update(3000, at: at(0))
        #expect(h.update(3500, at: at(2)) == 3500)
        #expect(h.update(3000, at: at(4.9)) == 3500)
        #expect(h.update(3000, at: at(5.1)) == 3000)
    }

    @Test func nilDropsThePeak() {
        var h = PeakHold()
        _ = h.update(5000, at: at(0))
        #expect(h.update(nil, at: at(0.5)) == nil)
        #expect(h.update(1000, at: at(1)) == 1000)   // the old peak is gone
    }

    @Test func nonFiniteIsNil() {
        var h = PeakHold()
        #expect(h.update(.nan, at: at(0)) == nil)
    }
}
