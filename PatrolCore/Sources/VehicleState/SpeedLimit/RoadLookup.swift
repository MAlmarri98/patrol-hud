// RoadLookup.swift. Built-in UAE data first, then the disk cache, then the failover Overpass client
// (Foundation only).
import Foundation

public enum SpeedLimitDataSource: Sendable, Equatable {
    case network(host: String)
    case disk(fetchedAt: Date)
    /// Built-in UAE data (OpenStreetMap extract of `dataDate`); no network involved.
    case bundled(dataDate: Date)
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
    public let bundled: BundledSpeedLimitData?

    public init(client: OverpassClient, cache: RoadTileCache?, bundled: BundledSpeedLimitData? = nil) {
        self.client = client; self.cache = cache; self.bundled = bundled
    }

    public func load(around point: GeoPoint, radiusMeters: Double) async -> RoadLookupResult {
        let tiles = RoadTileCache.tiles(for: OverpassCodec.bbox(around: point, radiusMeters: radiusMeters))
        let box = RoadTileCache.box(of: tiles)
        // 1. Built-in data. Used only when it yields a limit here (exact match, nearby main road, or a road whose low limit is ignored);
        //    otherwise (outside the UAE data, or a road without a numeric maxspeed) fall through.
        if let bundled {
            let ways = bundled.ways(in: tiles)
            let r = SpeedLimitResolver.resolution(ways: ways, at: point, courseDegrees: nil)
            if r.result != nil || r.ignored != nil {
                return RoadLookupResult(kind: .roads(ways, box: box, source: .bundled(dataDate: bundled.dataDate)),
                                        errors: [], nextRetry: nil)
            }
        }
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
