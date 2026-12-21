// SpeedLimitTests.swift. Speed-limit warning logic.
import Foundation
import Testing
@testable import VehicleState

@Suite struct SpeedLimitTests {
    private func can(_ t: inout RequestThrottle, _ d: Date) -> Bool { t.canRequest(now: d) }
    @discardableResult
    private func upd(_ a: inout SpeedLimitAlert, speedKmh: Double?, limitKmh: Double?, toleranceKmh: Int, enabled: Bool) -> Bool {
        a.update(speedKmh: speedKmh, limitKmh: limitKmh, toleranceKmh: toleranceKmh, enabled: enabled)
    }

    // MARK: parsing
    @Test func parseMaxspeed() {
        #expect(SpeedLimitParser.parseMaxspeed("100") == 100)
        #expect(SpeedLimitParser.parseMaxspeed(" 100 km/h ") == 100)
        #expect(SpeedLimitParser.parseMaxspeed("60 mph") == 97)
        #expect(SpeedLimitParser.parseMaxspeed("30mph") == 48)
        for bad in ["none", "signals", "walk", "variable", "", "abc", "50;70", "-5", "0", "50 knots"] {
            #expect(SpeedLimitParser.parseMaxspeed(bad) == nil, "\(bad)")
        }
    }

    // MARK: alert
    @Test func toleranceBoundaryIsStrict() {
        var a = SpeedLimitAlert(requiredConsecutive: 1)
        #expect(upd(&a, speedKmh: 105, limitKmh: 100, toleranceKmh: 5, enabled: true) == false)
        #expect(upd(&a, speedKmh: 105.1, limitKmh: 100, toleranceKmh: 5, enabled: true) == true)
    }

    @Test func debounceBothDirections() {
        var a = SpeedLimitAlert()
        #expect(upd(&a, speedKmh: 120, limitKmh: 100, toleranceKmh: 5, enabled: true) == false)
        #expect(upd(&a, speedKmh: 120, limitKmh: 100, toleranceKmh: 5, enabled: true) == true)
        #expect(upd(&a, speedKmh: 90, limitKmh: 100, toleranceKmh: 5, enabled: true) == true)
        #expect(upd(&a, speedKmh: 120, limitKmh: 100, toleranceKmh: 5, enabled: true) == true) // streak broken
        #expect(upd(&a, speedKmh: 90, limitKmh: 100, toleranceKmh: 5, enabled: true) == true)
        #expect(upd(&a, speedKmh: 90, limitKmh: 100, toleranceKmh: 5, enabled: true) == false)
    }

    @Test func resetOnNilOrDisabled() {
        var a = SpeedLimitAlert()
        for _ in 0..<2 { a.update(speedKmh: 120, limitKmh: 100, toleranceKmh: 5, enabled: true) }
        #expect(a.isOver)
        #expect(upd(&a, speedKmh: nil, limitKmh: 100, toleranceKmh: 5, enabled: true) == false)
        for _ in 0..<2 { a.update(speedKmh: 120, limitKmh: 100, toleranceKmh: 5, enabled: true) }
        #expect(upd(&a, speedKmh: 120, limitKmh: nil, toleranceKmh: 5, enabled: true) == false)
        for _ in 0..<2 { a.update(speedKmh: 120, limitKmh: 100, toleranceKmh: 5, enabled: true) }
        #expect(upd(&a, speedKmh: 120, limitKmh: 100, toleranceKmh: 5, enabled: false) == false)
        // counters reset: one over reading is not enough again
        #expect(upd(&a, speedKmh: 120, limitKmh: 100, toleranceKmh: 5, enabled: true) == false)
    }

    // MARK: resolver
    // Origin near the equator-ish test point; 0.001 deg lat ~ 111 m.
    let p = GeoPoint(lat: 25.0, lon: 55.0)
    // East-west road ~11 m north of p (0.0001 deg lat).
    var eastWest: SpeedLimitWay {
        SpeedLimitWay(id: 1, maxspeedKmh: 60, geometry: [GeoPoint(lat: 25.0001, lon: 54.999), GeoPoint(lat: 25.0001, lon: 55.001)])
    }
    // North-south road ~20 m east of p.
    var northSouth: SpeedLimitWay {
        SpeedLimitWay(id: 2, maxspeedKmh: 120, geometry: [GeoPoint(lat: 24.999, lon: 55.0002), GeoPoint(lat: 25.001, lon: 55.0002)])
    }

