// GaugePickerLogicTests.swift. Pure picker filtering and layout edits (DESIGN 17.5).
import Foundation
import Testing
import PIDDecoding
import ELM327
import VehicleState
@testable import PatrolHUD

struct GaugePickerLogicTests {
    private func supported(_ ids: [MetricID]) -> SupportedPIDs {
        var s = SupportedPIDs()
        for id in ids {
            let code = Int(StandardPIDs.spec(id).pid.code)
            let base = (code - 1) / 0x20 * 0x20
            let bit = code - base - 1
            var bitmap = [UInt8](repeating: 0, count: 4)
            bitmap[bit / 8] = UInt8(0x80) >> UInt8(bit % 8)
            s.merge(base: UInt8(base), bitmap: bitmap)
        }
        return s
    }

    private func custom(_ name: String, enabled: Bool = true) throws -> CustomPID {
        let formula = try FormulaExpression(parsing: "A")
        return CustomPID(name: name, unit: "x", command: "2101", dataOffset: 0,
                         formula: formula, range: 0...100, enabled: enabled)
    }

    private let small = GaugeLayout(left: .standard(.coolant), right: .standard(.voltage), strip: [.standard(.load)])
    private let all: [MetricID] = MetricID.allCases

    private func keys(_ rows: [GaugePickerRow]) -> [MetricKey] { rows.map(\.key) }

    @Test func supportedMetricsAreAvailableOthersDisabled() {
        let s = GaugePickerLogic.sections(supported: supported([.coolant, .voltage, .load, .throttle]),
                                          customPIDs: [], layout: small)
        #expect(keys(s.available) == [.standard(.throttle)])
        let availableAllEnabled = s.available.allSatisfy { $0.isSupported && $0.isToggleEnabled }
        #expect(availableAllEnabled)
        #expect(s.capabilitiesKnown)
        #expect(keys(s.unsupported).contains(.standard(.maf)))
        let unsupportedAllDisabled = s.unsupported.allSatisfy { !$0.isSupported && !$0.isToggleEnabled }
        #expect(unsupportedAllDisabled)
        #expect(!keys(s.available).contains(.standard(.maf)))
    }

    @Test func hiddenHeroMetricsNeverListed() {
        let s = GaugePickerLogic.sections(supported: supported(all), customPIDs: [], layout: small)
        let everything = keys(s.available + s.unsupported + s.onDashboard + s.flanks)
        #expect(!everything.contains(.standard(.rpm)))
        #expect(!everything.contains(.standard(.speed)))
    }

    @Test func customPIDsIncludedAndAlwaysSelectable() throws {
        let a = try custom("Oil temp"), b = try custom("Off", enabled: false)
        let s = GaugePickerLogic.sections(supported: supported([.coolant]), customPIDs: [a, b], layout: small)
        #expect(keys(s.custom) == [.custom(a.id)])
        let customAllEnabled = s.custom.allSatisfy { $0.isSupported && $0.isToggleEnabled }
        #expect(customAllEnabled)
        #expect(!keys(s.unsupported).contains(.custom(a.id)))
    }

    @Test func emptySupportedSetShowsEverythingEnabled() {
        let s = GaugePickerLogic.sections(supported: SupportedPIDs(), customPIDs: [], layout: small)
        #expect(!s.capabilitiesKnown)
        #expect(s.unsupported.isEmpty)
        let availableAllEnabled = s.available.allSatisfy { $0.isSupported && $0.isToggleEnabled }
        #expect(availableAllEnabled)
        #expect(s.available.count == 8) // 11 candidates (no rpm, speed, baro) minus 2 flanks minus 1 tile
    }

