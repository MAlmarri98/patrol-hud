// HUDComponents.swift. Shared "Ridge" views built on HUDTheme (docs/DESIGN.md sec. 6, 7, 11).
// Compiled into the app AND the widget extension: SwiftUI only.
import SwiftUI

/// Section title with an optional trailing note.
struct HUDSectionHeader: View {
    var title: String
    var detail: String?
    @Environment(\.hudPalette) private var palette

    init(_ title: String, detail: String? = nil) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(HUDTheme.sectionFont)
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if let detail {
                Text(detail).font(HUDTheme.labelFont).foregroundStyle(palette.textSecondary)
            }
        }
    }
}

/// Small capsule: "approx.", "DEMO", "Best".
struct HUDTag: View {
    enum Kind: Sendable { case reference, warn, crit, neutral }

    var text: String
    var kind: Kind
    @Environment(\.hudPalette) private var palette

    init(_ text: String, kind: Kind = .neutral) {
        self.text = text
        self.kind = kind
    }

    var body: some View {
        Text(text)
            .font(HUDTheme.labelFont)
            .lineLimit(1)
            .foregroundStyle(foreground)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(fill, in: .capsule)
    }

    private var foreground: Color {
        switch kind {
        case .reference: palette.reference
        case .warn: palette.onWarn
        case .crit: .white
        case .neutral: palette.textSecondary
        }
    }

    private var fill: Color {
        switch kind {
        case .reference, .neutral: palette.surfaceHi
        case .warn: palette.warn
        case .crit: palette.critFill
        }
    }
}

/// Wide value with a baseline unit. Shows "--" when stale and keeps the unit, so layout does not move.
struct HUDValueText: View {
    var text: String
    var unit: String?
    var size: CGFloat
    var severity: HUDSeverity
    var isStale: Bool
    @Environment(\.hudPalette) private var palette

    init(_ text: String, unit: String? = nil, size: CGFloat = HUDTheme.tileValueSize,
         severity: HUDSeverity = .normal, isStale: Bool = false) {
        self.text = text
        self.unit = unit
        self.size = size
        self.severity = severity
        self.isStale = isStale
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(isStale ? "--" : text)
                .font(HUDTheme.numeral(size: size))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(minScale)
                .layoutPriority(1)
            if let unit, !unit.isEmpty {
                Text(unit)
                    .font(HUDTheme.unitFont)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var color: Color {
        if isStale { return palette.stale }
        switch severity {
        case .normal: return palette.textPrimary
        case .warning: return palette.warn
        // Red is only readable on large digits.
        case .critical: return size >= 24 ? palette.crit : palette.textPrimary
        }
    }

    /// Floors: 24 pt for card values, 17 pt for tiles, never below 0.6.
    private var minScale: CGFloat {
        let floor: CGFloat = size >= HUDTheme.cardValueSize ? 24 : 17
        return min(max(floor / max(size, 1), 0.6), 1)
    }

    private var spoken: String {
        if isStale { return "No data" }
        guard let unit, !unit.isEmpty else { return text }
        return "\(text) \(unit)"
    }
}

/// Small label over a value. `isReference` adds the sand dot (averages, targets).
struct HUDStat: View {
    var label: String
    var value: String
    var unit: String? = nil
    var isReference: Bool = false
    var size: CGFloat = 20
    @Environment(\.hudPalette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                if isReference {
                    Circle().fill(palette.reference).frame(width: 6, height: 6)
                }
                HUDLabel(label)
            }
            HUDValueText(value, unit: unit, size: size, isStale: value == "--")
        }
        .accessibilityElement(children: .combine)
    }
}

/// Horizontal scale for tiles, detail and fuel level. All positions are 0...1; nil = not shown.
/// The frame is always reserved, so a nil `fraction` leaves an empty track of the same height.
struct HUDLinearScale: View {
    var fraction: Double?
    /// Signed values fill from here instead of from the leading end.
    var zero: Double? = nil
    var warnAt: Double? = nil
    var critAt: Double? = nil
    var height: CGFloat = 4
    /// Overrides the accent fill (e.g. low fuel in `warn`).
    var tint: Color? = nil
    @Environment(\.hudPalette) private var palette

