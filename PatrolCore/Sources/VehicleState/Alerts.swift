// Alerts.swift (WP3). Threshold rules, debounce and hysteresis.
import Foundation
import PIDDecoding
import ELM327

public struct ThresholdRule: Identifiable, Sendable, Codable, Equatable {
    public var id: UUID
    public var metric: MetricKey
    public var warnAbove: Double?
    public var critAbove: Double?
    public var warnBelow: Double?
    public var critBelow: Double?
    public var requiresEngineRunning: Bool
    public var hysteresis: Double
    /// UI labels it: "Generic default, not a Nissan specification".
    public var isGenericDefault: Bool

    public init(id: UUID = UUID(), metric: MetricKey, warnAbove: Double? = nil, critAbove: Double? = nil,
                warnBelow: Double? = nil, critBelow: Double? = nil, requiresEngineRunning: Bool = false,
                hysteresis: Double = 0, isGenericDefault: Bool = false) {
        self.id = id
        self.metric = metric
        self.warnAbove = warnAbove
        self.critAbove = critAbove
        self.warnBelow = warnBelow
        self.critBelow = critBelow
        self.requiresEngineRunning = requiresEngineRunning
        self.hysteresis = hysteresis
        self.isGenericDefault = isGenericDefault
    }
}

public struct AlertSettings: Sendable, Codable, Equatable {
    public var rules: [ThresholdRule]
    /// Consecutive samples needed to raise (and, inside hysteresis, to clear). Default 3.
    public var consecutiveSamples: Int
    /// Re-notify cooldown. Default 5 min.
    public var renotifyAfter: Duration

    public init(rules: [ThresholdRule], consecutiveSamples: Int = 3, renotifyAfter: Duration = .seconds(300)) {
        self.rules = rules
        self.consecutiveSamples = consecutiveSamples
        self.renotifyAfter = renotifyAfter
    }

    /// Stable rule ids so persisted settings and active alerts stay matched.
    public static let coolantRuleID = UUID(uuidString: "00000000-0000-0000-0000-0000000000C1")!
    public static let voltageRuleID = UUID(uuidString: "00000000-0000-0000-0000-0000000000B1")!

    /// Generic defaults, not Nissan specifications.
    public static let defaults = AlertSettings(rules: [
        ThresholdRule(id: AlertSettings.coolantRuleID, metric: .standard(.coolant), warnAbove: 105, critAbove: 112,
                      requiresEngineRunning: false, hysteresis: 2, isGenericDefault: true),
        ThresholdRule(id: AlertSettings.voltageRuleID, metric: .standard(.voltage), warnAbove: 15.0, warnBelow: 13.0,
                      requiresEngineRunning: true, hysteresis: 0.2, isGenericDefault: true),
    ])
}

public struct ActiveAlert: Sendable, Codable, Equatable, Identifiable {
    /// The rule id.
    public var id: UUID
    public var metric: MetricKey
    public var level: AlertLevel
    public var value: Double
    public var since: Date

    public init(id: UUID, metric: MetricKey, level: AlertLevel, value: Double, since: Date) {
        self.id = id
        self.metric = metric
        self.level = level
        self.value = value
        self.since = since
    }
}

public enum AlertTransition: Sendable, Equatable {
    case raised(ActiveAlert)
    case escalated(ActiveAlert)
    case cleared(UUID)
}

public struct AlertEngine: Sendable {
    /// Per-rule debounce counters.
    private struct Counters: Sendable {
        var beyondWarn = 0      // consecutive samples at warning level or worse
        var beyondCrit = 0      // consecutive samples at critical level
        var inside = 0          // consecutive samples inside the clear band (threshold -/+ hysteresis)
    }

    private var settings: AlertSettings
    private var activeByRule: [UUID: ActiveAlert] = [:]
    private var counters: [UUID: Counters] = [:]

    public init(settings: AlertSettings) {
        self.settings = settings
    }

    public var currentSettings: AlertSettings { settings }

