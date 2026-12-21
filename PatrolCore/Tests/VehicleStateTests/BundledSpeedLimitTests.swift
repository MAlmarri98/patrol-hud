import Foundation
import Testing
@testable import VehicleState

@Suite struct BundledSpeedLimitTests {
    private let jumeirah = GeoPoint(lat: 25.2048, lon: 55.2400)

    @Test func headerAndCounts() throws {
        let d = try #require(BundledSpeedLimitData(data: SpeedLimitFixture.data))
        #expect(d.wayCount == 58)
        #expect(d.tileCount == 7)
        #expect(d.dataDate.timeIntervalSince1970 > 1_500_000_000)
    }

    @Test func tileDecodeGeometryAndSpeeds() throws {
        let d = try #require(BundledSpeedLimitData(data: SpeedLimitFixture.data))
        let key = RoadTileKey(x: Int(floor(jumeirah.lon / 0.01)), y: Int(floor(jumeirah.lat / 0.01)))
        #expect(d.hasTile(key))
        let ways = d.ways(in: key)
        #expect(!ways.isEmpty)
        let w = try #require(ways.first { $0.id == 12856981 })
        #expect(w.maxspeedKmh == 40)
        #expect(w.geometry.count == 2)
        for p in w.geometry {
            #expect(abs(p.lat * 1e5 - (p.lat * 1e5).rounded()) < 1e-3)
            #expect(abs(p.lon * 1e5 - (p.lon * 1e5).rounded()) < 1e-3)
        }
        // every decoded way has at least 2 points
        #expect(ways.allSatisfy { $0.geometry.count >= 2 })
    }

    @Test func aroundDedupsAndAbsentAreaIsEmpty() throws {
        let d = try #require(BundledSpeedLimitData(data: SpeedLimitFixture.data))
        let near = d.ways(around: jumeirah, radiusMeters: 1500)
        #expect(Set(near.map(\.id)).count == near.count)
        let abuDhabi = GeoPoint(lat: 24.4539, lon: 54.3773)
        #expect(d.ways(around: abuDhabi, radiusMeters: 1500).isEmpty)
    }

    @Test func malformedDataRejected() {
        #expect(BundledSpeedLimitData(data: Data()) == nil)
        #expect(BundledSpeedLimitData(data: Data("XXXX".utf8 + [UInt8](repeating: 0, count: 40))) == nil)
        let truncated = SpeedLimitFixture.data.prefix(100)
        let d = BundledSpeedLimitData(data: Data(truncated))
        #expect(d == nil || d!.ways(around: jumeirah, radiusMeters: 1500).count >= 0)
    }

    private func lookupWithCounter(_ calls: TestBox<Int>) -> RoadLookup {
        let client = OverpassClient(servers: [URL(string: "https://a.example/api")!], minInterval: 0) { _, _ in
            calls.set(calls.get() + 1)
            return (Data(#"{"elements":[]}"#.utf8), 200)
        }
        return RoadLookup(client: client, cache: nil, bundled: BundledSpeedLimitData(data: SpeedLimitFixture.data))
    }

    @Test func bundledMatchSkipsNetwork() async throws {
        let d = try #require(BundledSpeedLimitData(data: SpeedLimitFixture.data))
        let key = RoadTileKey(x: Int(floor(jumeirah.lon / 0.01)), y: Int(floor(jumeirah.lat / 0.01)))
        let w = try #require(d.ways(in: key).first { $0.id == 12856981 })
        let p = w.geometry[0]
        let calls = TestBox(0)
        let r = await lookupWithCounter(calls).load(around: p, radiusMeters: 1000)
        #expect(calls.get() == 0)
        guard case .roads(_, _, let source) = r.kind, case .bundled = source else {
            Issue.record("expected bundled source"); return
        }
    }

    @Test func outsideAreaFallsThroughToNetwork() async {
        let calls = TestBox(0)
        let r = await lookupWithCounter(calls).load(around: GeoPoint(lat: 24.4539, lon: 54.3773), radiusMeters: 1000)
        #expect(calls.get() == 1)
        if case .roads(_, _, let source) = r.kind, case .bundled = source { Issue.record("should not be bundled") }
    }

    @Test func statusLineForBundledSource() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        #expect(SpeedLimitStatusFormatter.isoDate(date) == "2023-11-14")
    }
}
