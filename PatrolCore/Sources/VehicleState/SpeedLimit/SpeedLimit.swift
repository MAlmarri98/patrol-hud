// SpeedLimit.swift. Pure logic for the speed-limit warning (Foundation only).
import Foundation

public struct GeoPoint: Sendable, Equatable, Codable {
    public var lat: Double
    public var lon: Double
    public init(lat: Double, lon: Double) { self.lat = lat; self.lon = lon }
}

public struct SpeedLimitWay: Sendable, Equatable {
    public var id: Int64
    public var maxspeedKmh: Double?
    public var geometry: [GeoPoint]
    public init(id: Int64, maxspeedKmh: Double?, geometry: [GeoPoint]) {
        self.id = id; self.maxspeedKmh = maxspeedKmh; self.geometry = geometry
    }
}

public enum SpeedLimitParser {
    /// "100", "100 km/h", "60 mph" -> km/h (mph rounded to whole km/h). Anything else -> nil.
    public static func parseMaxspeed(_ raw: String) -> Double? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !s.isEmpty else { return nil }
        var digits = ""
        var rest = Substring(s)
        while let ch = rest.first, ch.isASCII, ch.isNumber { digits.append(ch); rest = rest.dropFirst() }
        guard !digits.isEmpty, let value = Double(digits), value > 0 else { return nil }
        let unit = rest.trimmingCharacters(in: .whitespaces)
        switch unit {
        case "", "km/h", "kmh", "kph": return value
        case "mph": return (value * 1.609344).rounded()
        default: return nil
        }
    }
}

public enum OverpassCodec {
    public static func queryBody(minLat: Double, minLon: Double, maxLat: Double, maxLon: Double) -> String {
        let q = "[out:json][timeout:15];way[\"highway\"][\"maxspeed\"](\(minLat),\(minLon),\(maxLat),\(maxLon));out tags geom;"
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return "data=" + (q.addingPercentEncoding(withAllowedCharacters: allowed) ?? q)
    }

    public static func parseWays(_ data: Data) -> [SpeedLimitWay] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let elements = obj["elements"] as? [[String: Any]] else { return [] }
        var out: [SpeedLimitWay] = []
        for e in elements {
            guard (e["type"] as? String) == "way", let idNum = e["id"] as? NSNumber,
                  let geom = e["geometry"] as? [[String: Any]] else { continue }
            let pts: [GeoPoint] = geom.compactMap {
                guard let la = ($0["lat"] as? NSNumber)?.doubleValue,
                      let lo = ($0["lon"] as? NSNumber)?.doubleValue else { return nil }
                return GeoPoint(lat: la, lon: lo)
            }
            guard pts.count >= 2 else { continue }
            let tags = e["tags"] as? [String: Any]
            let limit = (tags?["maxspeed"] as? String).flatMap(SpeedLimitParser.parseMaxspeed)
            out.append(SpeedLimitWay(id: idNum.int64Value, maxspeedKmh: limit, geometry: pts))
        }
        return out
    }

    public static func bbox(around: GeoPoint, radiusMeters: Double)
        -> (minLat: Double, minLon: Double, maxLat: Double, maxLon: Double) {
        let dLat = radiusMeters / 111_320.0
        let c = max(cos(around.lat * .pi / 180), 0.01)
        let dLon = radiusMeters / (111_320.0 * c)
        return (around.lat - dLat, around.lon - dLon, around.lat + dLat, around.lon + dLon)
    }
}

