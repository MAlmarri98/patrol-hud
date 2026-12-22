import Foundation
import Testing
import PIDDecoding
import ELM327
@testable import VehicleState

@Suite struct DashboardPageTests {
    private func object(_ s: AppSettings) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as? [String: Any])
    }

    private func decode(_ o: [String: Any]) throws -> AppSettings {
        try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: o))
    }

    @Test func settingsSavedBeforePagesDecodeUnchanged() throws {
        var s = AppSettings.defaults
        s.transport = .bluetooth
        s.vehicleProtocol = .nissanConsultII
        s.layout.strip = [.standard(.voltage), .standard(.maf)]
        var o = try object(s)
        o.removeValue(forKey: "extraPages")
        let old = try decode(o)
        #expect(old == s)
        #expect(old.extraPages.isEmpty)
    }

    @Test func roundTrip() throws {
        var s = AppSettings.defaults
        let sources: [WidgetSource] = [.metric(.standard(.coolant)), .metric(.custom(UUID())), .fuelRate,
                                       .trip(.average), .phone(.pitch), .unknown("future.value")]
        s.extraPages = [DashboardPage(widgets: sources.map { DashboardWidget(suggestedFor: $0) })]
        let back = try decode(try object(s))
        #expect(back == s)
    }

    @Test func badWidgetsDoNotLoseThePageOrTheSettings() throws {
        var s = AppSettings.defaults
        s.transport = .bluetooth
        s.extraPages = [DashboardPage(widgets: [DashboardWidget(suggestedFor: .metric(.standard(.rpm))),
                                                DashboardWidget(suggestedFor: .fuelRate)])]
        var o = try object(s)
        var pages = try #require(o["extraPages"] as? [[String: Any]])
        var widgets = try #require(pages[0]["widgets"] as? [Any])
        var first = try #require(widgets[0] as? [String: Any])
        first["style"] = "hologram"
        first["size"] = "gigantic"
        widgets[0] = first
        widgets.insert(42, at: 1)
        pages[0]["widgets"] = widgets
        o["extraPages"] = pages
        let back = try decode(o)
        #expect(back.transport == .bluetooth)
        #expect(back.extraPages.first?.widgets.map(\.source) == [.metric(.standard(.rpm)), .fuelRate])

        o["extraPages"] = "broken"
        #expect(try decode(o).extraPages.isEmpty)
    }

    @Test func profileSwitchKeepsPage() {
        let injection = WidgetSource.metric(ConsultIIMetrics.key(for: 0x1206)!)
        var patrol = AppSettings.defaults
        patrol.vehicleProtocol = .nissanConsultII
        patrol.extraPages = [DashboardPage(widgets: [DashboardWidget(suggestedFor: injection)])]
        var e63 = patrol
        e63.vehicleProtocol = .mercedesE63W213
        e63 = e63.reconcilingLayout(from: patrol)
        #expect(e63.extraPages == patrol.extraPages)
        var again = e63
        again.vehicleProtocol = .nissanConsultII
        again = again.reconcilingLayout(from: e63)
        #expect(again.extraPages == patrol.extraPages)

        func availability(_ p: VehicleProtocol) -> SourceAvailability {
            WidgetCatalogue.availability(injection, profile: p, isConnected: true, supported: [], refused: [],
                                         customPIDs: [])
        }
        #expect(availability(.mercedesE63W213) == .unavailable)
        #expect(availability(.nissanConsultII) == .available)
    }

    @Test func availabilityOnOBD() {
        let oil = WidgetSource.metric(.standard(.oilTemp))
        func check(connected: Bool, supported: Set<MetricKey>) -> SourceAvailability {
            WidgetCatalogue.availability(oil, profile: .standardOBD2, isConnected: connected, supported: supported,
                                         refused: [], customPIDs: [])
        }
        #expect(check(connected: false, supported: []) == .unknown)
        #expect(check(connected: true, supported: []) == .unavailable)
        #expect(check(connected: true, supported: [.standard(.oilTemp)]) == .available)
    }

    @Test func suggestionsAndStyles() {
        func style(_ s: WidgetSource) -> WidgetStyle { WidgetCatalogue.suggestion(for: s).style }
        #expect(style(.metric(ConsultIIMetrics.fuelEconomy.key)) == .graph)
        #expect(style(.metric(.standard(.coolant))) == .gauge)
        #expect(style(.metric(.standard(.throttle))) == .bar)
        #expect(style(.trip(.fuelUsed)) == .number)
        #expect(WidgetCatalogue.allowedStyles(for: .phone(.heading), hasRange: true) == [.number])
        #expect(Set(WidgetCatalogue.allowedStyles(for: .metric(.custom(UUID())), hasRange: false)) == [.number, .graph])
        for profile in [VehicleProtocol.standardOBD2, .nissanConsultII, .mercedesE63W213] {
            let all = WidgetCatalogue.sources(profile: profile, customPIDs: [])
            #expect(!all.isEmpty)
            #expect(Set(all).count == all.count)
            for source in all {
                #expect(WidgetSource(id: source.id) == source)
                #expect(WidgetCatalogue.allowedStyles(for: source, hasRange: true).contains(style(source)),
                        "\(source.id)")
            }
        }
    }

    @Test func searchAndStarterSet() {
        let all = [CatalogueEntry(source: .metric(.standard(.coolant)), name: "Coolant temp", label: "COOLANT", unit: "C"),
                   CatalogueEntry(source: .fuelRate, name: "Fuel rate", label: "FUEL", unit: "L/h")]
        #expect(WidgetCatalogue.search(all, "").count == all.count)
        #expect(WidgetCatalogue.search(all, "COOLANT").map(\.source) == [.metric(.standard(.coolant))])
        #expect(WidgetCatalogue.search(all, "zzzz").isEmpty)
        let throttle = WidgetSource.metric(.standard(.throttle))
        let starter = WidgetCatalogue.starterSet { $0 != throttle }
        #expect(starter.count == 4)
        #expect(!starter.contains { $0.source == throttle })
    }
}
