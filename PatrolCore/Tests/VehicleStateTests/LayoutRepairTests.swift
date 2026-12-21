// LayoutRepairTests.swift. Consult II gauge options, replacement order and per-mode layouts.
import Foundation
import Testing
import PIDDecoding
import ELM327
@testable import VehicleState

private func cKey(_ id: UInt16) -> MetricKey {
    ConsultIIMetrics.key(for: id) ?? .standard(.rpm)
}

private let legacyInjectionB1 = MetricKey.custom(UUID(uuidString: "C0A50117-0000-4000-8000-000000001209")!)

private func allKeys(_ l: GaugeLayout) -> [MetricKey] { [l.left, l.right] + l.strip }

private func consultSettings(_ layout: GaugeLayout) -> AppSettings {
    var s = AppSettings.defaults
    s.transport = .bluetooth
    s.vehicleProtocol = .nissanConsultII
    s.layout = layout
    return s
}

@Suite struct LayoutRepairTests {
    @Test func pickerListsOnlyConsultValues() {
        let keys = ConsultLayout.pickerKeys
        #expect(!keys.isEmpty)
        #expect(!keys.contains(rpmKey))
        #expect(!keys.contains(speedKey))
        for id: MetricID in [.intakeTemp, .throttle, .load, .timing] {
            #expect(!keys.contains(.standard(id)))
        }
        #expect(keys.contains(coolantKey))
        #expect(keys.contains(.standard(.maf)))
        for k in keys { #expect(ConsultLayout.isAvailable(k)) }
        #expect(Set(keys).count == keys.count)
    }

    @Test func replacementOrderMatchesSpec() {
        let expected: [MetricKey] = [.standard(.maf), cKey(0x120F), .standard(.stft1), .standard(.ltft1),
                                     cKey(0x1206), cKey(0x110D), ConsultIIMetrics.mafVoltage.key]
        #expect(ConsultLayout.replacementOrder == expected)
        for k in expected { #expect(ConsultLayout.isAvailable(k)) }
    }

    @Test func defaultConsultLayout() {
        let l = ConsultLayout.default
        #expect(l.left == coolantKey)
        #expect(l.right == voltageKey)
        // Standard default strip: load, throttle, IAT, MAF, timing, STFT. The MAF slot shows HP (est.) instead.
        let expected: [MetricKey] = [cKey(0x120F), .standard(.ltft1), cKey(0x1206), ConsultIIMetrics.horsepower.key,
                                     cKey(0x110D), .standard(.stft1)]
        #expect(l.strip == expected)
        for k in allKeys(l) { #expect(ConsultLayout.isAvailable(k)) }
        #expect(Set(allKeys(l)).count == 8)
    }

    @Test func staleSlotsAreReplacedWithoutDuplicates() {
        let stale = GaugeLayout(left: .standard(.intakeTemp), right: legacyInjectionB1,
                                strip: [.standard(.maf), .standard(.timing), legacyInjectionB1, .standard(.load)])
        let l = ConsultLayout.repaired(stale)
        // MAF already used, so the left flank gets the next one in order.
        #expect(l.left == cKey(0x120F))
        #expect(l.right == .standard(.stft1))
        #expect(l.strip == [.standard(.maf), .standard(.ltft1), cKey(0x1206), cKey(0x110D)])
        for k in allKeys(l) { #expect(ConsultLayout.isAvailable(k)) }
        #expect(Set(allKeys(l)).count == allKeys(l).count)
    }

    @Test func validLayoutIsUnchanged() {
        let ok = GaugeLayout(left: ConsultIIMetrics.mafVoltage.key, right: coolantKey,
                             strip: [voltageKey, .standard(.stft1)])
        #expect(ConsultLayout.repaired(ok) == ok)
    }

    @Test func switchingModesSwapsAndRestoresLayouts() {
        let standard = AppSettings.defaults
        let custom = GaugeLayout(left: .standard(.intakeTemp), right: .standard(.load), strip: [.standard(.timing)])
        var before = standard
        before.layout = custom

        var toConsult = before
        toConsult.transport = .bluetooth
        toConsult.vehicleProtocol = .nissanConsultII
        let c = toConsult.reconcilingLayout(from: before)
        #expect(c.protocolLayouts[VehicleProtocol.standardOBD2.rawValue] == custom)
        for k in allKeys(c.layout) { #expect(ConsultLayout.isAvailable(k)) }

        var back = c
        back.vehicleProtocol = .standardOBD2
        let s = back.reconcilingLayout(from: c)
        #expect(s.layout == custom)
        #expect(s.protocolLayouts[VehicleProtocol.nissanConsultII.rawValue] == c.layout)

        // Consult layout restored when switching again.
        var again = s
        again.vehicleProtocol = .nissanConsultII
        #expect(again.reconcilingLayout(from: s).layout == c.layout)
    }

    @Test func loadInConsultModeRepairsAndKeepsStandardLayout() {
        let stale = GaugeLayout(left: legacyInjectionB1, right: .standard(.intakeTemp), strip: [.standard(.load)])
        let loaded = consultSettings(stale).reconcilingLayout(from: nil)
        for k in allKeys(loaded.layout) { #expect(ConsultLayout.isAvailable(k)) }
        let other = loaded.protocolLayouts[VehicleProtocol.standardOBD2.rawValue]
        #expect(other?.right == .standard(.intakeTemp))
        #expect(other?.strip == [.standard(.load)])
        #expect(other.map { ConsultIIMetrics.isConsultKey($0.left) } == false)
        // Idempotent: loading again changes nothing.
        #expect(loaded.reconcilingLayout(from: nil) == loaded)
    }

    @Test func standardRepairKeepsUserCustomPIDs() {
        let user = MetricKey.custom(UUID(uuidString: "11111111-2222-4333-8444-555555555555")!)
        let l = GaugeLayout(left: user, right: ConsultIIMetrics.mafVoltage.key, strip: [legacyInjectionB1, coolantKey])
        let r = LayoutRepair.standardRepaired(l)
        #expect(r.left == user)
        #expect(r.right == voltageKey)
        #expect(r.strip == [.standard(.load), coolantKey])
    }

    @Test func standardDefaultsAreUntouchedOnLoad() {
        let s = AppSettings.defaults
        #expect(s.reconcilingLayout(from: nil) == s)
    }

    @Test func protocolLayoutsRoundTrip() throws {
        var s = AppSettings.defaults
        s.protocolLayouts[VehicleProtocol.nissanConsultII.rawValue] = ConsultLayout.default
        let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))
        #expect(decoded == s)
        #expect(decoded.protocolLayouts[VehicleProtocol.nissanConsultII.rawValue] == ConsultLayout.default)
    }

    @Test func legacyOtherModeLayoutMigrates() throws {
        var s = AppSettings.defaults
        let data = try JSONEncoder().encode(s)
        var obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        obj.removeValue(forKey: "protocolLayouts")
        obj["otherModeLayout"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(ConsultLayout.default))
        let old = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: obj))
        #expect(old.protocolLayouts[VehicleProtocol.nissanConsultII.rawValue] == ConsultLayout.default)
        s = old
    }

    @Test func unknownProtocolFallsBackToStandard() throws {
        let data = try JSONEncoder().encode(AppSettings.defaults)
        var obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        obj["vehicleProtocol"] = "somethingNew"
        let s = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: obj))
        #expect(s.vehicleProtocol == .standardOBD2)
    }

    @Test func e63ProtocolSwitchingSwapsLayouts() throws {
        let custom = GaugeLayout(left: .standard(.intakeTemp), right: .standard(.load), strip: [.standard(.timing)])
        var before = AppSettings.defaults
        before.layout = custom
        var e63 = before
        e63.vehicleProtocol = .mercedesE63W213
        let r = e63.reconcilingLayout(from: before)
        #expect(r.layout == GaugeLayout.e63Default)
        var back = r
        back.vehicleProtocol = .standardOBD2
        #expect(back.reconcilingLayout(from: r).layout == custom)
        let rt = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(r))
        #expect(rt.vehicleProtocol == .mercedesE63W213)
        #expect(!r.usesConsultSession)
    }
}
