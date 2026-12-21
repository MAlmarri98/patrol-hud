// SpeedLimitStatus.swift. Plain status snapshot of the speed-limit lookup plus pure text formatting
// for the Diagnostics screen and its Copy button (Foundation only).
import Foundation

public enum SpeedLimitInactiveReason: String, Sendable, Equatable {
    case settingOff = "setting off"
    case noSession = "no session running"
    case notVisible = "dashboard/diagnostics not visible"
    case locationDenied = "location permission denied"
}

public enum SpeedLimitPermission: String, Sendable, Equatable {
    case notAsked = "not asked"
    case denied = "denied"
    case whenInUse = "when in use"
    case always = "always"
}

public enum OverpassOutcome: Sendable, Equatable {
    case ok(roads: Int)
    case http(Int)
    case timeout
    case offline
    case failed(String)
    /// 2xx answer that was not valid Overpass JSON (error page, runtime error remark).
    case invalidResponse

    public var text: String {
        switch self {
        case .ok(let n): return "OK, \(n) roads"
        case .http(let c): return "HTTP \(c)"
        case .timeout: return "timeout"
        case .offline: return "offline"
        case .failed(let m): return "failed (\(m))"
        case .invalidResponse: return "invalid response"
        }
    }
}

public struct SpeedLimitNearestRoad: Sendable, Equatable {
    public var name: String?
    public var highway: String?
    public var distanceMeters: Double
    public var rawMaxspeed: String?
    public var withinMatchDistance: Bool
    public init(name: String?, highway: String?, distanceMeters: Double, rawMaxspeed: String?, withinMatchDistance: Bool) {
        self.name = name; self.highway = highway; self.distanceMeters = distanceMeters
        self.rawMaxspeed = rawMaxspeed; self.withinMatchDistance = withinMatchDistance
    }
}

public struct SpeedLimitStatus: Sendable, Equatable {
    public var enabled = true
    public var toleranceKmh = 5
    public var lookupActive = false
    public var inactiveReason: SpeedLimitInactiveReason?
    public var isDemo = false
    public var permission: SpeedLimitPermission = .notAsked
    public var fixAccuracyMeters: Double?
    public var fixDate: Date?
    public var courseDegrees: Double?
    public var requestDate: Date?
    public var requestOutcome: OverpassOutcome?
    public var requestInFlight = false
    public var nextRetryDate: Date?
    public var cachedAreaMeters: Double?
    public var dataSource: SpeedLimitDataSource?
    public var serverErrors: [OverpassServerError] = []
    public var nearest: SpeedLimitNearestRoad?
    public var limitKmh: Double?
    public var limitIsApproximate = false
    public var limitWayName: String?
    public var limitDistanceMeters: Double?
    public var ignoredRoad: SpeedLimitIgnoredRoad?
    public var speedKmh: Double?
    public var speedSource: String?
    public var isOver = false
    public init() {}
}

