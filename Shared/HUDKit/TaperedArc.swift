// TaperedArc.swift. Pure geometry for the Ridge hero arc: constant outer radius, thickness growing along the sweep.
// SwiftUI only (Shared compiles into the app and the widget).
import SwiftUI

enum TaperedArc {
    static func clamp(_ f: Double) -> Double { f.isFinite ? min(max(f, 0), 1) : 0 }

    /// Radial thickness at a 0...1 fraction of the full sweep.
    static func thickness(at fraction: Double, start: CGFloat, end: CGFloat) -> CGFloat {
        start + (end - start) * CGFloat(clamp(fraction))
    }

    /// Closed, fillable path from fraction `from` to `to` of the full sweep. Degrees, clockwise on screen.
    /// The outer edge is a true arc, the inner edge is sampled. `roundStart` adds a round cap at `from`.
    static func path(center: CGPoint, outerRadius: CGFloat, startAngle: Double, sweep: Double,
                     from: Double, to: Double, thicknessStart: CGFloat, thicknessEnd: CGFloat,
                     samples: Int = 48, roundStart: Bool = false) -> Path {
        let f0 = clamp(from), f1 = clamp(to)
        var p = Path()
        guard f1 > f0, outerRadius > 0 else { return p }
        let a0 = startAngle + sweep * f0
        let a1 = startAngle + sweep * f1
        p.addRelativeArc(center: center, radius: outerRadius, startAngle: .degrees(a0), delta: .degrees(a1 - a0))
        let n = max(samples, 2)
        for i in stride(from: n, through: 0, by: -1) {
            let f = f0 + (f1 - f0) * Double(i) / Double(n)
            let r = max(outerRadius - thickness(at: f, start: thicknessStart, end: thicknessEnd), 0)
            p.addLine(to: ArcGeometry.point(center: center, radius: r, degrees: startAngle + sweep * f))
        }
        if roundStart {
            // Semicircle from the inner corner back to the outer corner, bulging away from the sweep.
            let t = thickness(at: f0, start: thicknessStart, end: thicknessEnd)
            let mid = ArcGeometry.point(center: center, radius: outerRadius - t / 2, degrees: a0)
            p.addRelativeArc(center: mid, radius: t / 2, startAngle: .degrees(a0 + 180), delta: .degrees(180))
        }
        p.closeSubpath()
        return p
    }
}