    /// Applies edited thresholds. Alerts of removed rules clear; counters of changed rules restart.
    /// Alerts of changed rules stay active until the new thresholds clear them.
    public mutating func update(settings newSettings: AlertSettings) -> [AlertTransition] {
        let oldByID = Dictionary(settings.rules.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let newByID = Dictionary(newSettings.rules.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        settings = newSettings
        var out: [AlertTransition] = []
        let removed = activeByRule.values.filter { newByID[$0.id] == nil }.sorted { $0.since < $1.since }
        for alert in removed {
            activeByRule[alert.id] = nil
            out.append(.cleared(alert.id))
        }
        for id in Array(counters.keys) where newByID[id] == nil || newByID[id] != oldByID[id] {
            counters[id] = nil
        }
        return out
    }

    /// Engine status changed without a sample: clears running-only alerts once the engine is not running.
    public mutating func engineChanged(_ engine: EngineStatus) -> [AlertTransition] {
        guard engine != .running else { return [] }
        var out: [AlertTransition] = []
        for rule in settings.rules where rule.requiresEngineRunning {
            counters[rule.id] = nil
            if activeByRule.removeValue(forKey: rule.id) != nil { out.append(.cleared(rule.id)) }
        }
        return out
    }

    /// N consecutive samples beyond a threshold raise; N samples inside (threshold -/+ hysteresis) clear.
    /// A warning escalates to critical after N consecutive critical samples. An active alert keeps its
    /// highest level until it clears. Running-only rules are ignored (and cleared) unless the engine runs.
    public mutating func evaluate(_ s: Sample, engine: EngineStatus) -> [AlertTransition] {
        guard s.value.isFinite else { return [] }
        let n = max(1, settings.consecutiveSamples)
        var out: [AlertTransition] = []
        for rule in settings.rules where rule.metric == s.key {
            if rule.requiresEngineRunning && engine != .running {
                counters[rule.id] = nil
                if activeByRule.removeValue(forKey: rule.id) != nil { out.append(.cleared(rule.id)) }
                continue
            }
            var c = counters[rule.id] ?? Counters()
            let level = Self.level(of: s.value, rule: rule)
            c.beyondWarn = level >= .warning ? c.beyondWarn + 1 : 0
            c.beyondCrit = level >= .critical ? c.beyondCrit + 1 : 0
            c.inside = Self.isInsideClearBand(s.value, rule: rule) ? c.inside + 1 : 0

            if var active = activeByRule[rule.id] {
                if c.inside >= n {
                    activeByRule[rule.id] = nil
                    c = Counters()
                    out.append(.cleared(rule.id))
                } else {
                    active.value = s.value
                    if active.level < .critical && c.beyondCrit >= n {
                        active.level = .critical
                        activeByRule[rule.id] = active
                        out.append(.escalated(active))
                    } else {
                        activeByRule[rule.id] = active
                    }
                }
            } else if c.beyondWarn >= n {
                let raisedLevel: AlertLevel = c.beyondCrit >= n ? .critical : .warning
                let alert = ActiveAlert(id: rule.id, metric: rule.metric, level: raisedLevel, value: s.value,
                                        since: s.date)
                activeByRule[rule.id] = alert
                c.inside = 0
                out.append(.raised(alert))
            }
            counters[rule.id] = c
        }
        return out
    }

    public var active: [ActiveAlert] {
        activeByRule.values.sorted { $0.since < $1.since }
    }

    public var maxLevel: AlertLevel {
        activeByRule.values.map(\.level).max() ?? .none
    }

    /// Instantaneous level of one value against a rule (no debounce).
    public static func level(of v: Double, rule: ThresholdRule) -> AlertLevel {
        if let t = rule.critAbove, v > t { return .critical }
        if let t = rule.critBelow, v < t { return .critical }
        if let t = rule.warnAbove, v > t { return .warning }
        if let t = rule.warnBelow, v < t { return .warning }
        return .none
    }

    /// True when `v` is at least `hysteresis` inside every threshold of the rule.
    public static func isInsideClearBand(_ v: Double, rule: ThresholdRule) -> Bool {
        let h = max(0, rule.hysteresis)
        // The lowest "above" threshold and the highest "below" threshold bound the normal band.
        let above = [rule.warnAbove, rule.critAbove].compactMap { $0 }.min()
        let below = [rule.warnBelow, rule.critBelow].compactMap { $0 }.max()
        if let a = above, v > a - h { return false }
        if let b = below, v < b + h { return false }
        return true
    }
}

/// Re-notify cooldown for user notifications (AlertSettings.renotifyAfter, default 5 min).
/// `raised`: notifies unless the same rule notified within the cooldown (flapping alerts stay quiet).
/// `escalated`: always notifies. `cleared`: never notifies (and does not reset the cooldown).
public struct RenotifyGate: Sendable {
    private let cooldown: Duration
    private var lastNotified: [UUID: Date] = [:]

    public init(cooldown: Duration) {
        self.cooldown = cooldown
    }

    public mutating func shouldNotify(_ t: AlertTransition, now: Date) -> Bool {
        switch t {
        case .cleared:
            return false
        case .escalated(let a):
            lastNotified[a.id] = now
            return true
        case .raised(let a):
            if let last = lastNotified[a.id] {
                let elapsed = now.timeIntervalSince(last)
                if elapsed >= 0 && elapsed < cooldown.timeInterval { return false }
            }
            lastNotified[a.id] = now
            return true
        }
    }
}
