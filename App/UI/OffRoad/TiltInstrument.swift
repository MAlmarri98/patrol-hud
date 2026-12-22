// TiltInstrument.swift. Roll or pitch card: drawn vehicle on tilting ground, whole degrees and a direction word.
// Roll + = right side low, pitch + = nose up.
import SwiftUI
import VehicleState

struct TiltInstrument: View {
    enum Axis: Sendable { case roll, pitch }

    var axis: Axis
    /// Nil = no data.
    var degrees: Double?
    /// The user's warning angle, nil when the warning is off.
    var warnAt: Double?
    /// From the engine, which holds it until 2 degrees below the angle.
    var isWarning = false
    var isStale = false
    var valueSize: CGFloat = 48

    @Environment(\.hudPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hold = HeldDegree()
    @State private var shown: Int?

    private var live: Double? { isStale ? nil : degrees }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                HUDLabel(name)
                Spacer(minLength: 0)
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(palette.warn)
                    .opacity(isWarning ? 1 : 0)
            }
            drawing
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: 220, maxHeight: 220)
            VStack(spacing: 2) {
                value
                Text(word).font(.system(size: 17, weight: .semibold)).foregroundStyle(palette.textPrimary)
                Text(warnAt.map { "Over \(Int($0))\u{00B0}" } ?? " ")
                    .font(HUDTheme.labelFont)
                    .foregroundStyle(palette.warn)
                    .opacity(isWarning ? 1 : 0)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .hudCard(severity: isWarning ? .warning : .normal)
        .onChange(of: live, initial: true) { _, new in shown = hold.show(new) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    // MARK: Text

    /// The hidden digits reserve the width, so nothing shifts.
    private var value: some View {
        Text("00\u{00B0}")
            .font(HUDTheme.numeral(size: valueSize))
            .hidden()
            .overlay {
                Text(shown.map { "\(abs($0))\u{00B0}" } ?? "--")
                    .font(HUDTheme.numeral(size: valueSize))
                    .foregroundStyle(shown == nil ? palette.stale : isWarning ? palette.warn : palette.textPrimary)
                    .fixedSize()
            }
    }

    private var name: String { axis == .roll ? "Roll" : "Pitch" }

    private var word: String {
        guard let shown else { return " " }
        if shown == 0 { return "Level" }
        return switch axis {
        case .roll: shown > 0 ? "Right" : "Left"
        case .pitch: shown > 0 ? "Up" : "Down"
        }
    }

    private var spoken: String {
        guard let shown else { return "\(name), no data" }
        if shown == 0 { return "\(name), level" }
        let side = switch axis {
        case .roll: shown > 0 ? "right side low" : "left side low"
        case .pitch: shown > 0 ? "nose up" : "nose down"
        }
        var text = "\(name), \(abs(shown)) degrees, \(side)"
        if isWarning, let warnAt { text += ", over your \(Int(warnAt)) degree warning" }
        return text
    }

    // MARK: Drawing

    /// Clockwise on screen. The nose points right, so nose up turns the other way. The drawing stops at 45.
    private var angle: Double {
        guard let live, live.isFinite else { return 0 }
        let value = min(max(reduceMotion ? Double(shown ?? 0) : live, -45), 45)
        return axis == .roll ? value : -value
    }

    private var drawing: some View {
        ZStack {
            TiltScene(axis: axis, isStale: live == nil)
                .rotationEffect(.degrees(angle))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: angle)
            TiltRing(warnAt: warnAt)
        }
    }
}

/// Fixed part: ring arcs, 10 degree ticks, dashed level line and the two warning notches.
private struct TiltRing: View {
    var warnAt: Double?
    @Environment(\.hudPalette) private var palette

    var body: some View {
        let palette = palette
        let warnAt = warnAt
        Canvas { ctx, size in
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) / 2 - 2
            guard radius > 12 else { return }

            func radial(_ degrees: Double, from inner: CGFloat, to outer: CGFloat) -> Path {
                let a = CGFloat(degrees * .pi / 180)
                var path = Path()
                path.move(to: CGPoint(x: centre.x + cos(a) * inner, y: centre.y + sin(a) * inner))
                path.addLine(to: CGPoint(x: centre.x + cos(a) * outer, y: centre.y + sin(a) * outer))
                return path
            }

            for middle in [0.0, 180.0] {
                var arc = Path()
                arc.addArc(center: centre, radius: radius, startAngle: .degrees(middle - 45),
                           endAngle: .degrees(middle + 45), clockwise: false)
                ctx.stroke(arc, with: .color(palette.hairline), lineWidth: 1.5)
                for step in stride(from: -40.0, through: 40, by: 10) {
                    let isZero = step == 0
                    ctx.stroke(radial(middle + step, from: radius - (isZero ? 10 : 6), to: radius),
                               with: .color(isZero ? palette.textSecondary : palette.hairline), lineWidth: 1.5)
                }
            }

            var level = Path()
            level.move(to: CGPoint(x: centre.x - radius + 12, y: centre.y))
            level.addLine(to: CGPoint(x: centre.x + radius - 12, y: centre.y))
            ctx.stroke(level, with: .color(palette.hairline), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

            if let warnAt {
                for side in [-warnAt, warnAt] {
                    ctx.stroke(radial(side, from: radius - 10, to: radius + 1), with: .color(palette.reference),
                               style: StrokeStyle(lineWidth: 3, lineCap: .round))
                }
            }
        }
    }
}

