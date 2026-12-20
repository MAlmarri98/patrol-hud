// CarPlayBuilderTests.swift (WP8). Compiled only with PATROL_CARPLAY = YES.
#if CARPLAY_DRIVING_TASK
import Foundation
import Testing
import CarPlay
import PIDDecoding
import VehicleState
@testable import PatrolHUD

@MainActor
struct CarPlayBuilderTests {
    private func empty() -> VehicleSnapshot { VehicleSnapshot(updated: Date()) }

    @Test func rootTabCountWithinLimit() {
        let root = CarPlayTemplateBuilder.root(for: empty(), profile: .petrol48)
        #expect(root.templates.count == min(3, CPTabBarTemplate.maximumTabCount))
        #expect(root.templates.count <= CPTabBarTemplate.maximumTabCount)
    }

    @Test func onlyAllowedTemplateTypes() {
        let root = CarPlayTemplateBuilder.root(for: empty(), profile: .petrol48)
        for t in root.templates {
            #expect(t is CPGridTemplate || t is CPListTemplate)
        }
    }

    @Test func gridButtonsWithinLimit() {
        let items = CarPlayTemplateBuilder.gridItems(for: empty(), profile: .petrol48)
        #expect(items.count <= CarPlayTemplateBuilder.maxGridButtons)
        #expect(items.count == 5)
        let buttons = CarPlayTemplateBuilder.gridButtons(for: empty(), profile: .petrol48, scale: 2, onSelect: nil)
        #expect(buttons.count <= 8)
    }

    @Test func listItemsWithinLimit() {
        let s = empty()
        let status = CarPlayTemplateBuilder.statusSections(for: s, profile: .petrol48, scale: 2)
        #expect(status.reduce(0) { $0 + $1.items.count } <= CarPlayTemplateBuilder.maxListItems)
        let codes = (0..<30).map { DTC(code: String(format: "P%04d", $0), kind: .stored) }
        #expect(CarPlayTemplateBuilder.faultRows(for: s, dtcs: codes).count <= 12)
        for id in CarPlayGridID.allCases {
            #expect(CarPlayTemplateBuilder.detailRows(id, for: s, profile: .petrol48).count <= 12)
        }
    }

    @Test func missingReadingsShowDashes() {
        let s = empty()
        let rows = CarPlayTemplateBuilder.statusRows(for: s, profile: .petrol48)
        #expect(rows.contains { $0.text == "Coolant --" })
        #expect(rows.contains { $0.text == "Battery --" })
        #expect(rows.contains { $0.text == "RPM --" })
        #expect(rows.contains { $0.text == "Connection: Adapter not connected" })
        let grid = CarPlayTemplateBuilder.gridItems(for: s, profile: .petrol48)
        #expect(grid.first { $0.id == .coolant }?.imageText == "--")
        #expect(grid.first { $0.id == .coolant }?.tint == .stale)
        #expect(grid.first { $0.id == .coolant }?.fraction == nil)
    }

    @Test func staleReadingShowsDashes() {
        let stale = Reading(value: 92, date: Date(), status: .stale)
        #expect(CarPlayTemplateBuilder.valueText(stale, decimals: 0, unit: "°C") == "--")
        #expect(CarPlayTemplateBuilder.fraction(stale, in: 40...130) == nil)
    }

    @Test func rpmIsABandLabelNotANumber() {
        let labels = [RPMBand.idle, .cruise, .high].map { CarPlayTemplateBuilder.bandText($0) }
        #expect(labels == ["Idle", "Cruise", "High"])
        #expect(CarPlayTemplateBuilder.bandText(nil) == "--")
        for l in labels { #expect(l.allSatisfy { !$0.isNumber }) }
    }

    @Test func noForbiddenActionsOrPhoneText() {
        let s = empty()
        var texts = CarPlayTemplateBuilder.statusRows(for: s, profile: .petrol48).map(\.text)
        texts += CarPlayTemplateBuilder.faultRows(for: s, dtcs: nil).map(\.text)
        texts += CarPlayTemplateBuilder.gridItems(for: s, profile: .petrol48).flatMap(\.titles)
        for t in texts {
            let lower = t.lowercased()
            #expect(!lower.contains("clear"))
            #expect(!lower.contains("settings"))
            #expect(!lower.contains("open the app"))
            #expect(!lower.contains("phone"))
        }
    }

    @Test func clockFormat() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let d = Date(timeIntervalSince1970: 10 * 3600 + 42 * 60 + 5)
        #expect(CarPlayTemplateBuilder.clock(d, calendar: cal) == "10:42:05")
    }

    @Test func coolantFractionClamped() {
        let hot = Reading(value: 200, date: Date(), status: .fresh)
        let cold = Reading(value: 0, date: Date(), status: .fresh)
        #expect(CarPlayTemplateBuilder.fraction(hot, in: 40...130) == 1)
        #expect(CarPlayTemplateBuilder.fraction(cold, in: 40...130) == 0)
    }

    @Test func renderedImagesRespectRequestedSize() {
        let img = CarPlayGaugeRenderer.image(label: "Coolant", valueText: "--", fraction: nil,
                                             size: CarPlayTemplateBuilder.gridImageSize, scale: 3)
        #expect(img.size.width <= 40 && img.size.height <= 40)
        let clamped = CarPlayGaugeRenderer.clamp(CGSize(width: 500, height: 500), to: CPListItem.maximumImageSize)
        #expect(clamped.width <= CPListItem.maximumImageSize.width)
    }
}
#endif
