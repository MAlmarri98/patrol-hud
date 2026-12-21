import Foundation
import Testing
@testable import VehicleState

@Suite struct SpeedLimitStatusTests {
    @Test func inactiveAndDemo() {
        var s = SpeedLimitStatus()
        s.inactiveReason = .noSession
        s.isDemo = true
        let text = SpeedLimitStatusFormatter.copyText(s, now: Date(timeIntervalSince1970: 100))
        #expect(text.contains("Lookup: Inactive (no session running)"))
        #expect(text.contains("Demo mode"))
        #expect(text.contains("Last GPS fix: none"))
        #expect(text.contains("Current limit: unknown"))
    }

    @Test func fullStatus() {
        let now = Date(timeIntervalSince1970: 1000)
        var s = SpeedLimitStatus()
        s.lookupActive = true
        s.permission = .whenInUse
        s.fixDate = now.addingTimeInterval(-3); s.fixAccuracyMeters = 8; s.courseDegrees = 90
        s.requestDate = now.addingTimeInterval(-20); s.requestOutcome = .http(429)
        s.nextRetryDate = now.addingTimeInterval(40)
        s.nearest = SpeedLimitNearestRoad(name: nil, highway: "primary", distanceMeters: 12, rawMaxspeed: nil, withinMatchDistance: true)
        s.limitKmh = 70; s.isOver = true
        let text = SpeedLimitStatusFormatter.copyText(s, now: now)
        #expect(text.contains("accuracy 8 m, age 3 s, course 90 deg"))
        #expect(text.contains("HTTP 429, 20 s ago, throttled, next retry in 40 s"))
        #expect(text.contains("Nearest road: primary"))
        #expect(text.contains("12 m, within 30 m match"))
        #expect(text.contains("maxspeed tag: none"))
        #expect(text.contains("Current limit: 70 km/h"))
        #expect(text.contains("Over limit: Yes"))
    }

    @Test func parseCapturesTagsAndNearest() {
        let json = #"{"elements":[{"type":"way","id":1,"tags":{"highway":"primary","name":"Jumeirah St","maxspeed":"70"},"geometry":[{"lat":25.0,"lon":55.0},{"lat":25.001,"lon":55.0}]}]}"#
        let ways = OverpassCodec.parseWays(Data(json.utf8))
        #expect(ways.first?.name == "Jumeirah St")
        #expect(ways.first?.highway == "primary")
        #expect(ways.first?.rawMaxspeed == "70")
        let n = SpeedLimitResolver.nearest(ways: ways, at: GeoPoint(lat: 25.0005, lon: 55.0001))
        #expect(n != nil && n!.distanceMeters > 9 && n!.distanceMeters < 13)
    }
}

@Suite struct SpeedLimitFallbackTests {
    private let origin = GeoPoint(lat: 25.0, lon: 55.0)
    /// Vertical (north-south) way `eastMeters` east of origin.
    private func way(_ id: Int64, east: Double, limit: Double?, highway: String, name: String? = nil) -> SpeedLimitWay {
        let dLon = east / (111_320.0 * cos(25.0 * .pi / 180))
        return SpeedLimitWay(id: id, maxspeedKmh: limit,
                             geometry: [GeoPoint(lat: 24.99, lon: 55.0 + dLon), GeoPoint(lat: 25.01, lon: 55.0 + dLon)],
                             name: name, highway: highway)
    }

    @Test func exactMatchWinsOverFallback() {
        let ways = [way(1, east: 10, limit: 80, highway: "residential"), way(2, east: 60, limit: 100, highway: "primary")]
        let r = SpeedLimitResolver.resolve(ways: ways, at: origin, courseDegrees: nil)
        #expect(r?.limitKmh == 80)
        #expect(r?.isApproximate == false)
    }

    @Test func fallbackPicksNearestMainRoad() {
        let ways = [way(1, east: 120, limit: 80, highway: "secondary", name: "Far"),
                    way(2, east: 60, limit: 70, highway: "primary_link", name: "Near"),
                    way(3, east: 40, limit: 30, highway: "residential")]
        let r = SpeedLimitResolver.resolve(ways: ways, at: origin, courseDegrees: nil)
        #expect(r?.limitKmh == 70)
        #expect(r?.isApproximate == true)
        #expect(r?.wayName == "Near")
        #expect(abs((r?.distanceMeters ?? 0) - 60) < 1)
    }