public enum SpeedLimitResolver {
    public static func limit(ways: [SpeedLimitWay], at: GeoPoint, courseDegrees: Double?,
                             maxDistanceMeters: Double = 30) -> Double? {
        let useCourse = (courseDegrees ?? -1) >= 0
        let course = courseDegrees ?? 0
        let mPerDegLat = 111_320.0
        let mPerDegLon = 111_320.0 * cos(at.lat * .pi / 180)
        // Local projection: meters east (x), north (y) relative to `at`.
        func proj(_ p: GeoPoint) -> (Double, Double) { ((p.lon - at.lon) * mPerDegLon, (p.lat - at.lat) * mPerDegLat) }

        var bestAny: (d: Double, limit: Double)?
        var bestMatch: (d: Double, limit: Double)?
        for way in ways {
            guard let lim = way.maxspeedKmh, way.geometry.count >= 2 else { continue }
            for i in 0..<(way.geometry.count - 1) {
                let a = proj(way.geometry[i]), b = proj(way.geometry[i + 1])
                let dx = b.0 - a.0, dy = b.1 - a.1
                let len2 = dx * dx + dy * dy
                var t = len2 > 0 ? (-a.0 * dx - a.1 * dy) / len2 : 0
                t = min(max(t, 0), 1)
                let d = hypot(a.0 + t * dx, a.1 + t * dy)
                guard d <= maxDistanceMeters else { continue }
                if bestAny == nil || d < bestAny!.d { bestAny = (d, lim) }
                if useCourse, len2 > 0 {
                    var bearing = atan2(dx, dy) * 180 / .pi
                    if bearing < 0 { bearing += 360 }
                    var diff = abs(bearing - course).truncatingRemainder(dividingBy: 360)
                    if diff > 180 { diff = 360 - diff }
                    let delta = min(diff, 180 - diff) // bidirectional
                    if delta <= 45, bestMatch == nil || d < bestMatch!.d { bestMatch = (d, lim) }
                }
            }
        }
        return (bestMatch ?? bestAny)?.limit
    }
}

public struct SpeedLimitAlert: Sendable, Equatable {
    public private(set) var isOver: Bool = false
    private let required: Int
    private var streak = 0

    public init(requiredConsecutive: Int = 2) { required = max(1, requiredConsecutive) }

    /// Returns the (debounced) over state.
    @discardableResult
    public mutating func update(speedKmh: Double?, limitKmh: Double?, toleranceKmh: Int, enabled: Bool) -> Bool {
        guard enabled, let s = speedKmh, let l = limitKmh else {
            isOver = false; streak = 0; return false
        }
        let rawOver = s > l + Double(toleranceKmh)
        if rawOver != isOver {
            streak += 1
            if streak >= required { isOver = rawOver; streak = 0 }
        } else {
            streak = 0
        }
        return isOver
    }
}

public struct SpeedLimitAreaCache: Sendable {
    public typealias Box = (minLat: Double, minLon: Double, maxLat: Double, maxLon: Double)
    public var ways: [SpeedLimitWay] = []
    public var covered: Box?
    public init() {}

    public func covers(_ p: GeoPoint, marginMeters: Double = 100) -> Bool {
        guard let c = covered else { return false }
        let dLat = marginMeters / 111_320.0
        let dLon = marginMeters / (111_320.0 * max(cos(p.lat * .pi / 180), 0.01))
        return p.lat >= c.minLat + dLat && p.lat <= c.maxLat - dLat
            && p.lon >= c.minLon + dLon && p.lon <= c.maxLon - dLon
    }

    public mutating func store(ways: [SpeedLimitWay], bbox: Box) {
        self.ways = ways
        covered = bbox
    }
}

public struct RequestThrottle: Sendable {
    private let minInterval: TimeInterval
    private var nextAllowed: Date?
    private var failures = 0

    public init(minInterval: TimeInterval = 10) { self.minInterval = minInterval }

    public mutating func canRequest(now: Date) -> Bool {
        guard let n = nextAllowed else { return true }
        return now >= n
    }

    public mutating func recordSuccess(now: Date) {
        failures = 0
        nextAllowed = now.addingTimeInterval(minInterval)
    }

    public mutating func recordFailure(now: Date) {
        let delay = min(minInterval * pow(2, Double(failures)), 300)
        failures += 1
        nextAllowed = now.addingTimeInterval(delay)
    }
}
