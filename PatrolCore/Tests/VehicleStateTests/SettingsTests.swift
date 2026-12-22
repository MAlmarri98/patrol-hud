// SettingsTests.swift (WP3). Settings models.
import Foundation
import Testing
import PIDDecoding
import ELM327
@testable import VehicleState

@Suite struct SettingsTests {
    private func roundTrip<T: Codable & Equatable>(_ v: T) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(v))
    }

    @Test func defaultsAreSensible() {
        let d = AppSettings.defaults
        #expect(d.keepAwake)
        #expect(d.nightMode == .auto)
        #expect(d.adapter == nil)
        #expect(d.transport == .demo(.driving))
        #expect(d.alerts == AlertSettings.defaults)
        #expect(d.layout == GaugeLayout.default)
        #expect(d.engine == EngineProfile.petrol48)
    }

    @Test func defaultsRoundTrip() throws {
        #expect(try roundTrip(AppSettings.defaults) == AppSettings.defaults)
    }

    @Test func fullyPopulatedSettingsRoundTrip() throws {
        var s = AppSettings.defaults
        s.transport = .bluetooth
        s.adapter = AdapterRecord(peripheralID: UUID(), name: "OBDII", serviceUUID: "FFF0", writeUUID: "FFF2",
                                  notifyUUID: "FFF1")
        s.nightMode = .on
        s.keepAwake = false
        s.engine = .diesel30
        s.alerts.rules[0].warnAbove = 99
        s.alerts.rules[0].isGenericDefault = false
        s.layout.strip = [.standard(.load), .custom(UUID())]
        #expect(try roundTrip(s) == s)
    }

    @Test func transportChoicesRoundTrip() throws {
        for scenario in Scenario.allCases {
            #expect(try roundTrip(TransportChoice.demo(scenario)) == .demo(scenario))
        }
        #expect(try roundTrip(TransportChoice.bluetooth) == .bluetooth)
    }

    @Test func adapterRecordWithoutDiscoveredUUIDs() throws {
        let r = AdapterRecord(peripheralID: UUID(), name: "Adapter")
        #expect(r.serviceUUID == nil && r.writeUUID == nil && r.notifyUUID == nil)
        #expect(try roundTrip(r) == r)
    }

    @Test func defaultLayout() {
        let l = GaugeLayout.default
        #expect(l.left == coolantKey)
        #expect(l.right == voltageKey)
        #expect(l.strip.count == 6)
        #expect(Set(l.strip).count == 6)
        #expect(!l.strip.contains(rpmKey))
        #expect(!l.strip.contains(speedKey))
    }

    @Test func vehicleProtocolDefaultsAndRoundTrip() throws {
        #expect(AppSettings.defaults.vehicleProtocol == .standardOBD2)
        var s = AppSettings.defaults
        s.vehicleProtocol = .nissanConsultII
        #expect(try roundTrip(s) == s)
    }

    @Test func olderSettingsFileWithoutVehicleProtocolDecodes() throws {
        var s = AppSettings.defaults
        s.transport = .bluetooth
        let data = try JSONEncoder().encode(s)
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "vehicleProtocol")
        let old = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: old)
        #expect(decoded.vehicleProtocol == .standardOBD2)
        #expect(decoded.transport == .bluetooth)
    }

    @Test func normalSessionGate() {
        var s = AppSettings.defaults
        s.transport = .bluetooth
        #expect(s.allowsNormalSession(diagnosticsOwnsAdapter: false))
        #expect(!s.allowsNormalSession(diagnosticsOwnsAdapter: true))
        #expect(!s.usesConsultSession)
        s.vehicleProtocol = .nissanConsultII
        #expect(s.allowsNormalSession(diagnosticsOwnsAdapter: false))
        #expect(!s.allowsNormalSession(diagnosticsOwnsAdapter: true))
        #expect(s.usesConsultSession)
        s.transport = .demo(.driving)
        #expect(s.allowsNormalSession(diagnosticsOwnsAdapter: false))
        #expect(s.allowsNormalSession(diagnosticsOwnsAdapter: true))
        #expect(!s.usesConsultSession)
    }

    @Test func nightModeRawValues() throws {
        #expect(NightMode.auto.rawValue == "auto")
        #expect(try roundTrip(NightMode.off) == .off)
    }

    @Test func engineProfilePresets() throws {
        for p in [EngineProfile.petrol48, .petrol45, .diesel30] {
            #expect(try roundTrip(p) == p)
            #expect(p.idleMaxRPM < p.highMinRPM)
            #expect(p.highMinRPM < p.redlineRPM)
            #expect(p.redlineRPM < p.gaugeMaxRPM)
            #expect(p.name.contains("approx"))
        }
    }

    @Test func vehicleProtocolOptionsRoundTrip() throws {
        for p in VehicleProtocol.allCases {
            var s = AppSettings.defaults
            s.vehicleProtocol = p
            let d = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))
            #expect(d.vehicleProtocol == p)
        }
        #expect(VehicleProtocol.mercedesE63W213.displayName == "Mercedes-AMG E63 (W213)")
        #expect(VehicleProtocol.mercedesE63W213.preferredELMProtocol == .can11_500)
        #expect(VehicleProtocol.standardOBD2.preferredELMProtocol == nil)
    }

    // MARK: Dashboard orientation

    /// Settings with non-default values, encoded, with `dashboardOrientation` replaced (nil = key removed).
    private func decodeSettings(orientation: Any?) throws -> (decoded: AppSettings, original: AppSettings) {
        var s = AppSettings.defaults
        s.transport = .bluetooth
        s.vehicleProtocol = .mercedesE63W213
        s.nightMode = .on
        s.keepAwake = false
        s.speedLimitToleranceKmh = 15
        s.fuelCalibrationKm = 512
        s.layout.strip = [.standard(.load)]
        s.dashboardOrientation = DashboardOrientation(mode: .sideways, side: .left, sideFixed: true)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as? [String: Any])
        #expect(json["dashboardOrientation"] != nil)
        json["dashboardOrientation"] = orientation
        let data = try JSONSerialization.data(withJSONObject: json)
        return (try JSONDecoder().decode(AppSettings.self, from: data), s)
    }

    @Test func olderSettingsFileDecodesToAutomaticOrientation() throws {
        let (decoded, original) = try decodeSettings(orientation: nil)
        #expect(decoded.dashboardOrientation == DashboardOrientation())
        #expect(decoded.dashboardOrientation.mode == .automatic)
        var expected = original
        expected.dashboardOrientation = DashboardOrientation()
        #expect(decoded == expected)
    }

    @Test func unreadableOrientationFallsBackFieldByField() throws {
        func read(_ v: Any) throws -> DashboardOrientation {
            let (decoded, original) = try decodeSettings(orientation: v)
            var expected = original
            expected.dashboardOrientation = decoded.dashboardOrientation
            #expect(decoded == expected)
            return decoded.dashboardOrientation
        }
        #expect(try read(["mode": "diagonal", "side": "left", "sideFixed": true])
                == DashboardOrientation(mode: .automatic, side: .left, sideFixed: true))
        #expect(try read(["mode": "sideways", "side": "top", "sideFixed": true])
                == DashboardOrientation(mode: .sideways, side: .right, sideFixed: true))
        #expect(try read(["mode": "sideways", "side": "left", "sideFixed": "yes"])
                == DashboardOrientation(mode: .sideways, side: .left, sideFixed: false))
        #expect(try read(["mode": "upright"]) == DashboardOrientation(mode: .upright))
        #expect(try read("sideways") == DashboardOrientation())
        #expect(try read(7) == DashboardOrientation())
        #expect(try read(NSNull()) == DashboardOrientation())
    }

    @Test func dashboardOrientationRoundTrip() throws {
        #expect(AppSettings.defaults.dashboardOrientation == DashboardOrientation())
        for mode in DashboardOrientation.Mode.allCases {
            for side in [ScreenSide.left, .right] {
                for fixed in [false, true] {
                    var s = AppSettings.defaults
                    s.dashboardOrientation = DashboardOrientation(mode: mode, side: side, sideFixed: fixed)
                    #expect(try roundTrip(s) == s)
                }
            }
        }
    }
}