    @Test func nearestWayWithoutCourse() {
        #expect(SpeedLimitResolver.limit(ways: [northSouth, eastWest], at: p, courseDegrees: nil) == 60)
        #expect(SpeedLimitResolver.limit(ways: [northSouth, eastWest], at: p, courseDegrees: -1) == 60)
    }

    @Test func coursePreference() {
        let ways = [eastWest, northSouth]
        #expect(SpeedLimitResolver.limit(ways: ways, at: p, courseDegrees: 0) == 120)
        #expect(SpeedLimitResolver.limit(ways: ways, at: p, courseDegrees: 180) == 120) // reverse
        #expect(SpeedLimitResolver.limit(ways: ways, at: p, courseDegrees: 90) == 60)
        #expect(SpeedLimitResolver.limit(ways: ways, at: p, courseDegrees: 270) == 60)
    }

    @Test func courseFallsBackToNearest() {
        // Only east-west road, heading north: no match -> nearest anyway.
        #expect(SpeedLimitResolver.limit(ways: [eastWest], at: p, courseDegrees: 0) == 60)
    }

    @Test func cutoffAndNilLimitSkipped() {
        let far = SpeedLimitWay(id: 3, maxspeedKmh: 80, geometry: [GeoPoint(lat: 25.001, lon: 54.999), GeoPoint(lat: 25.001, lon: 55.001)]) // ~111 m
        #expect(SpeedLimitResolver.limit(ways: [far], at: p, courseDegrees: nil) == nil)
        var noLimit = eastWest; noLimit.maxspeedKmh = nil
        #expect(SpeedLimitResolver.limit(ways: [noLimit, far], at: p, courseDegrees: nil) == nil)
        #expect(SpeedLimitResolver.limit(ways: [noLimit, northSouth], at: p, courseDegrees: nil) == 120)
        #expect(SpeedLimitResolver.limit(ways: [far], at: p, courseDegrees: nil, maxDistanceMeters: 200) == 80)
    }

    // MARK: Overpass
    @Test func parseOverpassJSON() {
        let json = """
        {"version":0.6,"elements":[
         {"type":"way","id":123,"tags":{"highway":"primary","maxspeed":"80"},
          "geometry":[{"lat":25.0,"lon":55.0},{"lat":25.1,"lon":55.1}]},
         {"type":"way","id":124,"tags":{"highway":"service","maxspeed":"signals"},
          "geometry":[{"lat":1,"lon":2},{"lat":3,"lon":4}]},
         {"type":"node","id":5,"lat":1,"lon":2},
         {"type":"way","id":125,"tags":{"maxspeed":"50"}}
        ]}
        """
        let ways = OverpassCodec.parseWays(Data(json.utf8))
        #expect(ways.count == 2)
        #expect(ways[0].id == 123)
        #expect(ways[0].maxspeedKmh == 80)
        #expect(ways[0].geometry == [GeoPoint(lat: 25.0, lon: 55.0), GeoPoint(lat: 25.1, lon: 55.1)])
        #expect(ways[1].maxspeedKmh == nil)
        #expect(OverpassCodec.parseWays(Data("garbage".utf8)).isEmpty)
        #expect(OverpassCodec.parseWays(Data()).isEmpty)
        #expect(OverpassCodec.parseWays(Data("{\"elements\":5}".utf8)).isEmpty)
    }

