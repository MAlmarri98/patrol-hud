// ArcGaugeRenderer.swift (WP5). Draws one segmented arc gauge into a Canvas GraphicsContext.
// One Canvas per gauge, no per-segment views (DESIGN.md sec. 4). SwiftUI only (shared with the widget).
import SwiftUI

/// Warn/crit band drawn as a thin tick-colored arc outside the segments (coolant thresholds).
struct ArcBand: Sendable, Equatable {
    var from: Double
    var to: Double
    var severity: HUDSeverity
}

/// Static description of a gauge face.
struct ArcGaugeSpec: Sendable, Equatable {
    var geometry: ArcGeometry
    var lineWidth: CGFloat
    /// Fraction where the redline zone starts (unlit #5A141A, lit crit).
    var redlineFrom: Double?
    /// Bipolar origin fraction (fuel trims, timing). nil = fills from the start.
    var zeroFraction: Double?
    var majorTicks: [Double] = []
    var minorTicks: [Double] = []
    /// Numerals for the majors (same count as `majorTicks`) or empty.
    var majorLabels: [String] = []
    var labelSize: CGFloat = 12
    var bands: [ArcBand] = []

    /// RPM main: 270 deg from 135, 54 segments, majors every 1000 with numerals, minors every 250,
    /// redline from the profile's redline (DESIGN: last ~12%).
    static func rpm(maxRPM: Double, redlineRPM: Double?) -> ArcGaugeSpec {
        let maxV = max(maxRPM, 1000)
        var majors: [Double] = []
        var labels: [String] = []
        var minors: [Double] = []
        var v = 0.0
        while v <= maxV + 0.5 {
            if v.truncatingRemainder(dividingBy: 1000) == 0 {
                majors.append(v / maxV)
                labels.append(String(Int(v / 1000)))
            } else {
                minors.append(v / maxV)
            }
            v += 250
        }
        let red = redlineRPM.map { min(max($0 / maxV, 0), 1) } ?? 0.88
        return ArcGaugeSpec(
            geometry: ArcGeometry(startAngle: 135, sweep: 270, segments: 54, gapDegrees: HUDTheme.segmentGap),
            lineWidth: HUDTheme.strokeMain, redlineFrom: red, zeroFraction: nil,
            majorTicks: majors, minorTicks: minors, majorLabels: labels, labelSize: 13)
    }

    /// Mini (flank) gauge: 240 deg from 150, 32 segments.
    static func mini(majors: [Double] = [0, 1.0 / 3, 2.0 / 3, 1], zero: Double? = nil, bands: [ArcBand] = []) -> ArcGaugeSpec {
        ArcGaugeSpec(
            geometry: ArcGeometry(startAngle: 150, sweep: 240, segments: 32, gapDegrees: HUDTheme.segmentGap),
            lineWidth: HUDTheme.strokeMini, redlineFrom: nil, zeroFraction: zero,
            majorTicks: majors, minorTicks: [], majorLabels: [], bands: bands)
    }

    /// Strip gauge: 240 deg from 150, 24 segments, 5 ticks.
    static func strip(zero: Double? = nil) -> ArcGaugeSpec {
        ArcGaugeSpec(
            geometry: ArcGeometry(startAngle: 150, sweep: 240, segments: 24, gapDegrees: HUDTheme.segmentGap),
            lineWidth: HUDTheme.strokeStrip, redlineFrom: nil, zeroFraction: zero,
            majorTicks: [0, 0.25, 0.5, 0.75, 1], minorTicks: [], majorLabels: [])
    }
}

/// Per-frame dynamic state.
struct ArcGaugeState: Sendable, Equatable {
    /// 0...1 display fraction. nil = stale / missing: segOff only, never a held value.
    var fraction: Double?
    var severity: HUDSeverity = .normal
    /// Peak marker fraction (RPM only).
    var peakFraction: Double?
    /// Ticks / numerals opacity (startup fade-in).
    var tickOpacity: Double = 1
    /// Critical outline opacity (1 Hz pulse, or 1 static under Reduce Motion). nil = no outline.
    var criticalOutline: Double?
}