    var body: some View {
        let palette = palette
        let fill = tint ?? palette.accent
        let bar = height
        let value = Self.clamp(fraction)
        let origin = Self.clamp(zero)
        let notches: [(Double, Color)] = [(Self.clamp(warnAt), palette.warn), (Self.clamp(critAt), palette.crit)]
            .compactMap { position, color in position.map { ($0, color) } }
        Canvas { ctx, size in
            let track = CGRect(x: 0, y: (size.height - bar) / 2, width: size.width, height: bar)
            let capsule = Path(roundedRect: track, cornerRadius: bar / 2)
            ctx.fill(capsule, with: .color(palette.segOff))

            func mark(_ position: Double, height: CGFloat) -> Path {
                let x = min(max(size.width * CGFloat(position) - 1, 0), max(size.width - 2, 0))
                return Path(CGRect(x: x, y: (size.height - height) / 2, width: 2, height: height))
            }

            if let value {
                let from = CGFloat(min(origin ?? 0, value)) * size.width
                let to = CGFloat(max(origin ?? 0, value)) * size.width
                var lit = ctx
                lit.clip(to: capsule)
                lit.fill(Path(CGRect(x: from, y: track.minY, width: to - from, height: bar)), with: .color(fill))
            }
            if let origin { ctx.fill(mark(origin, height: bar + 2), with: .color(palette.textSecondary)) }
            for (position, color) in notches { ctx.fill(mark(position, height: bar + 2), with: .color(color)) }
            if let value { ctx.fill(mark(value, height: size.height), with: .color(palette.needle)) }
        }
        .frame(height: bar + 4)
        .accessibilityHidden(true)
    }

    private nonisolated static func clamp(_ value: Double?) -> Double? {
        guard let value, value.isFinite else { return nil }
        return min(max(value, 0), 1)
    }
}

/// Faceted mountain ridge. `draw` lets the hero paint it into its own static Canvas.
enum HUDRidgeRenderer {
    /// Outline in unit space, y down.
    static let outline: [CGPoint] = [
        CGPoint(x: 0, y: 1), CGPoint(x: 0.14, y: 0.62), CGPoint(x: 0.24, y: 0.74), CGPoint(x: 0.40, y: 0.22),
        CGPoint(x: 0.48, y: 0.42), CGPoint(x: 0.60, y: 0.05), CGPoint(x: 0.74, y: 0.55), CGPoint(x: 0.83, y: 0.44),
        CGPoint(x: 1, y: 1)
    ]

    /// `progress` 0...1 lights the ridge from left to right (launch sweep). Clip `ctx` to the dial face first if needed.
    static func draw(_ ctx: GraphicsContext, in rect: CGRect, isLit: Bool, progress: Double, palette: HUDPalette) {
        let points = outline.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) }
        var silhouette = Path()
        silhouette.addLines(points)

        if palette.isHighContrast {
            ctx.stroke(silhouette, with: .color(palette.hairline), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            return
        }

        ctx.fill(silhouette, with: .color(palette.ridgeLo))
        let lit = progress.isFinite ? min(max(progress, 0), 1) : 0
        guard isLit, lit > 0 else { return }

        // Rising facets catch the light; falling facets stay ridgeLo.
        var rising = Path()
        for (a, b) in zip(points, points.dropFirst()) where b.y < a.y {
            rising.addLines([a, b, CGPoint(x: b.x, y: rect.maxY), CGPoint(x: a.x, y: rect.maxY)])
            rising.closeSubpath()
        }
        var light = ctx
        light.clip(to: Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width * CGFloat(lit), height: rect.height)))
        light.fill(rising, with: .linearGradient(Gradient(colors: [palette.ridgeHi, palette.ridgeMid]),
                                                 startPoint: CGPoint(x: rect.midX, y: rect.minY),
                                                 endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
    }
}

/// Static ridge drawing for empty states. Give it a frame (about 3:1).
struct HUDRidge: View {
    var isLit: Bool = true
    var progress: Double = 1
    @Environment(\.hudPalette) private var palette

    var body: some View {
        let palette = palette
        Canvas { ctx, size in
            HUDRidgeRenderer.draw(ctx, in: CGRect(origin: .zero, size: size), isLit: isLit, progress: progress,
                                  palette: palette)
        }
        .accessibilityHidden(true)
    }
}