public enum SpeedLimitStatusFormatter {
    /// (label, value) lines for display and copy. `now` is injected so ages and retries are testable.
    public static func lines(_ s: SpeedLimitStatus, now: Date = Date()) -> [(String, String)] {
        var out: [(String, String)] = []
        out.append(("Feature", s.enabled ? "On, tolerance \(s.toleranceKmh) km/h" : "Off"))
        if s.lookupActive {
            out.append(("Lookup", "Active"))
        } else {
            out.append(("Lookup", "Inactive" + (s.inactiveReason.map { " (\($0.rawValue))" } ?? "")))
        }
        if s.isDemo {
            out.append(("Source", "Demo mode: speed is simulated; the limit uses the device GPS, which does not follow the demo route"))
        }
        out.append(("Location permission", s.permission.rawValue))
        if let d = s.fixDate {
            let acc = s.fixAccuracyMeters.map { String(format: "%.0f m", $0) } ?? "-"
            let course = s.courseDegrees.map { String(format: "%.0f deg", $0) } ?? "-"
            out.append(("Last GPS fix", "accuracy \(acc), age \(Int(max(0, now.timeIntervalSince(d)))) s, course \(course)"))
        } else {
            out.append(("Last GPS fix", "none"))
        }
        out.append(("Overpass request", requestText(s, now: now)))
        if let src = s.dataSource {
            switch src {
            case .bundled(let d): out.append(("Road data source", "built-in UAE data (OSM, \(isoDate(d)))"))
            case .network(let host): out.append(("Road data source", "Overpass server \(host)"))
            case .disk(let d):
                let days = Int(max(0, now.timeIntervalSince(d)) / 86_400)
                out.append(("Road data source", "disk cache, \(days) \(days == 1 ? "day" : "days") old"))
            }
        }
        for e in s.serverErrors { out.append(("Server \(e.host)", e.message)) }
        out.append(("Cached area", s.cachedAreaMeters.map { String(format: "%.0f m across", $0) } ?? "none"))
        if let n = s.nearest {
            let label = n.name ?? n.highway ?? "unnamed road"
            out.append(("Nearest road", label + (n.name != nil ? (n.highway.map { " (\($0))" } ?? "") : "")))
            out.append(("Distance", String(format: "%.0f m, %@ 30 m match", n.distanceMeters, n.withinMatchDistance ? "within" : "outside")))
            out.append(("maxspeed tag", n.rawMaxspeed ?? "none"))
        } else {
            out.append(("Nearest road", "none in cache (roads without a maxspeed tag are not fetched)"))
        }
        out.append(("Speed used", s.speedKmh.map { String(format: "%.0f km/h", $0) + (s.speedSource.map { " (\($0))" } ?? "") } ?? "unknown"))
        if let ig = s.ignoredRoad {
            let name = ig.name ?? "unnamed road"
            out.append(("Ignored road", "\(name) \(Int(ig.limitKmh.rounded())) km/h ignored (<\(Int(SpeedLimitResolver.minimumDisplayedKmh)))"))
        }
        out.append(("Current limit", s.limitKmh.map { String(format: "%.0f km/h", $0) } ?? (s.ignoredRoad != nil ? "none (no main road in range)" : "unknown")))
        if s.limitKmh != nil, s.limitIsApproximate {
            let name = s.limitWayName ?? "unnamed road"
            let dist = s.limitDistanceMeters.map { String(format: "%.0f", $0) } ?? "?"
            out.append(("Limit source", "approximate: nearest main road \(name), \(dist) m"))
        }
        out.append(("Over limit", s.isOver ? "Yes" : "No"))
        return out
    }

    public static func copyText(_ s: SpeedLimitStatus, now: Date = Date()) -> String {
        "Speed limit status\n" + lines(s, now: now).map { "\($0.0): \($0.1)" }.joined(separator: "\n")
    }

    /// yyyy-MM-dd in UTC (no DateFormatter, so the output is locale independent).
    static func isoDate(_ d: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC") ?? .current
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func requestText(_ s: SpeedLimitStatus, now: Date) -> String {
        if case .bundled = s.dataSource, s.requestOutcome == nil, !s.requestInFlight {
            return "not needed (built-in data)"
        }
        var parts: [String] = []
        if s.requestInFlight { parts.append("in flight") }
        if let o = s.requestOutcome {
            parts.append(o.text)
            if let d = s.requestDate { parts.append("\(Int(max(0, now.timeIntervalSince(d)))) s ago") }
        } else if !s.requestInFlight {
            parts.append("none yet")
        }
        var isOK = false
        if case .ok = s.requestOutcome { isOK = true }
        if !isOK, let r = s.nextRetryDate, r > now {
            parts.append("throttled, next retry in \(Int(r.timeIntervalSince(now).rounded(.up))) s")
        }
        return parts.joined(separator: ", ")
    }
}
