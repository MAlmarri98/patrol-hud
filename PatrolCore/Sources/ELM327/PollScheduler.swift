// PollScheduler.swift (WP2). Deadline-based, deterministic polling order.
import Foundation
import PIDDecoding

public struct PollItem: Sendable, Equatable {
    public let key: MetricKey
    public let command: String
    public let header: String?
    public let pollClass: PollClass

    public init(key: MetricKey, command: String, header: String? = nil, pollClass: PollClass) {
        self.key = key
        self.command = command
        self.header = header
        self.pollClass = pollClass
    }
}

/// Intervals: fast = every free slot, medium 0.5 s, slow 3 s, verySlow 5 s.
/// Rule: a fast item gets at least every other slot; otherwise the most overdue slower item.
/// Expected ratio at ~5 req/s: rpm >= 2x speed >= slow.
public struct PollScheduler: Sendable {
    private var items: [PollItem]
    private var last: [MetricKey: Date] = [:]
    private var lastWasFast = false
    /// Poll this value in every slot (acceleration test), except one coolant read every `focusCoolantInterval`
    /// so the overheat alert keeps working. Ignored when it is not among the items.
    public var focus: MetricKey?
    /// Seconds between coolant reads while a test is on (OBD-II and Consult II).
    public static let focusCoolantInterval: TimeInterval = 5

    /// Only supported/enabled items; never unsupported ones.
    public init(items: [PollItem]) {
        self.items = items
    }

    public var isEmpty: Bool { items.isEmpty }

    static func interval(_ pollClass: PollClass) -> TimeInterval {
        switch pollClass {
        case .fast: 0
        case .medium: 0.5
        case .slow: 3
        case .verySlow: 5
        }
    }

    static func focusCoolantDue(last: Date?, now: Date) -> Bool {
        guard let last else { return true }
        return now.timeIntervalSince(last) >= focusCoolantInterval
    }

    public mutating func remove(_ key: MetricKey) {
        items.removeAll { $0.key == key }
        last[key] = nil
    }

    /// nil only when there are no items.
    public mutating func next(now: Date) -> PollItem? {
        guard !items.isEmpty else { return nil }
        if let focus, let item = items.first(where: { $0.key == focus }) {
            if let coolant = items.first(where: { $0.key == .standard(.coolant) }),
               Self.focusCoolantDue(last: last[coolant.key], now: now) { return coolant }
            return item
        }
        let fast = items.filter { $0.pollClass == .fast }
        let slower = items.filter { $0.pollClass != .fast }

        if !fast.isEmpty, !lastWasFast || slower.isEmpty {
            return oldest(fast)
        }
        if let due = mostOverdue(slower, now: now, onlyDue: true) { return due }
        if !fast.isEmpty { return oldest(fast) }
        return mostOverdue(slower, now: now, onlyDue: false)
    }

    public mutating func didComplete(_ item: PollItem, at date: Date) {
        last[item.key] = date
        lastWasFast = item.pollClass == .fast
    }

    private func oldest(_ candidates: [PollItem]) -> PollItem? {
        var best: PollItem?
        var bestDate = Date.distantFuture
        for item in candidates {
            let date = last[item.key] ?? .distantPast
            if best == nil || date < bestDate {
                best = item
                bestDate = date
            }
        }
        return best
    }

    private func mostOverdue(_ candidates: [PollItem], now: Date, onlyDue: Bool) -> PollItem? {
        var best: PollItem?
        var bestScore = -Double.infinity
        for item in candidates {
            let score: Double
            if let date = last[item.key] {
                score = now.timeIntervalSince(date) / Self.interval(item.pollClass)
            } else {
                score = .infinity
            }
            if onlyDue, score < 1 { continue }
            if best == nil || score > bestScore {
                best = item
                bestScore = score
            }
        }
        return best
    }
}
