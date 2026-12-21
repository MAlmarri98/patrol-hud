// RoadLookup.swift. Disk cache first, then the failover Overpass client (Foundation only).
import Foundation

public enum SpeedLimitDataSource: Sendable, Equatable {
    case network(host: String)
    case disk(fetchedAt: Date)
}

public struct RoadLookupResult: Sendable {
    public enum Kind: Sendable {
        case roads([SpeedLimitWay], box: SpeedLimitAreaCache.Box, source: SpeedLimitDataSource)
        case failed(OverpassOutcome)
        case throttled
    }
    public var kind: Kind
    public var errors: [OverpassServerError]
    /// Earliest time another network request is allowed (nil = no restriction).
    public var nextRetry: Date?
}

public struct RoadLookup: Sendable {
    public let client: OverpassClient
    public let cache: RoadTileCache?

    public init(client: OverpassClient, cache: RoadTileCache?) { self.client = client; self.cache = cache }

    public func load(around point: GeoPoint, radiusMeters: Double) async -> RoadLookupResult {
        let tiles = RoadTileCache.tiles(for: OverpassCodec.bbox(around: point, radiusMeters: radiusMeters))
        let box = RoadTileCache.box(of: tiles)
        if let hit = cache?.load(tiles: tiles) {
            return RoadLookupResult(kind: .roads(hit.ways, box: box, source: .disk(fetchedAt: hit.oldestFetch)),
                                    errors: [], nextRetry: nil)
        }
        let body = OverpassCodec.queryBody(minLat: box.minLat, minLon: box.minLon, maxLat: box.maxLat, maxLon: box.maxLon)
        let r = await client.request(body: Data(body.utf8))
        switch r.kind {
        case .data(let data, let host):
            let ways = OverpassCodec.parseWays(data)
            cache?.store(ways: ways, tiles: tiles)
            return RoadLookupResult(kind: .roads(ways, box: box, source: .network(host: host)),
                                    errors: r.errors, nextRetry: r.nextRetry)
        case .failed(let o):
            return RoadLookupResult(kind: .failed(o), errors: r.errors, nextRetry: r.nextRetry)
        case .throttled:
            return RoadLookupResult(kind: .throttled, errors: r.errors, nextRetry: r.nextRetry)
        }
    }
}
