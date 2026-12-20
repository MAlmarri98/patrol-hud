// BackoffPolicy.swift (WP2). Exponential backoff (x2 + jitter), capped.
import Foundation
import PIDDecoding

public struct BackoffPolicy: Sendable {
    private let base: Duration
    private let max: Duration
    private let jitter: Double
    private var attempt = 0

    /// `jitter` is a fraction (0.2 = +/-20 %). The result never exceeds `max`.
    public init(base: Duration = .seconds(1), max: Duration = .seconds(60), jitter: Double = 0.2) {
        self.base = base
        self.max = max
        self.jitter = Swift.max(0, jitter)
    }

    public mutating func nextDelay() -> Duration {
        let exponent = Swift.min(attempt, 30)
        attempt += 1
        let capped = Swift.min(base.timeInterval * Double(1 << exponent), max.timeInterval)
        let factor = jitter > 0 ? 1 + Double.random(in: -jitter...jitter) : 1
        let seconds = Swift.min(Swift.max(capped * factor, 0), max.timeInterval)
        return .seconds(seconds)
    }

    public mutating func reset() {
        attempt = 0
    }
}
