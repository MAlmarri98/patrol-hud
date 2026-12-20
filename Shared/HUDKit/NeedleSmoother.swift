// NeedleSmoother.swift (WP5). Critically damped interpolation between real samples; linear 0.15 s under Reduce Motion.
// Never extrapolates: it only moves toward the latest real sample. A nil target (stale/missing) clears the value.
import Foundation

struct NeedleSmoother: Sendable {
    /// Spring response in seconds (DESIGN: ~0.25 s RPM, 0.6 s others). Undamped period, SwiftUI `response` semantics.
    var timeConstant: Double = 0.15
    private(set) var value: Double?
    private var velocity: Double = 0

    // Reduce Motion: direct set with a 0.15 s linear ramp.
    private var linearFrom: Double = 0
    private var linearTarget: Double?
    private var linearElapsed: Double = 0
    private static let linearDuration = 0.15

    init(timeConstant: Double = 0.15) {
        self.timeConstant = timeConstant
    }

    /// Advances towards `target` by `dt` seconds and returns the displayed value.
    mutating func step(towards target: Double?, dt: Double, reduceMotion: Bool) -> Double? {
        guard let target, target.isFinite else {
            reset()
            return nil
        }
        guard let current = value else {
            // First real sample after nothing: show it directly (nothing to interpolate from).
            value = target
            velocity = 0
            linearTarget = target
            linearFrom = target
            linearElapsed = Self.linearDuration
            return target
        }
        let dt = min(max(dt, 0), 0.25)

        if reduceMotion {
            velocity = 0
            if linearTarget != target {
                linearFrom = current
                linearTarget = target
                linearElapsed = 0
            }
            linearElapsed += dt
            let t = min(linearElapsed / Self.linearDuration, 1)
            let v = linearFrom + (target - linearFrom) * t
            value = v
            return v
        }

        linearTarget = nil
        // Exact critically damped spring step (zeta = 1), stable for any dt.
        let omega = 2 * Double.pi / max(timeConstant, 0.01)
        let x = current - target
        let e = exp(-omega * dt)
        let c = velocity + omega * x
        var nx = (x + c * dt) * e
        var nv = (velocity - omega * c * dt) * e
        if abs(nx) < 1e-4 && abs(nv) < 1e-3 {
            nx = 0
            nv = 0
        }
        // No overshoot past the real sample.
        if x != 0, nx.sign != x.sign, nx != 0 {
            nx = 0
            nv = 0
        }
        value = target + nx
        velocity = nv
        return value
    }

    mutating func reset() {
        value = nil
        velocity = 0
        linearTarget = nil
    }
}
