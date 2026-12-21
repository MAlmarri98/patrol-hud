// HeroCollapse.swift. Pure scroll-linked collapse progress for the dashboard hero gauge. Foundation only.
import Foundation

public enum HeroCollapse {
    /// Collapse progress 0...1. 0 = hero fully visible (not collapsed), 1 = fully collapsed.
    /// `offset` is the raw scroll content offset, `baseline` the offset at the top of the content
    /// (the resting offset, usually the negative top inset). Anything non-finite, a non-positive
    /// distance, an offset at or above the baseline's top (0 travel) or overscroll returns 0.
    public static func progress(offset: Double, baseline: Double, distance: Double) -> Double {
        guard offset.isFinite, baseline.isFinite, distance.isFinite, distance > 0 else { return 0 }
        let travelled = offset - baseline
        guard travelled > 0 else { return 0 }
        return min(max(travelled / distance, 0), 1)
    }

    /// Collapse distance from the hero size; never below `minimum`. Non-finite or non-positive size gives `minimum`.
    public static func distance(heroSize: Double, factor: Double = 0.6, minimum: Double = 120) -> Double {
        guard heroSize.isFinite, heroSize > 0 else { return minimum }
        return max(heroSize * factor, minimum)
    }

    /// Lowest baseline seen so far: the resting offset can only be the smallest offset observed,
    /// so a wrong inset report can never make the idle top look scrolled.
    public static func baseline(current: Double?, offset: Double, restingOffset: Double) -> Double {
        var b = restingOffset.isFinite ? restingOffset : offset
        if let current, current.isFinite { b = min(b, current) }
        if offset.isFinite { b = min(b, offset) }
        return b
    }

    /// Compact header visibility with hysteresis. Binary on purpose: the header is either fully shown
    /// (opaque) or fully hidden, so it can never rest mid-fade after the finger lifts.
    /// Shows once progress reaches `showAt` (well before the hero is fully collapsed), hides only when
    /// progress falls to `hideAt` or below. Between the two thresholds the previous state is kept.
    /// Non-finite progress, and overscroll (progress 0), hide it.
    public static func headerVisible(progress: Double, wasVisible: Bool,
                                     showAt: Double = 0.5, hideAt: Double = 0.3) -> Bool {
        guard progress.isFinite else { return false }
        if progress >= showAt { return true }
        if progress <= hideAt { return false }
        return wasVisible
    }
}
