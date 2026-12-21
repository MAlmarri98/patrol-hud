import Foundation
import Testing
@testable import VehicleState

/// Thread-safe mutable box for the injected clock and scripted server responses.
final class TestBox<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T
    init(_ v: T) { value = v }
    func get() -> T { lock.lock(); defer { lock.unlock() }; return value }
    func set(_ v: T) { lock.lock(); value = v; lock.unlock() }
}

private let validJSON = Data(#"{"elements":[{"type":"way","id":7,"tags":{"highway":"primary","maxspeed":"70"},"geometry":[{"lat":25.0,"lon":55.0},{"lat":25.001,"lon":55.0}]}]}"#.utf8)
private let xhtml = Data("<?xml version=\"1.0\"?><!DOCTYPE html><html><body>Too busy</body></html>".utf8)
private let runtimeError = Data(#"{"elements":[],"remark":"runtime error: Query timed out"}"#.utf8)

private let serverA = URL(string: "https://a.example/api")!
private let serverB = URL(string: "https://b.example/api")!
private let serverC = URL(string: "https://c.example/api")!

private enum Reply: Sendable { case ok(Data), status(Int), fail(OverpassFetchError) }

private func makeClient(_ replies: TestBox<[String: Reply]>, calls: TestBox<[String]>, clock: TestBox<Date>) -> OverpassClient {
    OverpassClient(servers: [serverA, serverB, serverC], minInterval: 10, clock: { clock.get() }) { url, _ in
        calls.set(calls.get() + [url.host ?? ""])
        switch replies.get()[url.host ?? ""] ?? .fail(.timeout) {
        case .ok(let d): return (d, 200)
        case .status(let c): return (Data(), c)
        case .fail(let e): throw e
        }
    }
}

@Suite struct OverpassCodecValidateTests {
    @Test func validation() {
        #expect(OverpassCodec.validate(validJSON))
        #expect(OverpassCodec.validate(Data(#"{"elements":[]}"#.utf8)))
        #expect(!OverpassCodec.validate(xhtml))
        #expect(!OverpassCodec.validate(runtimeError))
        #expect(!OverpassCodec.validate(Data(#"{"version":0.6}"#.utf8)))
        #expect(!OverpassCodec.validate(Data()))
    }

    @Test func wayCodableRoundTripAndBackwardsCompatible() throws {
        let w = SpeedLimitWay(id: 5, maxspeedKmh: 80, geometry: [GeoPoint(lat: 1, lon: 2), GeoPoint(lat: 3, lon: 4)], name: "X")
        let back = try JSONDecoder().decode(SpeedLimitWay.self, from: JSONEncoder().encode(w))
        #expect(back == w)
        let old = Data(#"{"id":1,"geometry":[{"lat":1,"lon":2}]}"#.utf8)
        let decoded = try JSONDecoder().decode(SpeedLimitWay.self, from: old)
        #expect(decoded.maxspeedKmh == nil && decoded.name == nil)
    }
}

@Suite struct OverpassClientTests {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    @Test func failoverOrderAndInvalidBodiesAreFailures() async {
        let replies = TestBox<[String: Reply]>(["a.example": .status(502), "b.example": .ok(xhtml), "c.example": .ok(validJSON)])
        let calls = TestBox<[String]>([])
        let client = makeClient(replies, calls: calls, clock: TestBox(t0))
        let r = await client.request(body: Data())
        #expect(calls.get() == ["a.example", "b.example", "c.example"])
        guard case .data(_, let host) = r.kind else { Issue.record("expected data"); return }
        #expect(host == "c.example")
        #expect(r.errors.map(\.host) == ["a.example", "b.example"])
        #expect(r.errors[0].message == "HTTP 502")
        #expect(r.errors[1].message.hasPrefix("invalid response"))
    }

    @Test func runtimeErrorRemarkIsFailure() async {
        let replies = TestBox<[String: Reply]>(["a.example": .ok(runtimeError), "b.example": .ok(validJSON)])
        let calls = TestBox<[String]>([])
        let client = makeClient(replies, calls: calls, clock: TestBox(t0))
        let r = await client.request(body: Data())
        #expect(calls.get() == ["a.example", "b.example"])
        guard case .data(_, let host) = r.kind else { Issue.record("expected data"); return }
        #expect(host == "b.example")
    }

    @Test func stickyAndPerServerBackoff() async {
        let replies = TestBox<[String: Reply]>(["a.example": .fail(.timeout), "b.example": .ok(validJSON), "c.example": .ok(validJSON)])
        let calls = TestBox<[String]>([])
        let clock = TestBox(t0)
        let client = makeClient(replies, calls: calls, clock: clock)
        _ = await client.request(body: Data())
        #expect(calls.get() == ["a.example", "b.example"])
        #expect(await client.preferredHost == "b.example")

        // Next request after the global 10 s: sticky B first; A is not even tried when B works.
        calls.set([])
        clock.set(t0.addingTimeInterval(11))
        _ = await client.request(body: Data())
        #expect(calls.get() == ["b.example"])

        // B fails now: A is out of backoff by t0+21 (10 s after its failure at t0), so order is B, A, C.
        replies.set(["a.example": .ok(validJSON), "b.example": .status(503), "c.example": .ok(validJSON)])
        calls.set([])
        clock.set(t0.addingTimeInterval(25))
        let r = await client.request(body: Data())
        #expect(calls.get() == ["b.example", "a.example"])
        guard case .data(_, let host) = r.kind else { Issue.record("expected data"); return }
        #expect(host == "a.example")
        #expect(await client.preferredHost == "a.example")
    }

    @Test func failedServerIsSkippedDuringItsBackoff() async {
        let replies = TestBox<[String: Reply]>(["a.example": .fail(.timeout), "b.example": .ok(validJSON), "c.example": .ok(validJSON)])
        let calls = TestBox<[String]>([])
        let clock = TestBox(t0)
        let client = makeClient(replies, calls: calls, clock: clock)
        _ = await client.request(body: Data())            // A fails at t0 -> backoff until t0+10
        replies.set(["a.example": .ok(validJSON), "b.example": .status(500), "c.example": .ok(validJSON)])
        calls.set([])
        clock.set(t0.addingTimeInterval(10.5))             // global ok, A free again, B fails
        _ = await client.request(body: Data())
        #expect(calls.get() == ["b.example", "a.example"])

        // A failed once more? No, A succeeded. Make everything fail and check exponential per-server backoff.
        replies.set([:])                                   // all time out
        calls.set([])
        clock.set(t0.addingTimeInterval(30))
        let r1 = await client.request(body: Data())
        #expect(calls.get().count == 3)
        guard case .failed(.timeout) = r1.kind else { Issue.record("expected timeout failure"); return }
        // Immediately again: every server is backing off, nothing is sent.
        calls.set([])
        let r2 = await client.request(body: Data())
        #expect(calls.get().isEmpty)
        guard case .throttled = r2.kind else { Issue.record("expected throttled"); return }
        #expect(r2.nextRetry != nil)
        // B and C had one earlier failure (B at 10.5, C never) so delays differ per server.
        clock.set(t0.addingTimeInterval(41))
        calls.set([])
        _ = await client.request(body: Data())
        #expect(!calls.get().isEmpty)
    }

    @Test func globalIntervalAfterSuccess() async {
        let replies = TestBox<[String: Reply]>(["a.example": .ok(validJSON)])
        let calls = TestBox<[String]>([])
        let clock = TestBox(t0)
        let client = makeClient(replies, calls: calls, clock: clock)
        _ = await client.request(body: Data())
        calls.set([])
        clock.set(t0.addingTimeInterval(5))
        let r = await client.request(body: Data())
        guard case .throttled = r.kind else { Issue.record("expected throttled"); return }
        #expect(calls.get().isEmpty)
        #expect(r.nextRetry == t0.addingTimeInterval(10))
    }
}

@Suite struct RoadTileCacheTests {
    private let t0 = Date(timeIntervalSince1970: 2_000_000)
    private func tempDir() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("patrol-tiles-\(UUID().uuidString)", isDirectory: true)
    }
    private func way(_ id: Int64, lat: Double = 25.005, lon: Double = 55.005, pad: Int = 0) -> SpeedLimitWay {
        SpeedLimitWay(id: id, maxspeedKmh: 70, geometry: [GeoPoint(lat: lat, lon: lon), GeoPoint(lat: lat + 0.0005, lon: lon)],
                      name: String(repeating: "x", count: pad))
    }

    @Test func hitExpiryAndDedup() {
        let dir = tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let clock = TestBox(t0)
        let cache = RoadTileCache(directory: dir, clock: { clock.get() })
        let box = OverpassCodec.bbox(around: GeoPoint(lat: 25.0095, lon: 55.0095), radiusMeters: 500)
        let tiles = RoadTileCache.tiles(for: box)
        #expect(tiles.count == 4)
        #expect(cache.load(tiles: tiles) == nil)
        // A way spanning two tiles is stored in both and returned once.
        let span = SpeedLimitWay(id: 9, maxspeedKmh: 80, geometry: [GeoPoint(lat: 25.005, lon: 55.005), GeoPoint(lat: 25.015, lon: 55.005)])
        cache.store(ways: [span, way(1)], tiles: tiles)
        clock.set(t0.addingTimeInterval(29 * 86_400))
        let hit = cache.load(tiles: tiles)
        #expect(hit?.ways.map(\.id).sorted() == [1, 9])
        #expect(hit?.oldestFetch == t0)
        clock.set(t0.addingTimeInterval(31 * 86_400))
        #expect(cache.load(tiles: tiles) == nil)
        #expect(cache.totalBytes() == 0) // expired tiles are removed
    }

    @Test func partialCoverageIsAMiss() {
        let dir = tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let cache = RoadTileCache(directory: dir, clock: { Date(timeIntervalSince1970: 2_000_000) })
        let a = RoadTileKey(x: 5500, y: 2500), b = RoadTileKey(x: 5501, y: 2500)
        cache.store(ways: [], tiles: [a])
        #expect(cache.load(tiles: [a]) != nil)
        #expect(cache.load(tiles: [a, b]) == nil)
    }

    @Test func lruEvictionAndSizeCap() {
        let dir = tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let clock = TestBox(t0)
        let one = RoadTileKey(x: 5500, y: 2500), two = RoadTileKey(x: 5600, y: 2500), three = RoadTileKey(x: 5700, y: 2500)
        func w(_ k: RoadTileKey, _ id: Int64) -> SpeedLimitWay {
            way(id, lat: Double(k.y) * 0.01 + 0.005, lon: Double(k.x) * 0.01 + 0.005, pad: 2000)
        }
        // Measure one file, then cap at two files.
        let probe = RoadTileCache(directory: dir, clock: { clock.get() })
        probe.store(ways: [w(one, 1)], tiles: [one])
        let size = probe.totalBytes()
        try? FileManager.default.removeItem(at: dir)
        let cache = RoadTileCache(directory: dir, maxBytes: size * 2 + size / 2, clock: { clock.get() })
        cache.store(ways: [w(one, 1)], tiles: [one])
        clock.set(t0.addingTimeInterval(10))
        cache.store(ways: [w(two, 2)], tiles: [two])
        clock.set(t0.addingTimeInterval(20))
        #expect(cache.load(tiles: [one]) != nil)              // touch `one`: `two` is now the least recently used
        clock.set(t0.addingTimeInterval(30))
        cache.store(ways: [w(three, 3)], tiles: [three])       // over the cap -> evict `two`
        #expect(cache.totalBytes() <= size * 2 + size / 2)
        #expect(cache.load(tiles: [one]) != nil)
        #expect(cache.load(tiles: [three]) != nil)
        #expect(cache.load(tiles: [two]) == nil)
    }
}

@Suite struct RoadLookupTests {
    @Test func diskBeforeNetworkThenNetworkOnMiss() async {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("patrol-lookup-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let t0 = Date(timeIntervalSince1970: 3_000_000)
        let clock = TestBox(t0)
        let calls = TestBox<[String]>([])
        let replies = TestBox<[String: Reply]>(["a.example": .ok(validJSON)])
        let client = makeClient(replies, calls: calls, clock: clock)
        let lookup = RoadLookup(client: client, cache: RoadTileCache(directory: dir, clock: { clock.get() }))
        let p = GeoPoint(lat: 25.0005, lon: 55.0)

        let first = await lookup.load(around: p, radiusMeters: 500)
        guard case .roads(let ways, _, .network(let host)) = first.kind else { Issue.record("expected network roads"); return }
        #expect(ways.count == 1 && host == "a.example")

        // Same area 3 days later: served from disk, no network call, even when all servers fail.
        replies.set([:])
        calls.set([])
        clock.set(t0.addingTimeInterval(3 * 86_400))
        let second = await lookup.load(around: p, radiusMeters: 500)
        guard case .roads(let again, _, .disk(let fetched)) = second.kind else { Issue.record("expected disk roads"); return }
        #expect(again.count == 1 && fetched == t0)
        #expect(calls.get().isEmpty)
    }
}

@Suite struct SpeedLimitSourceFormatterTests {
    @Test func sourceAndServerErrorLines() {
        let now = Date(timeIntervalSince1970: 10_000_000)
        var s = SpeedLimitStatus()
        s.dataSource = .network(host: "overpass.private.coffee")
        s.serverErrors = [OverpassServerError(host: "overpass-api.de", message: "HTTP 502")]
        s.requestOutcome = .invalidResponse; s.requestDate = now.addingTimeInterval(-4)
        var text = SpeedLimitStatusFormatter.copyText(s, now: now)
        #expect(text.contains("Road data source: Overpass server overpass.private.coffee"))
        #expect(text.contains("Server overpass-api.de: HTTP 502"))
        #expect(text.contains("Overpass request: invalid response, 4 s ago"))

        s.dataSource = .disk(fetchedAt: now.addingTimeInterval(-3 * 86_400 - 100))
        text = SpeedLimitStatusFormatter.copyText(s, now: now)
        #expect(text.contains("Road data source: disk cache, 3 days old"))
        s.dataSource = .disk(fetchedAt: now.addingTimeInterval(-86_400 - 5))
        #expect(SpeedLimitStatusFormatter.copyText(s, now: now).contains("disk cache, 1 day old"))
    }
}