/// Moving part, drawn level: ground line through the centre with the vehicle standing on it.
private struct TiltScene: View {
    var axis: TiltInstrument.Axis
    var isStale: Bool
    @Environment(\.hudPalette) private var palette

    var body: some View {
        let palette = palette
        let isStale = isStale
        let axis = axis
        Canvas { ctx, size in
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) / 2 - 14
            guard radius > 4 else { return }

            if !palette.isHighContrast, !isStale { Self.drawGround(ctx, centre: centre, radius: radius, palette: palette) }
            var line = Path()
            line.move(to: CGPoint(x: centre.x - radius, y: centre.y))
            line.addLine(to: CGPoint(x: centre.x + radius, y: centre.y))
            ctx.stroke(line, with: .color(isStale ? palette.stale : palette.accent),
                       style: StrokeStyle(lineWidth: 2, lineCap: .round))

            // Heights chosen so the top corners stay inside the circle.
            let height = radius * (axis == .roll ? 0.82 : 0.66)
            let width = height * (axis == .roll ? VehicleRearShape.aspect : VehicleSideShape.aspect)
            let box = CGRect(x: centre.x - width / 2, y: centre.y - 1 - height, width: width, height: height)
            switch axis {
            case .roll:
                for part in VehicleRearShape.Part.allCases {
                    let path = VehicleRearShape(part: part).path(in: box)
                    switch part {
                    case .wheels, .spare: draw(ctx, path, fill: palette.segOff, edge: palette.hairline, width: 1)
                    case .cabin, .body: draw(ctx, path, fill: palette.surfaceHi, edge: palette.needle, width: 2)
                    case .window: draw(ctx, path, fill: palette.bg, edge: palette.hairline, width: 1)
                    }
                }
            case .pitch:
                for part in VehicleSideShape.Part.allCases {
                    let path = VehicleSideShape(part: part).path(in: box)
                    switch part {
                    case .wheels, .spare: draw(ctx, path, fill: palette.segOff, edge: palette.hairline, width: 1)
                    case .body: draw(ctx, path, fill: palette.surfaceHi, edge: palette.needle, width: 2)
                    case .windows: draw(ctx, path, fill: palette.bg, edge: palette.hairline, width: 1)
                    }
                }
            }

            /// High contrast is an outline only, with the background hiding the lines behind it.
            func draw(_ ctx: GraphicsContext, _ path: Path, fill: Color, edge: Color, width: CGFloat) {
                ctx.fill(path, with: .color(palette.isHighContrast ? palette.bg : fill))
                let colour = isStale ? palette.stale : palette.isHighContrast ? palette.needle : edge
                ctx.stroke(path, with: .color(colour), style: StrokeStyle(lineWidth: width, lineJoin: .round))
            }
        }
    }

    private nonisolated static func drawGround(_ ctx: GraphicsContext, centre: CGPoint, radius: CGFloat,
                                               palette: HUDPalette) {
        var ground = ctx
        var half = Path()
        half.addArc(center: centre, radius: radius, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
        half.closeSubpath()
        ground.clip(to: half)
        ground.fill(half, with: .color(palette.ridgeLo))
        let facets: [[(CGFloat, CGFloat)]] = [
            [(-1, 0), (-0.45, 0), (-0.75, 0.5)], [(-0.45, 0), (0.05, 0), (-0.2, 0.62)], [(0.3, 0), (0.85, 0), (0.45, 0.55)]
        ]
        for facet in facets {
            var path = Path()
            path.addLines(facet.map { CGPoint(x: centre.x + $0.0 * radius, y: centre.y + $0.1 * radius) })
            path.closeSubpath()
            ground.fill(path, with: .color(palette.ridgeMid))
        }
    }
}