    @Test func maxSixTilesDisablesAvailableToggles() throws {
        let full = GaugeLayout(left: .standard(.coolant), right: .standard(.voltage),
                               strip: [.standard(.load), .standard(.throttle), .standard(.intakeTemp),
                                       .standard(.maf), .standard(.timing), .standard(.stft1)])
        let c = try custom("c")
        let s = GaugePickerLogic.sections(supported: supported(all), customPIDs: [c], layout: full)
        #expect(s.isFull)
        #expect(keys(s.available) == [.standard(.ltft1), .standard(.oilTemp), .standard(.boost)])
        let availableAllDisabled = s.available.allSatisfy { !$0.isToggleEnabled }
        #expect(availableAllDisabled)
        let customAllDisabled = s.custom.allSatisfy { !$0.isToggleEnabled }
        #expect(customAllDisabled)
        let onDashboardAllEnabled = s.onDashboard.allSatisfy(\.isToggleEnabled)
        #expect(onDashboardAllEnabled)
        #expect(GaugePickerLogic.adding(.standard(.ltft1), to: full) == full)
    }

    @Test func addRemoveAndDuplicateGuard() {
        let added = GaugePickerLogic.adding(.standard(.maf), to: small)
        #expect(added.strip == [.standard(.load), .standard(.maf)])
        #expect(GaugePickerLogic.adding(.standard(.maf), to: added) == added)
        #expect(GaugePickerLogic.adding(.standard(.coolant), to: small) == small) // already a flank
        #expect(GaugePickerLogic.removing(.standard(.load), from: added).strip == [.standard(.maf)])
    }

    @Test func reorderMovesTiles() {
        let l = GaugeLayout(left: .standard(.coolant), right: .standard(.voltage),
                            strip: [.standard(.load), .standard(.throttle), .standard(.maf)])
        let moved = GaugePickerLogic.moving(l, from: IndexSet(integer: 2), to: 0)
        #expect(moved.strip == [.standard(.maf), .standard(.load), .standard(.throttle)])
        let s = GaugePickerLogic.sections(supported: SupportedPIDs(), customPIDs: [], layout: moved)
        #expect(keys(s.onDashboard) == moved.strip)
    }

    @Test func flankAssignmentSwapsAndLeavesStrip() {
        let swapped = GaugePickerLogic.settingLeft(.standard(.voltage), in: small)
        #expect(swapped.left == .standard(.voltage) && swapped.right == .standard(.coolant))
        let fromTile = GaugePickerLogic.settingRight(.standard(.load), in: small)
        #expect(fromTile.right == .standard(.load) && fromTile.strip.isEmpty)
    }

    @Test func emptyOnDashboardState() {
        let l = GaugeLayout(left: .standard(.coolant), right: .standard(.voltage), strip: [])
        let s = GaugePickerLogic.sections(supported: SupportedPIDs(), customPIDs: [], layout: l)
        #expect(s.onDashboard.isEmpty)
        #expect(!s.isFull)
    }

    @Test func consultPickerListsOnlyConsultValues() throws {
        let keys = ConsultLayout.pickerKeys
        let s = GaugePickerLogic.sections(supported: supported(all), customPIDs: [try custom("Mine")],
                                          layout: small, consultKeys: keys)
        let offered: [MetricKey] = s.available.map(\.key) + s.custom.map(\.key)
        #expect(s.unsupported.isEmpty)
        #expect(!offered.contains(.standard(.intakeTemp)))
        #expect(!offered.contains(.standard(.throttle)))
        #expect(!offered.contains(.standard(.timing)))
        #expect(!offered.contains(.standard(.rpm)))
        let expected: [MetricKey] = keys.filter { $0 != .standard(.coolant) && $0 != .standard(.voltage) }
        #expect(offered == expected)
    }

    @Test func consultFlankOptionsAreConsultOnly() {
        let keys = ConsultLayout.pickerKeys
        let opts = GaugePickerLogic.flankOptions(consultKeys: keys, customPIDs: [], selection: .standard(.coolant))
        #expect(opts == keys)
        let stale = GaugePickerLogic.flankOptions(consultKeys: keys, customPIDs: [], selection: .standard(.load))
        #expect(stale.last == .standard(.load))
        let std = GaugePickerLogic.flankOptions(consultKeys: nil, customPIDs: [], selection: .standard(.load))
        #expect(std == GaugePickerLogic.standardCandidates)
    }
}
