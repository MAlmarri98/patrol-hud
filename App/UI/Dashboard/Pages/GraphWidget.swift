// GraphWidget.swift (DESIGN 14.6). Live line graph: fixed time span, now at the right edge, own scale, gaps stay gaps.
import SwiftUI
import PIDDecoding
import ELM327
import VehicleState

struct GraphWidget: View {
    var source: WidgetSource
    var span: GraphSpan
    var sample: WidgetSample
    var isWide: Bool
    var isActive: Bool
    /// Sideways: the plot takes the height left in the card.
    var fillsHeight = false
    var onSummary: (String) -> Void = { _ in }

    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var data = GraphData()
    @State private var scaler = GraphScaler()

    private struct LoadKey: Equatable {
        var source: WidgetSource
        var span: GraphSpan
        var isActive: Bool
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    value
                    average
                }
                VStack(alignment: .leading, spacing: 2) {
                    value
                    average
                }
            }
            plot
        }
        .task(id: LoadKey(source: source, span: span, isActive: isActive)) {
            // Twice a second at most; the plot itself scrolls at display rate.
            scaler.reset()
            load()
            while isActive, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                if Task.isCancelled { return }
                load()
            }
        }
    }

    private var value: some View {
        HUDValueText(sample.text, unit: sample.unit, size: isWide ? HUDTheme.cardValueSize : HUDTheme.tileValueSize,
                     severity: sample.severity, isStale: !sample.isFresh)
    }

    @ViewBuilder
    private var average: some View {
        if let avg = data.average {
            HStack(spacing: 4) {
                Circle().fill(palette.reference).frame(width: 6, height: 6)
                Text("Avg \(sample.info.number(avg))")
                    .font(HUDTheme.unitFont)
                    .monospacedDigit()
                    .foregroundStyle(palette.reference)
                    .fixedSize()
            }
        }
    }

    private var plotHeight: CGFloat { isWide ? 112 : 64 }

    private var plot: some View {
        VStack(spacing: 2) {
            HStack(spacing: 6) {
                yLabels
                ZStack {
                    canvas
                    if data.points.count < 2 {
                        Text("Graph fills as you drive")
                            .font(.caption2)
                            .foregroundStyle(palette.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                }
            }
            .frame(minHeight: fillsHeight ? 24 : plotHeight, idealHeight: fillsHeight ? 24 : plotHeight,
                   maxHeight: fillsHeight ? .infinity : plotHeight)
            if isWide {
                HStack {
                    Text("-\(span.rawValue) min")
                    Spacer()
                    Text("Now")
                }
                .font(HUDTheme.axisFont)
                .foregroundStyle(palette.textSecondary)
                .padding(.leading, 40)
            }
        }
        .accessibilityHidden(true)
    }

    private var yLabels: some View {
        let axis = data.axis
        let step = axis.upperBound - axis.lowerBound
        let decimals = step < 10 && step != step.rounded() || step < 4 ? 1 : 0
        func text(_ v: Double) -> Text {
            Text(v.formatted(.number.precision(.fractionLength(decimals)).grouping(.never)))
        }
        return VStack(alignment: .trailing) {
            text(axis.upperBound)
            Spacer(minLength: 0)
            if isWide {
                text((axis.upperBound + axis.lowerBound) / 2)
                Spacer(minLength: 0)
            }
            text(axis.lowerBound)
        }
        .font(HUDTheme.axisFont)
        .foregroundStyle(palette.textSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(width: isWide ? 34 : 24, alignment: .trailing)
        .opacity(data.points.isEmpty ? 0 : 1)
    }

    private var canvas: some View {
        let data = data
        let palette = palette
        let seconds = span.seconds
        let isWide = isWide
        let target = isWide && showsTarget ? model.settings.fuelTargetLitersPer100 : nil
        let lineColor = sample.severity == .normal ? palette.accent : sample.severity.color(palette)
        // Reduce Motion: the plot steps with each load instead of scrolling.
        let isStill = !isActive || reduceMotion
        return TimelineView(.animation(paused: isStill)) { tl in
            Canvas { ctx, size in
                let now = isStill ? data.loadedAt : max(tl.date, data.loadedAt)
                Self.draw(data, in: &ctx, size: size, now: now, seconds: seconds, target: target,
                          isWide: isWide, line: lineColor, palette: palette)
            }
        }
        .clipped()
    }

    private var showsTarget: Bool {
        source.metricKey == ConsultIIMetrics.fuelEconomy.key
    }

    private static func draw(_ data: GraphData, in ctx: inout GraphicsContext, size: CGSize, now: Date,
                             seconds: TimeInterval, target: Double?, isWide: Bool, line: Color, palette: HUDPalette) {
        let axis = data.axis
        let height = axis.upperBound - axis.lowerBound
        guard height > 0, size.width > 0 else { return }
        // Room for the round end dot.
        let inset: CGFloat = 3
        let plotWidth = size.width - inset
        let plotHeight = size.height - inset * 2
        func x(_ d: Date) -> CGFloat { plotWidth * (1 - now.timeIntervalSince(d) / seconds) }
        func y(_ v: Double) -> CGFloat {
            inset + plotHeight * (1 - min(max((v - axis.lowerBound) / height, 0), 1))
        }
        func rule(_ v: Double) -> Path {
            Path { p in
                p.move(to: CGPoint(x: 0, y: y(v)))
                p.addLine(to: CGPoint(x: size.width, y: y(v)))
            }
        }

        for v in isWide ? [axis.lowerBound, axis.lowerBound + height / 2, axis.upperBound]
            : [axis.lowerBound, axis.upperBound] {
            ctx.stroke(rule(v), with: .color(palette.hairline), lineWidth: 1)
        }

        var start = 0
        while start < data.points.count {
            var end = start
            while end + 1 < data.points.count, data.points[end + 1].segment == data.points[start].segment { end += 1 }
            let run = data.points[start...end]
            start = end + 1
            guard let first = run.first, let last = run.last else { continue }
            if run.count == 1 {
                ctx.fill(Path(ellipseIn: CGRect(x: x(first.date) - 1, y: y(first.value) - 1, width: 2, height: 2)),
                         with: .color(line))
                continue
            }
            var path = Path()
            path.addLines(run.map { CGPoint(x: x($0.date), y: y($0.value)) })
            if !palette.isHighContrast {
                var area = path
                area.addLine(to: CGPoint(x: x(last.date), y: size.height))
                area.addLine(to: CGPoint(x: x(first.date), y: size.height))
                area.closeSubpath()
                ctx.fill(area, with: .linearGradient(Gradient(colors: [line.opacity(0.16), line.opacity(0)]),
                                                     startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            }
            ctx.stroke(path, with: .color(line),
                       style: StrokeStyle(lineWidth: palette.isHighContrast ? 3 : 2, lineCap: .round, lineJoin: .round))
        }

        if let target, axis.contains(target) {
            ctx.stroke(rule(target), with: .color(palette.reference), lineWidth: 1)
            ctx.draw(Text("Target").font(HUDTheme.axisFont).foregroundStyle(palette.reference),
                     at: CGPoint(x: 2, y: y(target) - 1), anchor: y(target) > 16 ? .bottomLeading : .topLeading)
        }
        if let avg = data.average {
            ctx.stroke(rule(avg), with: .color(palette.reference), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            if isWide {
                ctx.draw(Text("Avg").font(HUDTheme.axisFont).foregroundStyle(palette.reference),
                         at: CGPoint(x: size.width * 0.5, y: y(avg) - 1), anchor: y(avg) > 16 ? .bottom : .top)
            }
        }
        if let last = data.points.last, x(last.date) >= 0 {
            ctx.fill(Path(ellipseIn: CGRect(x: x(last.date) - 3, y: y(last.value) - 3, width: 6, height: 6)),
                     with: .color(line))
        }
    }

    private func load() {
        let now = Date.now
        let raw = model.history(source, span: span).filter { $0.value.isFinite }
        var next = GraphData()
        next.loadedAt = now
        next.points = HUDChartPoint.decimated(raw.enumerated().map {
            HUDChartPoint(id: $0.offset, date: $0.element.date, value: $0.element.value, segment: $0.element.segment)
        }, limit: 300)
        let values = raw.map(\.value)
        if let low = values.min(), let high = values.max() {
            next.average = raw.count > 1 ? values.reduce(0, +) / Double(values.count) : nil
            next.axis = scaler.axis(low: low, high: high, source: source, range: sample.info.range, now: now)
            if let avg = next.average {
                let info = sample.info
                onSummary("average \(info.number(avg)), lowest \(info.number(low)), highest \(info.number(high))")
            }
        }
        data = next
    }
}

private struct GraphData {
    var points: [HUDChartPoint] = []
    var average: Double?
    var axis: ClosedRange<Double> = 0...1
    var loadedAt = Date.now
}

/// Vertical scale: grows at once, shrinks only after 5 s, so the line does not jump about.
private final class GraphScaler {
    private var current: ClosedRange<Double>?
    private var smallerSince: Date?

    func reset() { current = nil; smallerSince = nil }

    func axis(low: Double, high: Double, source: WidgetSource, range: ClosedRange<Double>?, now: Date) -> ClosedRange<Double> {
        let wanted = Self.fit(low: low, high: high, source: source, range: range)
        guard let held = current else { current = wanted; return wanted }
        if wanted == held { smallerSince = nil; return held }
        if wanted.lowerBound < held.lowerBound || wanted.upperBound > held.upperBound {
            let grown = min(wanted.lowerBound, held.lowerBound)...max(wanted.upperBound, held.upperBound)
            current = grown
            smallerSince = nil
            return grown
        }
        guard let since = smallerSince else { smallerSince = now; return held }
        guard now.timeIntervalSince(since) >= 5 else { return held }
        current = wanted
        smallerSince = nil
        return wanted
    }

    private static func fit(low: Double, high: Double, source: WidgetSource, range: ClosedRange<Double>?) -> ClosedRange<Double> {
        let isEconomy = source.metricKey == ConsultIIMetrics.fuelEconomy.key
        var lo = low, hi = high
        if isEconomy {
            lo = 0
            hi = min(max(high * 1.1, 4), 40)
        } else {
            let pad = (high - low) * 0.1
            lo -= pad
            hi += pad
            let least = minimumHeight(source: source, high: max(abs(low), abs(high)), range: range)
            if hi - lo < least {
                let mid = (hi + lo) / 2
                lo = mid - least / 2
                hi = mid + least / 2
            }
            if low >= 0, lo < 0 { hi -= lo; lo = 0 }
        }
        let step = cleanStep((hi - lo) / 4)
        let bottom = (lo / step).rounded(.down) * step
        let top = (hi / step).rounded(.up) * step
        return bottom...max(top, bottom + step)
    }

    private static func minimumHeight(source: WidgetSource, high: Double, range: ClosedRange<Double>?) -> Double {
        if case .metric(.standard(let id)) = source {
            if id == .coolant { return 20 }
            if id == .voltage { return 2 }
        }
        if source == .phone(.altitude) { return 20 }
        if let range { return max((range.upperBound - range.lowerBound) * 0.1, 0.1) }
        return max(high * 0.1, 1)
    }

    private static func cleanStep(_ raw: Double) -> Double {
        guard raw.isFinite, raw > 0 else { return 1 }
        let base = pow(10, (log10(raw)).rounded(.down))
        let m = raw / base
        return base * (m <= 1 ? 1 : m <= 2 ? 2 : m <= 5 ? 5 : 10)
    }
}
