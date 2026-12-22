// WidgetStyles.swift (DESIGN 14.5). Number, bar and round gauge widgets, and the switch over all four styles.
import SwiftUI
import PIDDecoding
import ELM327
import VehicleState

/// Widget content without the card, shared by the page and by the live previews.
struct WidgetContent: View {
    var widget: DashboardWidget
    var sample: WidgetSample
    var isActive: Bool
    /// Full layout: larger digits, gauge with the value beside it, graph with all labels.
    var isWide: Bool
    var showsHeader = true
    var onGraphSummary: (String) -> Void = { _ in }

    @Environment(\.hudPalette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showsHeader { header }
            VStack(alignment: .leading, spacing: 6) {
                switch widget.style {
                case .number: NumberWidget(sample: sample, isWide: isWide)
                case .bar: BarWidget(sample: sample, isWide: isWide, isActive: isActive)
                case .gauge: GaugeWidget(sample: sample, isWide: isWide, isActive: isActive)
                case .graph:
                    GraphWidget(source: widget.source, span: widget.span, sample: sample, isWide: isWide,
                                isActive: isActive, onSummary: onGraphSummary)
                }
                if sample.reading.status == .stale, sample.availability != .unavailable, let date = sample.reading.date {
                    Text("Last \(date, style: .relative) ago")
                        .font(.caption2)
                        .foregroundStyle(palette.stale)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .opacity(sample.availability == .unavailable ? 0.5 : 1)
            if sample.availability == .unavailable {
                Label("Unavailable on this vehicle", systemImage: "slash.circle")
                    .font(.caption2)
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        HStack(spacing: 6) {
            HUDLabel(sample.info.label)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if sample.info.isApproximate { HUDTag("approx.", kind: .reference) }
            Spacer(minLength: 0)
            if let symbol = sample.severity.symbol {
                Image(systemName: symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(sample.severity.color(palette))
            }
            if widget.style == .graph {
                Text(widget.span.title)
                    .font(HUDTheme.axisFont)
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize()
            }
        }
    }
}

struct NumberWidget: View {
    var sample: WidgetSample
    var isWide: Bool

    var body: some View {
        HUDValueText(sample.text, unit: sample.unit, size: isWide ? 48 : HUDTheme.cardValueSize,
                     severity: sample.severity, isStale: !sample.isFresh)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
    }
}

struct BarWidget: View {
    var sample: WidgetSample
    var isWide: Bool
    var isActive: Bool

    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var driver = GaugeDriver(timeConstant: 0.6)

    var body: some View {
        let target = sample.fraction
        let zero = sample.info.zeroFraction
        let marks = sample.info.metric?.thresholdMarks(rules: model.settings.alerts.rules) ?? []
        let tint: Color? = sample.severity == .normal ? nil : sample.severity.color(palette)
        let height: CGFloat = isWide ? 8 : 4
        VStack(alignment: .leading, spacing: 8) {
            HUDValueText(sample.text, unit: sample.unit, size: isWide ? HUDTheme.cardValueSize : HUDTheme.tileValueSize,
                         severity: sample.severity, isStale: !sample.isFresh)
            TimelineView(.animation(paused: !isActive)) { tl in
                HUDLinearScale(fraction: driver.fraction(target: target, now: tl.date, reduceMotion: reduceMotion,
                                                         sweep: nil),
                               zero: zero, height: height, tint: tint)
            }
            .overlay { WidgetNotches(marks: marks) }
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
    }
}

struct GaugeWidget: View {
    var sample: WidgetSample
    var isWide: Bool
    var isActive: Bool

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var driver = GaugeDriver(timeConstant: 0.6)

    @Environment(\.hudPalette) private var palette

    private let side: CGFloat = 108

    var body: some View {
        if isWide {
            HStack(spacing: 16) {
                arc
                    .frame(width: side, height: side)
                    .frame(height: side * 0.86, alignment: .top)
                HUDValueText(sample.text, unit: sample.unit, size: 48,
                             severity: sample.severity, isStale: !sample.isFresh)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            ZStack {
                arc
                HUDValueText(sample.text, size: 30, severity: sample.severity, isStale: !sample.isFresh)
                    .frame(width: side * 0.66)
            }
            .frame(width: side, height: side)
            .overlay(alignment: .bottom) {
                Text(sample.unit)
                    .font(HUDTheme.unitFont)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: side * 0.6)
                    .padding(.bottom, side * 0.12)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var arc: some View {
        let target = sample.fraction
        let bands = sample.info.metric?.bandsResolved(rules: model.settings.alerts.rules) ?? []
        return TimelineView(.animation(paused: !isActive)) { tl in
            WidgetArc(fraction: driver.fraction(target: target, now: tl.date, reduceMotion: reduceMotion, sweep: nil),
                      zero: sample.info.zeroFraction, severity: sample.severity, bands: bands)
        }
        .accessibilityHidden(true)
    }
}

/// 240 degree arc in one Canvas, matching the page 1 side gauges.
private struct WidgetArc: View {
    var fraction: Double?
    var zero: Double?
    var severity: HUDSeverity
    var bands: [ArcBand]
    @Environment(\.hudPalette) private var palette

    var body: some View {
        let palette = palette
        let fraction = fraction
        let zero = zero
        let severity = severity
        let bands = bands
        Canvas { ctx, size in
            let start = 150.0, sweep = 240.0
            let width = 8 + palette.strokeBoost
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) / 2 - 6 - width / 2
            guard radius > 0 else { return }
            func arc(_ a: Double, _ b: Double, _ r: CGFloat) -> Path {
                Path { p in
                    p.addArc(center: center, radius: r, startAngle: .degrees(start + sweep * min(a, b)),
                             endAngle: .degrees(start + sweep * max(a, b)), clockwise: false)
                }
            }
            func tick(_ f: Double, _ color: Color, _ line: CGFloat) {
                let angle = (start + sweep * f) * .pi / 180
                let inner = radius - width / 2 - 1, outer = radius + width / 2 + 1
                var p = Path()
                p.move(to: CGPoint(x: center.x + cos(angle) * inner, y: center.y + sin(angle) * inner))
                p.addLine(to: CGPoint(x: center.x + cos(angle) * outer, y: center.y + sin(angle) * outer))
                ctx.stroke(p, with: .color(color), lineWidth: line)
            }
            ctx.stroke(arc(0, 1, radius), with: .color(palette.segOff), lineWidth: width)
            for band in bands {
                ctx.stroke(arc(band.from, band.to, radius + width / 2 + 3),
                           with: .color(band.severity.color(palette)), lineWidth: 2)
            }
            if let fraction {
                let from = zero ?? 0
                if abs(fraction - from) > 0.002 {
                    let shading: GraphicsContext.Shading
                    if severity == .normal, zero == nil {
                        let gradient = Gradient(stops: [.init(color: palette.accentDim, location: 0),
                                                        .init(color: palette.accent, location: 250.0 / 360.0)])
                        shading = .conicGradient(gradient, center: center, angle: .degrees(start - 10))
                    } else {
                        shading = .color(severity.color(palette))
                    }
                    ctx.stroke(arc(from, fraction, radius), with: shading, lineWidth: width)
                }
                tick(fraction, palette.needle, 3)
            }
            if let zero { tick(zero, palette.textSecondary, 2) }
        }
    }
}

/// Threshold notches over a bar.
private struct WidgetNotches: View {
    var marks: [ScaleMark]
    @Environment(\.hudPalette) private var palette

    var body: some View {
        let palette = palette
        let marks = marks
        Canvas { ctx, size in
            for mark in marks {
                ctx.fill(Path(CGRect(x: size.width * mark.position - 1, y: 0, width: 2, height: size.height)),
                         with: .color(mark.severity.color(palette)))
            }
        }
        .allowsHitTesting(false)
    }
}
