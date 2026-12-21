// RoadTileCache.swift. Persistent on-disk cache of speed-limit roads, one JSON file per ~0.01 deg tile
// (Foundation only; directory and clock injected). Entries are reused for 30 days; total size is capped
// and the least recently used tiles are evicted first (file modification date = last use).
import Foundation

public struct RoadTileKey: Sendable, Hashable, Codable {
    public var x: Int // longitude index
    public var y: Int // latitude index
    public init(x: Int, y: Int) { self.x = x; self.y = y }
    public static let size = 0.01
    public init(_ p: GeoPoint) {
        x = Int((p.lon / Self.size).rounded(.down))
        y = Int((p.lat / Self.size).rounded(.down))
    }
}

public struct RoadTileLoad: Sendable {
    public var ways: [SpeedLimitWay]
    /// Fetch time of the oldest tile used (drives the "N days old" diagnostics).
    public var oldestFetch: Date
}

public struct RoadTileCache: Sendable {
    public static let maxAge: TimeInterval = 30 * 86_400
    public static let defaultMaxBytes = 20 * 1024 * 1024

    private struct TileRecord: Codable {
        var fetchedAt: Date
        var ways: [SpeedLimitWay]
    }

    public let directory: URL
    private let clock: @Sendable () -> Date
    private let maxBytes: Int
    private let maxAge: TimeInterval

    public init(directory: URL, maxBytes: Int = RoadTileCache.defaultMaxBytes,
                maxAge: TimeInterval = RoadTileCache.maxAge,
                clock: @escaping @Sendable () -> Date = { Date() }) {
        self.directory = directory
        self.maxBytes = maxBytes
        self.maxAge = maxAge
        self.clock = clock
    }

    // MARK: Geometry

    public static func tiles(for box: (minLat: Double, minLon: Double, maxLat: Double, maxLon: Double)) -> [RoadTileKey] {
        let lo = RoadTileKey(GeoPoint(lat: box.minLat, lon: box.minLon))
        let hi = RoadTileKey(GeoPoint(lat: box.maxLat, lon: box.maxLon))
        var out: [RoadTileKey] = []
        for y in lo.y...hi.y { for x in lo.x...hi.x { out.append(RoadTileKey(x: x, y: y)) } }
        return out
    }

    /// Bounding box of whole tiles (what gets requested from the network so the tiles are complete).
    public static func box(of tiles: [RoadTileKey]) -> (minLat: Double, minLon: Double, maxLat: Double, maxLon: Double) {
        let xs = tiles.map(\.x), ys = tiles.map(\.y)
        let s = RoadTileKey.size
        return (Double(ys.min() ?? 0) * s, Double(xs.min() ?? 0) * s,
                Double((ys.max() ?? 0) + 1) * s, Double((xs.max() ?? 0) + 1) * s)
    }

    static func tiles(of way: SpeedLimitWay) -> Set<RoadTileKey> {
        var out = Set<RoadTileKey>()
        let g = way.geometry
        for p in g { out.insert(RoadTileKey(p)) }
        guard g.count >= 2 else { return out }
        for i in 0..<(g.count - 1) {
            let a = g[i], b = g[i + 1]
            let span = max(abs(b.lat - a.lat), abs(b.lon - a.lon))
            let n = Int((span / 0.002).rounded(.up))
            guard n > 1 else { continue }
            for k in 1..<n {
                let t = Double(k) / Double(n)
                out.insert(RoadTileKey(GeoPoint(lat: a.lat + (b.lat - a.lat) * t, lon: a.lon + (b.lon - a.lon) * t)))
            }
        }
        return out
    }

    // MARK: Storage

    private func url(_ k: RoadTileKey) -> URL { directory.appendingPathComponent("t_\(k.x)_\(k.y).json") }

    /// All tiles present and fresh -> their roads (deduplicated by way id); otherwise nil. Marks tiles as used.
    public func load(tiles: [RoadTileKey]) -> RoadTileLoad? {
        guard !tiles.isEmpty else { return nil }
        let now = clock()
        var ways: [SpeedLimitWay] = []
        var seen = Set<Int64>()
        var oldest = now
        var complete = true
        for k in tiles {
            let u = url(k)
            guard let data = try? Data(contentsOf: u),
                  let rec = try? JSONDecoder().decode(TileRecord.self, from: data) else { complete = false; continue }
            if now.timeIntervalSince(rec.fetchedAt) > maxAge {
                try? FileManager.default.removeItem(at: u)
                complete = false
                continue
            }
            oldest = min(oldest, rec.fetchedAt)
            for w in rec.ways where seen.insert(w.id).inserted { ways.append(w) }
        }
        guard complete else { return nil }
        for k in tiles {
            try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: url(k).path)
        }
        return RoadTileLoad(ways: ways, oldestFetch: oldest)
    }

    /// Writes one file per tile (each with the ways that touch it), then enforces the size cap.
    public func store(ways: [SpeedLimitWay], tiles: [RoadTileKey]) {
        let now = clock()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var byTile: [RoadTileKey: [SpeedLimitWay]] = [:]
        let wanted = Set(tiles)
        for w in ways {
            for k in Self.tiles(of: w) where wanted.contains(k) { byTile[k, default: []].append(w) }
        }
        let encoder = JSONEncoder()
        for k in tiles {
            let rec = TileRecord(fetchedAt: now, ways: byTile[k] ?? [])
            guard let data = try? encoder.encode(rec) else { continue }
            let u = url(k)
            try? data.write(to: u, options: .atomic)
            try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: u.path)
        }
        evict()
    }

    /// Total bytes of cached tiles.
    public func totalBytes() -> Int { entries().reduce(0) { $0 + $1.size } }

    private func entries() -> [(url: URL, size: Int, used: Date)] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return [] }
        return files.filter { $0.pathExtension == "json" }.compactMap { u in
            guard let a = try? fm.attributesOfItem(atPath: u.path) else { return nil }
            let size = (a[.size] as? NSNumber)?.intValue ?? 0
            return (u, size, (a[.modificationDate] as? Date) ?? .distantPast)
        }
    }

    func evict() {
        var list = entries()
        var total = list.reduce(0) { $0 + $1.size }
        guard total > maxBytes else { return }
        list.sort { $0.used != $1.used ? $0.used < $1.used : $0.url.lastPathComponent < $1.url.lastPathComponent }
        for e in list {
            if total <= maxBytes { break }
            try? FileManager.default.removeItem(at: e.url)
            total -= e.size
        }
    }
}
