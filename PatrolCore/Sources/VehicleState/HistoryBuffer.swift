// HistoryBuffer.swift. In-memory history for page 2 graphs (PLAN 11.6). Only real values, never interpolated.
import Foundation
import PIDDecoding
import ELM327

public struct HistoryPoint: Sendable, Equatable {
    public let date: Date
    public let value: Double
    /// Points with different segments must not be joined by a line.
    public let segment: Int

    public init(date: Date, value: Double, segment: Int) {
        self.date = date
        self.value = value
        self.segment = segment
    }
}

/// The last 15 minutes of one value, at most 2 400 points.
public struct HistoryBuffer: Sendable {
    public static let maxAge: TimeInterval = 15 * 60
    public static let maxPoints = 2_400
    /// Values closer than this to the last kept one are dropped.
    public static let minSpacing: TimeInterval = 0.4

    private var items: [HistoryPoint] = []
    private var gapPending = false

    public init() {}

    public var count: Int { items.count }

    public mutating func add(_ value: Double, at date: Date, maxGap: TimeInterval) {
        guard value.isFinite else { return }
        var segment = 0
        if let last = items.last {
            let step = date.timeIntervalSince(last.date)
            guard step >= Self.minSpacing - 0.001 else { return }
            segment = last.segment + (gapPending || step > maxGap ? 1 : 0)
        }
        gapPending = false
        items.append(HistoryPoint(date: date, value: value, segment: segment))
        let oldest = date.addingTimeInterval(-Self.maxAge)
        var drop = max(0, items.count - Self.maxPoints)
        while drop < items.count, items[drop].date < oldest { drop += 1 }
        if drop > 0 { items.removeFirst(drop) }
    }

    /// The next value starts a new segment.
    public mutating func markGap() { gapPending = true }

    public func points(since: Date) -> [HistoryPoint] {
        var low = 0, high = items.count
        while low < high {
            let mid = (low + high) / 2
            if items[mid].date < since { low = mid + 1 } else { high = mid }
        }
        return Array(items[low...])
    }
}

/// One buffer per tracked source.
public struct HistoryStore: Sendable {
    private var tracked: Set<WidgetSource> = []
    private var buffers: [WidgetSource: HistoryBuffer] = [:]

    public init() {}

    /// Sets which sources are recorded. History of the others is kept (so Undo works) until `prune`.
    public mutating func track(_ sources: Set<WidgetSource>) {
        for s in tracked.subtracting(sources) { buffers[s]?.markGap() }
        tracked = sources
    }

    public mutating func prune(keeping: Set<WidgetSource>) {
        buffers = buffers.filter { keeping.contains($0.key) }
    }

    public func isTracked(_ source: WidgetSource) -> Bool { tracked.contains(source) }

    public mutating func markGap(_ source: WidgetSource) { buffers[source]?.markGap() }

    public mutating func markGapAll() {
        for key in buffers.keys { buffers[key]?.markGap() }
    }

    public mutating func add(_ source: WidgetSource, _ value: Double, at date: Date) {
        guard tracked.contains(source) else { return }
        buffers[source, default: HistoryBuffer()].add(value, at: date, maxGap: Self.maxGap(for: source))
    }

    public func points(_ source: WidgetSource, since: Date) -> [HistoryPoint] {
        buffers[source]?.points(since: since) ?? []
    }

    /// Polled vehicle values 30 s (background reads come up to 24 s apart); values the app computes 5 s.
    public static func maxGap(for source: WidgetSource) -> TimeInterval {
        isPolled(source) ? 30 : 5
    }

    /// True for values that arrive as vehicle samples, false for derived, trip and phone values.
    public static func isPolled(_ source: WidgetSource) -> Bool {
        guard case .metric(let key) = source else { return false }
        return !ConsultIIMetrics.derived.contains { $0.key == key }
    }
}
