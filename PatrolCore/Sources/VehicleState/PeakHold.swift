// PeakHold.swift (WP3). Holds the maximum for `hold`, then follows the live value.
import Foundation
import PIDDecoding

/// A new maximum is shown for `hold`; after that the live value is shown (and becomes the new reference).
/// A nil (stale / missing) input returns nil and drops the held peak: nothing is shown that is not live data.
public struct PeakHold: Sendable {
    private let hold: Duration
    private var peak: Double?
    private var peakAt: Date?

    public init(hold: Duration = .seconds(3)) {
        self.hold = hold
    }

    public mutating func update(_ v: Double?, at date: Date) -> Double? {
        guard let v, v.isFinite else {
            reset()
            return nil
        }
        if let p = peak, let at = peakAt {
            let age = date.timeIntervalSince(at)
            if v < p && age >= 0 && age < hold.timeInterval {
                return p
            }
        }
        peak = v
        peakAt = date
        return v
    }

    public mutating func reset() {
        peak = nil
        peakAt = nil
    }
}
