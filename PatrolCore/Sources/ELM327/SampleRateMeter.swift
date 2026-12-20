// SampleRateMeter.swift (WP2). True sample rate over a 5 s sliding window.
import Foundation
import PIDDecoding

public struct SampleRateMeter: Sendable {
    public static let window: TimeInterval = 5

    private var perKey: [MetricKey: [Date]] = [:]
    private var total: [Date] = []
    private var firstRecord: Date?

    public init() {}

    public mutating func record(_ key: MetricKey, at date: Date) {
        if firstRecord == nil { firstRecord = date }
        perKey[key, default: []].append(date)
        total.append(date)
        let cutoff = date.addingTimeInterval(-Self.window)
        perKey[key]?.removeAll { $0 <= cutoff }
        total.removeAll { $0 <= cutoff }
    }

    /// Samples per second over the last 5 s; nil key = total across all keys.
    /// Until 5 s of history exist the elapsed time (at least 1 s) is used, so the figure is not understated.
    public func rate(_ key: MetricKey?, now: Date) -> Double {
        guard let first = firstRecord else { return 0 }
        let cutoff = now.addingTimeInterval(-Self.window)
        let dates = key.map { perKey[$0] ?? [] } ?? total
        let count = dates.filter { $0 > cutoff && $0 <= now }.count
        guard count > 0 else { return 0 }
        let span = Swift.min(Self.window, Swift.max(now.timeIntervalSince(first), 1))
        return Double(count) / span
    }
}
