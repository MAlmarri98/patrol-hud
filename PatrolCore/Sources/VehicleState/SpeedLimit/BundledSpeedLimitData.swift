// BundledSpeedLimitData.swift. Reader for the built-in UAE speed-limit file written by
// scripts/build-speed-limits.py (Foundation only; the format is documented in that script).
// The file is memory-mapped; only the small tile index is parsed up front and tiles are decoded on demand.
// Speed limits (c) OpenStreetMap contributors (ODbL).
import Foundation

public struct BundledSpeedLimitData: Sendable {
    public static let supportedVersion: UInt8 = 1
    private static let headerSize = 24
    private static let indexEntrySize = 16
    private static let coordinateScale = 1e5

    /// Highway class table; must match HIGHWAY_CLASSES in the build script (index 0 = other/unknown).
    static let highwayClasses: [String] = [
        "", "motorway", "trunk", "primary", "secondary", "tertiary", "unclassified", "residential",
        "service", "living_street", "motorway_link", "trunk_link", "primary_link", "secondary_link",
        "tertiary_link", "road",
    ]

    private struct Span: Sendable { var offset: Int; var length: Int }

    /// Date of the OpenStreetMap extract the data was built from.
    public let dataDate: Date
    /// Number of distinct ways in the file (ways that cross tile borders count once).
    public let wayCount: Int
    public let tileCount: Int

    private let data: Data
    private let bodyStart: Int
    private let index: [RoadTileKey: Span]

    /// Maps the file at `url` (no full read). Nil when missing or not a supported file.
    public init?(url: URL) {
        guard let d = try? Data(contentsOf: url, options: .alwaysMapped) else { return nil }
        self.init(data: d)
    }

    public init?(data: Data) {
        let base = data.startIndex
        guard data.count >= Self.headerSize,
              data[base] == 0x50, data[base + 1] == 0x53, data[base + 2] == 0x4C, data[base + 3] == 0x42 // "PSLB"
        else { return nil }
        guard data[base + 4] == Self.supportedVersion else { return nil }
        func u32(_ o: Int) -> UInt32 {
            (0..<4).reduce(UInt32(0)) { $0 | UInt32(data[base + o + $1]) << UInt32(8 * $1) }
        }
        let seconds = (0..<8).reduce(UInt64(0)) { $0 | UInt64(data[base + 8 + $1]) << UInt64(8 * $1) }
        let count = Int(u32(16)), tiles = Int(u32(20))
        let bodyStart = Self.headerSize + tiles * Self.indexEntrySize
        guard tiles >= 0, tiles < 10_000_000, data.count >= bodyStart else { return nil }
        var index: [RoadTileKey: Span] = [:]
        index.reserveCapacity(tiles)
        for i in 0..<tiles {
            let o = Self.headerSize + i * Self.indexEntrySize
            let x = Int(Int32(bitPattern: u32(o))), y = Int(Int32(bitPattern: u32(o + 4)))
            let off = Int(u32(o + 8)), len = Int(u32(o + 12))
            guard bodyStart + off + len <= data.count else { return nil }
            index[RoadTileKey(x: x, y: y)] = Span(offset: bodyStart + off, length: len)
        }
        self.data = data
        self.bodyStart = bodyStart
        self.index = index
        self.dataDate = Date(timeIntervalSince1970: TimeInterval(Int64(bitPattern: seconds)))
        self.wayCount = count
        self.tileCount = tiles
    }

    public func hasTile(_ key: RoadTileKey) -> Bool { index[key] != nil }

    /// Ways of one tile (every way that touches it).
    public func ways(in key: RoadTileKey) -> [SpeedLimitWay] {
        guard let span = index[key] else { return [] }
        let start = data.startIndex + span.offset
        return Self.decodeTile(Array(data[start..<(start + span.length)]))
    }

    /// Ways of all `tiles`, deduplicated by way id (a way crossing tile borders is stored in each tile).
    public func ways(in tiles: [RoadTileKey]) -> [SpeedLimitWay] {
        var out: [SpeedLimitWay] = []
        var seen = Set<Int64>()
        for k in tiles { for w in ways(in: k) where seen.insert(w.id).inserted { out.append(w) } }
        return out
    }

    /// Ways in the tiles covering a `radiusMeters` box around `point`.
    public func ways(around point: GeoPoint, radiusMeters: Double) -> [SpeedLimitWay] {
        ways(in: RoadTileCache.tiles(for: OverpassCodec.bbox(around: point, radiusMeters: radiusMeters)))
    }

    // MARK: Decoding

    private struct Reader {
        let bytes: [UInt8]
        var pos = 0
        init(_ b: [UInt8]) { bytes = b }
        var remaining: Int { bytes.count - pos }

        mutating func byte() -> UInt8? {
            guard pos < bytes.count else { return nil }
            defer { pos += 1 }
            return bytes[pos]
        }

        mutating func varint() -> UInt64? {
            var result: UInt64 = 0
            var shift: UInt64 = 0
            while let b = byte() {
                result |= UInt64(b & 0x7F) << shift
                if b & 0x80 == 0 { return result }
                shift += 7
                if shift > 63 { return nil }
            }
            return nil
        }

        mutating func signed() -> Int? {
            guard let z = varint() else { return nil }
            return Int(Int64(bitPattern: z >> 1) ^ -Int64(bitPattern: z & 1))
        }

        mutating func string(_ n: Int) -> String? {
            guard n >= 0, remaining >= n else { return nil }
            defer { pos += n }
            return String(decoding: bytes[pos..<(pos + n)], as: UTF8.self)
        }
    }

    static func decodeTile(_ bytes: [UInt8]) -> [SpeedLimitWay] {
        var r = Reader(bytes)
        guard let count = r.varint(), count <= UInt64(bytes.count) else { return [] }
        var out: [SpeedLimitWay] = []
        out.reserveCapacity(Int(count))
        for _ in 0..<count {
            guard let id = r.varint(), let speed = r.byte(), let cls = r.byte(),
                  let nameLen = r.varint(), nameLen <= UInt64(r.remaining),
                  let name = r.string(Int(nameLen)),
                  let n = r.varint(), n >= 2, n <= UInt64(r.remaining) else { return out }
            var pts: [GeoPoint] = []
            pts.reserveCapacity(Int(n))
            var la = 0, lo = 0
            for _ in 0..<n {
                guard let dla = r.signed(), let dlo = r.signed() else { return out }
                la += dla; lo += dlo
                pts.append(GeoPoint(lat: Double(la) / coordinateScale, lon: Double(lo) / coordinateScale))
            }
            let highway = Int(cls) < highwayClasses.count && cls != 0 ? highwayClasses[Int(cls)] : nil
            out.append(SpeedLimitWay(id: Int64(bitPattern: id), maxspeedKmh: Double(speed), geometry: pts,
                                     name: name.isEmpty ? nil : name, highway: highway,
                                     rawMaxspeed: String(speed)))
        }
        return out
    }
}