enum ArcGaugeRenderer {
    /// Radius of the segment centerline for a given canvas size.
    static func radius(for size: CGSize, spec: ArcGaugeSpec, palette: HUDPalette) -> CGFloat {
        let lw = spec.lineWidth + palette.strokeBoost
        let outer = min(size.width, size.height) / 2 - 1
        let bandSpace: CGFloat = spec.bands.isEmpty ? 0 : 5
        return max(outer - bandSpace - lw / 2 - 2, 1)
    }

    static func draw(_ ctx: inout GraphicsContext, size: CGSize, spec: ArcGaugeSpec, state: ArcGaugeState,
                     palette: HUDPalette) {
        let geo = spec.geometry
        let lw = spec.lineWidth + palette.strokeBoost
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let r = radius(for: size, spec: spec, palette: palette)
        let segStyle = StrokeStyle(lineWidth: lw, lineCap: .butt)

        // 1. Unlit base (segOff; redline zone #5A141A).
        var offPath = Path()
        var redOffPath = Path()
        for i in 0..<geo.segments {
            let a = geo.segmentStart(i)
            let p = ArcGeometry.arc(center: center, radius: r, from: a, to: a + geo.segmentSpan)
            if isRedline(i, spec: spec) { redOffPath.addPath(p) } else { offPath.addPath(p) }
        }
        ctx.stroke(offPath, with: .color(palette.segOff), style: segStyle)
        if !redOffPath.isEmpty { ctx.stroke(redOffPath, with: .color(palette.redlineOff), style: segStyle) }

        // 2. Threshold bands outside the arc.
        if !spec.bands.isEmpty {
            let br = r + lw / 2 + 3.5
            for band in spec.bands where band.to > band.from {
                let p = ArcGeometry.arc(center: center, radius: br, from: geo.angle(at: band.from), to: geo.angle(at: band.to))
                ctx.stroke(p, with: .color(band.severity.color(palette).opacity(0.85)),
                           style: StrokeStyle(lineWidth: 2, lineCap: .butt))
            }
        }

        // 3. Ticks + numerals (inside the arc).
        if state.tickOpacity > 0.01 {
            let tickOuter = r - lw / 2 - 3
            var majors = Path()
            for f in spec.majorTicks {
                let a = geo.angle(at: f)
                majors.move(to: ArcGeometry.point(center: center, radius: tickOuter, degrees: a))
                majors.addLine(to: ArcGeometry.point(center: center, radius: tickOuter - 8, degrees: a))
            }
            var minors = Path()
            for f in spec.minorTicks {
                let a = geo.angle(at: f)
                minors.move(to: ArcGeometry.point(center: center, radius: tickOuter, degrees: a))
                minors.addLine(to: ArcGeometry.point(center: center, radius: tickOuter - 4, degrees: a))
            }
            ctx.stroke(majors, with: .color(palette.textSecondary.opacity(state.tickOpacity)), lineWidth: 2)
            ctx.stroke(minors, with: .color(palette.textSecondary.opacity(0.6 * state.tickOpacity)), lineWidth: 1)
            if spec.majorLabels.count == spec.majorTicks.count {
                let lr = tickOuter - 8 - spec.labelSize * 0.95
                for (f, label) in zip(spec.majorTicks, spec.majorLabels) {
                    let pt = ArcGeometry.point(center: center, radius: lr, degrees: geo.angle(at: f))
                    let text = Text(label)
                        .font(.system(size: spec.labelSize, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.textSecondary.opacity(state.tickOpacity))
                    ctx.draw(text, at: pt, anchor: .center)
                }
            }
        }

        // Zero mark for bipolar gauges.
        if let z = spec.zeroFraction {
            let a = geo.angle(at: z)
            var zp = Path()
            zp.move(to: ArcGeometry.point(center: center, radius: r - lw / 2 - 3, degrees: a))
            zp.addLine(to: ArcGeometry.point(center: center, radius: r + lw / 2 + 3, degrees: a))
            ctx.stroke(zp, with: .color(palette.textSecondary), lineWidth: 2)
        }

        // 4. Lit segments (only with a real value).
        if let f = state.fraction {
            let f = min(max(f, 0), 1)
            let lo = spec.zeroFraction.map { min($0, f) } ?? 0
            let hi = spec.zeroFraction.map { max($0, f) } ?? f
            let tint = state.severity.color(palette)
            var litFull = Path()
            var redFull = Path()
            var partials: [(Path, Double, Bool)] = []
            for i in 0..<geo.segments {
                let c = geo.coverage(i, lo: lo, hi: hi)
                guard c > 0.02 else { continue }
                let a = geo.segmentStart(i)
                let p = ArcGeometry.arc(center: center, radius: r, from: a, to: a + geo.segmentSpan)
                let red = isRedline(i, spec: spec)
                if c >= 0.98 {
                    if red { redFull.addPath(p) } else { litFull.addPath(p) }
                } else {
                    partials.append((p, c, red))
                }
            }
            let glow = palette.glow
            stroke(&ctx, litFull, color: tint, style: segStyle, glow: glow)
            stroke(&ctx, redFull, color: palette.crit, style: segStyle, glow: glow)
            for (p, c, red) in partials {
                ctx.stroke(p, with: .color((red ? palette.crit : tint).opacity(c)), style: segStyle)
            }
        }

        // 5. Critical outline (pulse 1 Hz, static under Reduce Motion).
        if let o = state.criticalOutline, o > 0.01 {
            let from = geo.startAngle, to = geo.startAngle + geo.sweep
            var outline = ArcGeometry.arc(center: center, radius: r + lw / 2 + 1.5, from: from, to: to)
            outline.addPath(ArcGeometry.arc(center: center, radius: r - lw / 2 - 1.5, from: from, to: to))
            ctx.stroke(outline, with: .color(palette.crit.opacity(o)), lineWidth: 1.5)
        }

        // 6. Peak marker 3 x 16, radial, centered on the arc.
        if let pf = state.peakFraction {
            let a = geo.angle(at: pf)
            var mp = Path()
            mp.move(to: ArcGeometry.point(center: center, radius: r - 8, degrees: a))
            mp.addLine(to: ArcGeometry.point(center: center, radius: r + 8, degrees: a))
            ctx.stroke(mp, with: .color(palette.accent), style: StrokeStyle(lineWidth: 3, lineCap: .butt))
        }
    }

    private static func isRedline(_ i: Int, spec: ArcGaugeSpec) -> Bool {
        guard let red = spec.redlineFrom else { return false }
        return spec.geometry.segmentInterval(i).lowerBound >= red - 0.0001
    }

    /// Glow = lit color @0.45, radius 6, lit segments only.
    private static func stroke(_ ctx: inout GraphicsContext, _ path: Path, color: Color, style: StrokeStyle, glow: Bool) {
        guard !path.isEmpty else { return }
        if glow {
            ctx.drawLayer { layer in
                layer.addFilter(.shadow(color: color.opacity(0.45), radius: 6))
                layer.stroke(path, with: .color(color), style: style)
            }
        } else {
            ctx.stroke(path, with: .color(color), style: style)
        }
    }
}

/// A single Canvas gauge view (no internal animation; driven by the caller's TimelineView).
struct ArcGaugeCanvas: View {
    var spec: ArcGaugeSpec
    var state: ArcGaugeState
    @Environment(\.hudPalette) private var palette

    var body: some View {
        Canvas { ctx, size in
            ArcGaugeRenderer.draw(&ctx, size: size, spec: spec, state: state, palette: palette)
        }
        .accessibilityHidden(true)
    }
}
