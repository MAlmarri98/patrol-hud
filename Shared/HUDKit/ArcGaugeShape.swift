// ArcGaugeShape.swift (WP5). Segmented arc geometry; reused by the widget, Live Activity and CarPlay renderer.
import SwiftUI

/// Pure geometry for a segmented arc. Degrees, 0 = 3 o'clock, increasing clockwise on screen (y-down).
struct ArcGeometry: Sendable, Equatable {
    var startAngle: Double
    var sweep: Double
    var segments: Int
    var gapDegrees: Double = 1.5

    /// Angular width of one segment, excluding the gap.
    var segmentSpan: Double {
        let n = Double(max(segments, 1))
        return max((sweep - gapDegrees * (n - 1)) / n, 0.1)
    }

    /// Start angle of segment `i` (0-based).
    func segmentStart(_ i: Int) -> Double {
        startAngle + Double(i) * (segmentSpan + gapDegrees)
    }

    /// Angle for a 0...1 fraction of the full sweep.
    func angle(at fraction: Double) -> Double {
        startAngle + sweep * min(max(fraction, 0), 1)
    }

    /// Fraction interval covered by segment `i`.
    func segmentInterval(_ i: Int) -> ClosedRange<Double> {
        let n = Double(max(segments, 1))
        return (Double(i) / n)...(Double(i + 1) / n)
    }

    static func point(center: CGPoint, radius: CGFloat, degrees: Double) -> CGPoint {
        let r = degrees * .pi / 180
        return CGPoint(x: center.x + radius * CGFloat(cos(r)), y: center.y + radius * CGFloat(sin(r)))
    }

    /// Arc sub-path from `from` to `to` degrees (to > from), increasing angle direction. No ambiguity about `clockwise`.
    static func arc(center: CGPoint, radius: CGFloat, from: Double, to: Double) -> Path {
        var p = Path()
        p.addRelativeArc(center: center, radius: radius, startAngle: .degrees(from), delta: .degrees(to - from))
        return p
    }

    /// Path containing segments `range` as separate open arcs (stroke with butt caps).
    func segmentsPath(center: CGPoint, radius: CGFloat, range: Range<Int>) -> Path {
        var p = Path()
        let span = segmentSpan
        for i in range where i >= 0 && i < segments {
            let a = segmentStart(i)
            p.addPath(Self.arc(center: center, radius: radius, from: a, to: a + span))
        }
        return p
    }

    /// 0...1 coverage of segment `i` by the lit interval `lo...hi` (fractions).
    func coverage(_ i: Int, lo: Double, hi: Double) -> Double {
        let iv = segmentInterval(i)
        let width = iv.upperBound - iv.lowerBound
        guard width > 0 else { return 0 }
        let overlap = min(hi, iv.upperBound) - max(lo, iv.lowerBound)
        return min(max(overlap / width, 0), 1)
    }
}

/// Segmented arc as a Shape (full segments up to `fraction`). Stroke it with butt caps and the arc line width;
/// the arc radius is half the smaller side, so inset by half the line width when stroking.
struct ArcGaugeShape: Shape {
    /// Degrees, 0 = 3 o'clock, clockwise (SwiftUI convention).
    var startAngle: Double
    var sweep: Double
    var segments: Int
    var gapDegrees: Double = 1.5
    /// 0...1, portion of segments drawn.
    var fraction: Double = 1

    func path(in rect: CGRect) -> Path {
        let geo = ArcGeometry(startAngle: startAngle, sweep: sweep, segments: segments, gapDegrees: gapDegrees)
        let radius = min(rect.width, rect.height) / 2
        let count = Int((min(max(fraction, 0), 1) * Double(segments)).rounded())
        return geo.segmentsPath(center: CGPoint(x: rect.midX, y: rect.midY), radius: radius, range: 0..<count)
    }
}