    @Test func queryBodyAndBBox() {
        let body = OverpassCodec.queryBody(minLat: 1, minLon: 2, maxLat: 3, maxLon: 4)
        #expect(body.hasPrefix("data="))
        let decoded = String(body.dropFirst(5)).removingPercentEncoding
        #expect(decoded == "[out:json][timeout:15];way[\"highway\"][\"maxspeed\"](1.0,2.0,3.0,4.0);out tags geom;")
        #expect(!body.contains(" ") && !body.contains("["))

        let b = OverpassCodec.bbox(around: GeoPoint(lat: 0, lon: 10), radiusMeters: 1000)
        #expect(abs((b.maxLat - b.minLat) * 111_320 - 2000) < 1)
        #expect(abs((b.maxLon - b.minLon) * 111_320 - 2000) < 1)
        let h = OverpassCodec.bbox(around: GeoPoint(lat: 60, lon: 10), radiusMeters: 1000)
        #expect((h.maxLon - h.minLon) > (h.maxLat - h.minLat) * 1.9)
    }

    // MARK: cache + throttle
    @Test func cacheCoverage() {
        var c = SpeedLimitAreaCache()
        #expect(!c.covers(p, marginMeters: 100))
        let b = OverpassCodec.bbox(around: p, radiusMeters: 1000)
        c.store(ways: [eastWest], bbox: b)
        #expect(c.ways.count == 1)
        #expect(c.covers(p, marginMeters: 100))
        #expect(c.covers(GeoPoint(lat: 25.0 + 800.0 / 111_320, lon: 55.0), marginMeters: 100))
        #expect(!c.covers(GeoPoint(lat: 25.0 + 950.0 / 111_320, lon: 55.0), marginMeters: 100))
        #expect(!c.covers(GeoPoint(lat: 26, lon: 55), marginMeters: 100))
    }

    @Test func throttleBackoff() {
        var t = RequestThrottle()
        let t0 = Date(timeIntervalSince1970: 1000)
        #expect(can(&t, t0))
        t.recordFailure(now: t0)
        #expect(!can(&t, t0.addingTimeInterval(9)))
        #expect(can(&t, t0.addingTimeInterval(10)))
        t.recordFailure(now: t0.addingTimeInterval(10))
        #expect(!can(&t, t0.addingTimeInterval(29)))
        #expect(can(&t, t0.addingTimeInterval(30)))
        var now = t0.addingTimeInterval(30)
        for _ in 0..<10 { t.recordFailure(now: now); now = now.addingTimeInterval(1) }
        let last = now.addingTimeInterval(-1)
        #expect(!can(&t, last.addingTimeInterval(299)))
        #expect(can(&t, last.addingTimeInterval(300)))
        t.recordSuccess(now: last)
        #expect(!can(&t, last.addingTimeInterval(9)))
        #expect(can(&t, last.addingTimeInterval(10)))
        t.recordFailure(now: last) // reset: back to 10 s
        #expect(can(&t, last.addingTimeInterval(10)))
    }

    // MARK: settings
    @Test func settingsDefaultsAndRoundTrip() throws {
        #expect(AppSettings.defaults.speedLimitWarningEnabled)
        #expect(AppSettings.defaults.speedLimitToleranceKmh == 5)
        #expect(AppSettings.speedLimitToleranceOptions == [5, 10, 15, 20, 25])
        var s = AppSettings.defaults
        s.speedLimitWarningEnabled = false
        s.speedLimitToleranceKmh = 20
        let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))
        #expect(back == s)
    }

    private func jsonObject(_ s: AppSettings) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]
    }

    @Test func oldFileWithoutKeysLoads() throws {
        var o = try jsonObject(.defaults)
        o.removeValue(forKey: "speedLimitWarningEnabled")
        o.removeValue(forKey: "speedLimitToleranceKmh")
        let d = try JSONSerialization.data(withJSONObject: o)
        let s = try JSONDecoder().decode(AppSettings.self, from: d)
        #expect(s.speedLimitWarningEnabled)
        #expect(s.speedLimitToleranceKmh == 5)
    }

    @Test func invalidToleranceClamps() throws {
        var o = try jsonObject(.defaults)
        for (raw, want) in [(0, 5), (7, 5), (8, 10), (22, 20), (23, 25), (99, 25), (-3, 5)] {
            o["speedLimitToleranceKmh"] = raw
            let s = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: o))
            #expect(s.speedLimitToleranceKmh == want, "\(raw)")
        }
    }
}
