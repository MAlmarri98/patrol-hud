// RPMArcGauge.swift. "Ridge" hero dial (DESIGN.md sec. 6): graphite face, one solid arc thickening with revs,
// off-white needle on the rim, faceted ridge horizon, speed / sign / RPM stack inside.
// Two layers: a static face canvas (redrawn only on change or launch sweep) and a light per-frame canvas.
import SwiftUI
import ELM327
import PIDDecoding
import VehicleState

/// Type sizes the sideways layout works out itself. nil on the gauge = the upright sizes.
struct HeroTypeSizes: Equatable, Sendable {
    var speed: CGFloat
    var unit: CGFloat
    var rpm: CGFloat
    var numeral: CGFloat
}

struct RPMArcGauge: View {
    var landscape: Bool = false
    var sizes: HeroTypeSizes? = nil
    /// Smoothed speed digits, shared with the compact header.
    var speedDriver: SpeedReadoutDriver
    var onSelect: (MetricKey) -> Void = { _ in }

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.sweepClock) private var sweepClock
    @Environment(\.heldSnapshot) private var held
    @Environment(\.hudPalette) private var palette
    @State private var driver = GaugeDriver(timeConstant: 0.25)
    @State private var peak = PeakTracker()

    var body: some View {
        let profile = model.settings.engine
        let maxRPM = max(profile.gaugeMaxRPM, 1000)
        let redline: Double = profile.redlineRPM
        let snap = held ?? model.snapshot
        let rpm = snap.reading(.standard(.rpm))
        let speed = snap.reading(.standard(.speed))
        let level = snap.level(for: .standard(.rpm)).hudSeverity
        let rpmText = ReadingFormatter.string(rpm, decimals: 0)
        let speedText = ReadingFormatter.string(speed, decimals: 0)
        let liveRPM: Double? = rpm.status == .fresh ? rpm.value : nil
        let live = isLive

        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let redFraction = TaperedArc.clamp(redline / maxRPM)
            ZStack {
                TimelineView(.animation(paused: sweepClock == nil)) { tl in
                    let sweep = sweepClock?.frame(at: tl.date, delay: 0, reduceMotion: reduceMotion)
                    HeroDialFace(spec: HeroDialSpec(
                        maxRPM: maxRPM, redlineRPM: redline, palette: palette,
                        ridge: ridgeProgress(live: live, sweep: sweep), tickOpacity: sweep?.tickOpacity ?? 1,
                        numeralSize: sizes?.numeral))
                        .equatable()
                }
                TimelineView(.animation(paused: held != nil)) { tl in
                    let sweep = sweepClock?.frame(at: tl.date, delay: 0, reduceMotion: reduceMotion)
                    let target = liveRPM.map { TaperedArc.clamp($0 / maxRPM) }
                    let frac = driver.fraction(target: target, now: tl.date, reduceMotion: reduceMotion, sweep: sweep)
                    let peakRPM = peak.update(live: liveRPM, now: tl.date, reduceMotion: reduceMotion)
                    let showPeak: Double? = {
                        guard let p = peakRPM, let l = liveRPM, p - l > 50 else { return nil }
                        return TaperedArc.clamp(p / maxRPM)
                    }()
                    let pulse = 0.775 + 0.225 * sin(tl.date.timeIntervalSinceReferenceDate * 2 * .pi)
                    let frame = HeroDialFrame(
                        fraction: frac, redFraction: redFraction, severity: level, peak: showPeak,
                        outline: level == .critical ? (reduceMotion ? 1 : pulse) : nil)
                    let digits = speedDriver.text(speed, snapshot: snap, gps: model.speedLimit.gpsFix, now: tl.date)
                    let digitColor = speedDriver.color(speed, isOver: model.speedLimit.isOver, now: tl.date, palette: palette)
                    ZStack {
                        dynamicCanvas(frame)
                        centreStack(side: side, size: geo.size, digits: digits, digitColor: digitColor,
                                    rpmText: rpmText, fresh: rpm.status == .fresh, level: level)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .contentShape(Rectangle())
        .onTapGesture { onSelect(.standard(.rpm)) }
        .onLongPressGesture(minimumDuration: 0.6) { peak.reset() }
        .onChange(of: model.tripStartedAt) { peak.reset() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Engine speed and vehicle speed")
        .accessibilityValue("\(rpmText == "--" ? "RPM no data" : "\(rpmText) RPM"), \(speedText == "--" ? "speed no data" : "\(speedText) kilometres per hour")")
        .accessibilityHint("Long press to reset the peak marker")
        .accessibilityAddTraits(.isButton)
    }

    /// The ridge is lit only while data is flowing (polling, or an active demo).
    private var isLive: Bool {
        switch model.sessionState {
        case .idle, .unavailable: return false
        case .polling: return true
        default:
            if case .demo = model.settings.transport { return true }
            return false
        }
    }

    /// Lights left to right during the sweep's up phase, then stays lit only with a live session.
    private func ridgeProgress(live: Bool, sweep: SweepFrame?) -> Double {
        let fraction = sweep?.fraction
        if live { return sweep?.isRising == true ? (fraction ?? 1) : 1 }
        return fraction ?? 0
    }

    private func dynamicCanvas(_ frame: HeroDialFrame) -> some View {
        let palette = palette
        return Canvas { ctx, size in
            HeroDialRenderer.drawFrame(ctx, size: size, frame: frame, palette: palette)
        }
    }

    /// Fixed positions (fractions of the side) and reserved slots: a sign or warning never moves the digits.
    private func centreStack(side: CGFloat, size: CGSize, digits: String, digitColor: Color,
                             rpmText: String, fresh: Bool, level: HUDSeverity) -> some View {
        let signSize = max(side * 0.11, 28)
        let slot = signSize + 4
        let rpmSize = sizes?.rpm ?? min(24, side * 0.075)
        let isOver = digitColor == palette.crit
        let midX = size.width / 2
        let top = (size.height - side) / 2
        return ZStack {
            Text(digits)
                .font(HUDTheme.numeral(size: sizes?.speed ?? HUDTheme.heroSpeedSize(side: side, landscape: landscape)))
                .foregroundStyle(digitColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: side * 0.58)
                .position(x: midX, y: top + side * 0.42)
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.crit)
                    .opacity(isOver ? 1 : 0)
                    .frame(width: slot, alignment: .trailing)
                Text("km/h")
                    .font(sizes.map { Font.system(size: $0.unit, weight: .medium) } ?? HUDTheme.unitFont)
                    .foregroundStyle(palette.textSecondary)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .lineLimit(1)
                    .fixedSize()
                ZStack(alignment: .leading) {
                    if let limit = model.speedLimit.limitKmh {
                        SpeedLimitSignView(limitKmh: Int(limit.rounded()), size: signSize,
                                           approximate: model.speedLimit.limitIsApproximate)
                    }
                }
                .frame(width: slot, alignment: .leading)
            }
            .frame(height: signSize)
            .position(x: midX, y: top + side * 0.60)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(rpmText)
                    .font(HUDTheme.numeral(size: rpmSize))
                    .foregroundStyle(fresh ? (level == .normal ? palette.textPrimary : level.color(palette)) : palette.stale)
                Text("rpm")
                    .font(.system(size: min(13, rpmSize * 0.7), weight: .medium))
                    .foregroundStyle(palette.textSecondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: side * 0.44)
            .position(x: midX, y: top + side * 0.73)
        }
    }
}

// MARK: - Static face

/// Everything the static face depends on. Equal specs mean no redraw.
private struct HeroDialSpec: Sendable, Equatable {
    var maxRPM: Double
    var redlineRPM: Double
    var palette: HUDPalette
    var ridge: Double
    var tickOpacity: Double
    /// nil = follows the dial size.
    var numeralSize: CGFloat?
}

private struct HeroDialFace: View, Equatable {
    let spec: HeroDialSpec

    nonisolated static func == (lhs: HeroDialFace, rhs: HeroDialFace) -> Bool { lhs.spec == rhs.spec }

    var body: some View {
        let spec = spec
        Canvas { ctx, size in
            HeroDialRenderer.drawFace(ctx, size: size, spec: spec)
        }
    }
}

// MARK: - Rendering

/// Per-frame values.
private struct HeroDialFrame: Sendable, Equatable {
    /// nil = stale / missing: no lit arc, needle, wake or peak.
    var fraction: Double?
    var redFraction: Double
    var severity: HUDSeverity
    var peak: Double?
    var outline: Double?
}

/// Shared by both canvases so they always line up.
private struct HeroDialGeometry {
    static let start = 135.0
    static let sweep = 270.0
    var side: CGFloat
    var center: CGPoint
    var radius: CGFloat
    var thin: CGFloat
    var thick: CGFloat

    init(size: CGSize, palette: HUDPalette) {
        side = min(size.width, size.height)
        center = CGPoint(x: size.width / 2, y: size.height / 2)
        radius = max(side / 2 - 6, 1)
        thin = 8 * side / 360 + palette.strokeBoost
        thick = 18 * side / 360 + palette.strokeBoost
    }

    func angle(_ f: Double) -> Double { Self.start + Self.sweep * TaperedArc.clamp(f) }

    func inner(_ f: Double) -> CGFloat { radius - TaperedArc.thickness(at: f, start: thin, end: thick) }

    func point(_ r: CGFloat, _ degrees: Double) -> CGPoint {
        ArcGeometry.point(center: center, radius: r, degrees: degrees)
    }

    func arc(_ from: Double, _ to: Double, roundStart: Bool = false) -> Path {
        TaperedArc.path(center: center, outerRadius: radius, startAngle: Self.start, sweep: Self.sweep,
                        from: from, to: to, thicknessStart: thin, thicknessEnd: thick, roundStart: roundStart)
    }
}

private enum HeroDialRenderer {
    static func drawFace(_ ctx: GraphicsContext, size: CGSize, spec: HeroDialSpec) {
        let g = HeroDialGeometry(size: size, palette: spec.palette)
        guard g.side > 40 else { return }
        let palette = spec.palette

        // Face, ridge, bezel.
        let faceRadius = g.radius + 3
        let faceRect = CGRect(x: g.center.x - faceRadius, y: g.center.y - faceRadius,
                              width: faceRadius * 2, height: faceRadius * 2)
        let face = Path(ellipseIn: faceRect)
        ctx.fill(face, with: .radialGradient(Gradient(colors: [palette.dialCentre, palette.dialEdge]),
                                             center: g.center, startRadius: 0, endRadius: faceRadius))
        let origin = CGPoint(x: g.center.x - g.side / 2, y: g.center.y - g.side / 2)
        var clipped = ctx
        clipped.clip(to: face)
        HUDRidgeRenderer.draw(clipped, in: CGRect(x: origin.x + g.side * 0.20, y: origin.y + g.side * 0.80,
                                                  width: g.side * 0.60, height: g.side * 0.18),
                              isLit: spec.ridge > 0, progress: spec.ridge, palette: palette)
        ctx.stroke(face, with: .linearGradient(Gradient(colors: [palette.edgeLight, palette.hairline]),
                                               startPoint: CGPoint(x: faceRect.midX, y: faceRect.minY),
                                               endPoint: CGPoint(x: faceRect.midX, y: faceRect.midY)), lineWidth: 1.5)

        // Track, then the redline zone in 250 rpm cells with 2 pt gaps.
        let red = TaperedArc.clamp(spec.redlineRPM / spec.maxRPM)
        ctx.fill(g.arc(0, red < 1 ? red : 1, roundStart: true), with: .color(palette.segOff))
        if red < 1 {
            let halfGap = Double(1 / g.radius) * 180 / .pi / HeroDialGeometry.sweep
            var cells = Path()
            var from = max(spec.redlineRPM, 0)
            while from < spec.maxRPM - 0.5 {
                let to = min((floor(from / 250 + 0.001) + 1) * 250, spec.maxRPM)
                let end = to >= spec.maxRPM ? 1 : to / spec.maxRPM - halfGap
                cells.addPath(g.arc(from / spec.maxRPM + halfGap, end))
                from = to
            }
            ctx.fill(cells, with: .color(palette.redlineOff))
        }

        // Ticks and numerals follow the tapered inner edge.
        guard spec.tickOpacity > 0.01 else { return }
        var majors = Path()
        var minors = Path()
        let numeralSize = spec.numeralSize ?? min(13, max(10, g.side * 0.045))
        // Larger numerals move in so they stay clear of the ticks.
        let numeralInset = 19 + max(numeralSize - 13, 0) * 0.5
        var v = 0.0
        while v <= spec.maxRPM + 0.5 {
            let f = v / spec.maxRPM
            let a = g.angle(f)
            let outer = g.inner(f) - 3
            if v.truncatingRemainder(dividingBy: 1000) == 0 {
                majors.move(to: g.point(outer, a))
                majors.addLine(to: g.point(outer - 10, a))
                let color = red < 1 && f >= red - 0.0001 ? palette.textPrimary : palette.textSecondary
                ctx.draw(Text(String(Int(v / 1000))).font(HUDTheme.numeral(size: numeralSize))
                            .foregroundStyle(color.opacity(spec.tickOpacity)),
                         at: g.point(outer - numeralInset, a), anchor: .center)
            } else if g.side >= 280 {
                minors.move(to: g.point(outer, a))
                minors.addLine(to: g.point(outer - 5, a))
            }
            v += 500
        }
        ctx.stroke(minors, with: .color(palette.hairline.opacity(spec.tickOpacity)), lineWidth: 1)
        ctx.stroke(majors, with: .color(palette.textSecondary.opacity(spec.tickOpacity)), lineWidth: 2)
    }

    static func drawFrame(_ ctx: GraphicsContext, size: CGSize, frame: HeroDialFrame, palette: HUDPalette) {
        let g = HeroDialGeometry(size: size, palette: palette)
        guard g.side > 40 else { return }

        if let raw = frame.fraction, raw.isFinite {
            let f = TaperedArc.clamp(raw)
            let needleAngle = g.angle(f)
            let needleInner = g.radius * 0.64
            if palette.wake { drawWake(ctx, g: g, fraction: f, innerRadius: needleInner, palette: palette) }

            // Lit arc: gradient up to the redline, crit beyond it.
            let normalEnd = min(f, frame.redFraction)
            if normalEnd > 0.0005 {
                let shading: GraphicsContext.Shading = frame.severity == .normal
                    ? litShading(g, endAngle: g.angle(normalEnd), palette: palette)
                    : .color(frame.severity.color(palette))
                ctx.fill(g.arc(0, normalEnd, roundStart: true), with: shading)
            }
            if f > frame.redFraction { ctx.fill(g.arc(frame.redFraction, f), with: .color(palette.crit)) }

            if let peak = frame.peak { drawPeak(ctx, g: g, fraction: peak, palette: palette) }

            // Needle: 7 pt base to 2.5 pt tip, no hub.
            let rad = needleAngle * .pi / 180
            let nx = CGFloat(-sin(rad)), ny = CGFloat(cos(rad))
            let base = g.point(needleInner, needleAngle), tip = g.point(g.radius, needleAngle)
            var needle = Path()
            needle.addLines([
                CGPoint(x: base.x + nx * 3.5, y: base.y + ny * 3.5),
                CGPoint(x: tip.x + nx * 1.25, y: tip.y + ny * 1.25),
                CGPoint(x: tip.x - nx * 1.25, y: tip.y - ny * 1.25),
                CGPoint(x: base.x - nx * 3.5, y: base.y - ny * 3.5)
            ])
            needle.closeSubpath()
            ctx.stroke(needle, with: .color(palette.bg), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
            ctx.fill(needle, with: .color(palette.needle))
        }

        if let o = frame.outline, o > 0.01 {
            ctx.stroke(g.arc(0, 1, roundStart: true), with: .color(palette.crit.opacity(o)), lineWidth: 1.5)
        }
    }

    /// Gradient origin sits 20 degrees before the start so the round cap never wraps to the bright end.
    private static let gradientBase = HeroDialGeometry.start - 20

    private static func location(_ angle: Double) -> Double { min(max((angle - gradientBase) / 360, 0), 1) }

    private static func litShading(_ g: HeroDialGeometry, endAngle: Double, palette: HUDPalette) -> GraphicsContext.Shading {
        let first = location(HeroDialGeometry.start)
        let end = max(location(endAngle), first)
        let stops = [
            Gradient.Stop(color: palette.accentDim, location: first),
            Gradient.Stop(color: palette.accent, location: max(first, end - 12.0 / 360)),
            Gradient.Stop(color: palette.accentHi, location: end)
        ]
        return .conicGradient(Gradient(stops: stops), center: g.center, angle: .degrees(gradientBase))
    }

    /// Soft sector trailing the needle by up to 40 degrees. A gradient fill, not a blur.
    private static func drawWake(_ ctx: GraphicsContext, g: HeroDialGeometry, fraction: Double, innerRadius: CGFloat,
                                 palette: HUDPalette) {
        let end = g.angle(fraction)
        let span = min(40, end - HeroDialGeometry.start)
        guard span >= 0.5 else { return }
        let begin = end - span
        var sector = Path()
        sector.addRelativeArc(center: g.center, radius: innerRadius, startAngle: .degrees(begin), delta: .degrees(span))
        for i in stride(from: 12, through: 0, by: -1) {
            let a = begin + span * Double(i) / 12
            sector.addLine(to: g.point(g.inner((a - HeroDialGeometry.start) / HeroDialGeometry.sweep), a))
        }
        sector.closeSubpath()
        let stops = [
            Gradient.Stop(color: palette.accent.opacity(0), location: location(begin)),
            Gradient.Stop(color: palette.accent.opacity(0.22), location: location(end)),
            Gradient.Stop(color: palette.accent.opacity(0), location: min(location(end) + 0.02, 1))
        ]
        ctx.fill(sector, with: .conicGradient(Gradient(stops: stops), center: g.center, angle: .degrees(gradientBase)))
    }

    private static func drawPeak(_ ctx: GraphicsContext, g: HeroDialGeometry, fraction: Double, palette: HUDPalette) {
        let a = g.angle(fraction)
        var tick = Path()
        tick.move(to: g.point(g.inner(fraction), a))
        tick.addLine(to: g.point(g.radius, a))
        ctx.stroke(tick, with: .color(palette.reference), lineWidth: 3)
        let half = Double(4 / g.radius) * 180 / .pi
        var marker = Path()
        marker.addLines([g.point(g.radius, a), g.point(g.radius + 5.5, a - half), g.point(g.radius + 5.5, a + half)])
        marker.closeSubpath()
        ctx.fill(marker, with: .color(palette.reference))
    }
}