    @Test func residentialAndMissingLimitIgnored() {
        let ways = [way(1, east: 50, limit: 40, highway: "residential"), way(2, east: 60, limit: nil, highway: "primary")]
        #expect(SpeedLimitResolver.resolve(ways: ways, at: origin, courseDegrees: nil) == nil)
    }

    @Test func nothingBeyondFallbackDistance() {
        let ways = [way(1, east: 350, limit: 100, highway: "motorway")]
        #expect(SpeedLimitResolver.resolve(ways: ways, at: origin, courseDegrees: nil) == nil)
    }

    @Test func oldLimitUnchangedForFallbackRoads() {
        let ways = [way(1, east: 60, limit: 70, highway: "primary")]
        #expect(SpeedLimitResolver.limit(ways: ways, at: origin, courseDegrees: nil) == nil)
    }

    @Test func lowLimitReplacedByNearbyMainRoad() {
        let ways = [way(1, east: 10, limit: 40, highway: "residential", name: "Side St"),
                    way(2, east: 100, limit: 70, highway: "primary", name: "Main")]
        let res = SpeedLimitResolver.resolution(ways: ways, at: origin, courseDegrees: nil)
        #expect(res.result?.limitKmh == 70)
        #expect(res.result?.isApproximate == true)
        #expect(res.ignored?.name == "Side St")
        #expect(res.ignored?.limitKmh == 40)
    }

    @Test func lowLimitWithoutMainRoadShowsNothing() {
        let ways = [way(1, east: 10, limit: 40, highway: "residential", name: "Side St"),
                    way(2, east: 100, limit: 50, highway: "primary")]
        let res = SpeedLimitResolver.resolution(ways: ways, at: origin, courseDegrees: nil)
        #expect(res.result == nil)
        #expect(res.ignored?.limitKmh == 40)
        #expect(SpeedLimitResolver.resolve(ways: ways, at: origin, courseDegrees: nil) == nil)
    }

    @Test func lowLimitReplacedByMainRoad225mAway() {
        let ways = [way(1, east: 10, limit: 40, highway: "residential"),
                    way(2, east: 225, limit: 70, highway: "primary")]
        let r = SpeedLimitResolver.resolve(ways: ways, at: origin, courseDegrees: nil)
        #expect(r?.limitKmh == 70)
        #expect(r?.isApproximate == true)
        #expect(SpeedLimitResolver.fallbackRadiusMeters == 300)
        #expect(SpeedLimitResolver.areaCacheMarginMeters > SpeedLimitResolver.fallbackRadiusMeters)
    }

    @Test func sixtyAndEightyUsedDirectly() {
        for lim in [60.0, 80.0] {
            let r = SpeedLimitResolver.resolve(ways: [way(1, east: 10, limit: lim, highway: "residential")],
                                               at: origin, courseDegrees: nil)
            #expect(r?.limitKmh == lim)
            #expect(r?.isApproximate == false)
        }
    }

    @Test func formatterShowsIgnoredRoad() {
        var s = SpeedLimitStatus()
        s.ignoredRoad = SpeedLimitIgnoredRoad(name: "Side St", limitKmh: 40, distanceMeters: 10)
        let text = SpeedLimitStatusFormatter.copyText(s)
        #expect(text.contains("Ignored road: Side St 40 km/h ignored (<60)"))
        #expect(text.contains("Current limit: none (no main road in range)"))
    }

    @Test func formatterShowsApproximateLine() {
        var s = SpeedLimitStatus()
        s.limitKmh = 70; s.limitIsApproximate = true; s.limitWayName = "Jumeirah St"; s.limitDistanceMeters = 62
        let text = SpeedLimitStatusFormatter.copyText(s)
        #expect(text.contains("approximate: nearest main road Jumeirah St, 62 m"))
        s.limitIsApproximate = false
        #expect(!SpeedLimitStatusFormatter.copyText(s).contains("approximate"))
    }
}
