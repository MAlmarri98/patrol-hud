import 'dart:math' as math;

import '../../core/interfaces.dart';
import '../kit/arc_gauge_renderer.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';

/// One recorded value. Points with the same [segment] are joined by the line.
class HUDChartPoint extends Value {
  const HUDChartPoint(
      {required this.id,
      required this.date,
      required this.value,
      this.segment = 0});

  final int id;
  final DateTime date;
  final double value;
  final int segment;

  @override
  List<Object?> get props => [id, date, value, segment];

  static double _seconds(DateTime a, DateTime b) =>
      b.difference(a).inMicroseconds / 1e6;

  /// Starts a new segment wherever samples are missing, so the line never
  /// bridges a gap.
  static List<HUDChartPoint> segmented(
      List<({DateTime date, double value})> samples) {
    final clean = samples.where((s) => s.value.isFinite).toList();
    final steps = <double>[
      for (var i = 1; i < clean.length; i++)
        _seconds(clean[i - 1].date, clean[i].date),
    ]..sort();
    final double median = steps.isEmpty ? 0 : steps[steps.length ~/ 2];
    final double limit = math.max(15, median * 4);
    final out = <HUDChartPoint>[];
    var segment = 0;
    for (var i = 0; i < clean.length; i++) {
      if (i > 0 && _seconds(clean[i - 1].date, clean[i].date) > limit) {
        segment += 1;
      }
      out.add(HUDChartPoint(
          id: i, date: clean[i].date, value: clean[i].value, segment: segment));
    }
    return out;
  }

  /// Keeps the lowest and highest point of each bucket, so peaks survive on
  /// long trips.
  static List<HUDChartPoint> decimated(List<HUDChartPoint> points,
      {int limit = 800}) {
    if (points.length <= limit || limit < 4) return points;
    final bucket = math.max(points.length * 2 ~/ limit, 2);
    final out = <HUDChartPoint>[];
    var start = 0;
    while (start < points.length) {
      final segment = points[start].segment;
      var end = start;
      var low = points[start];
      var high = points[start];
      while (end < points.length &&
          end - start < bucket &&
          points[end].segment == segment) {
        if (points[end].value < low.value) low = points[end];
        if (points[end].value > high.value) high = points[end];
        end += 1;
      }
      if (low.id == high.id) {
        out.add(low);
      } else {
        out.add(low.id < high.id ? low : high);
        out.add(low.id < high.id ? high : low);
      }
      start = end;
    }
    return out;
  }
}

/// Horizontal threshold line. The label says what it is, so colour is never
/// the only signal.
class HUDChartRule extends Value {
  const HUDChartRule(
      {required this.id,
      required this.value,
      required this.label,
      required this.severity});

  final int id;
  final double value;
  final String label;
  final HUDSeverity severity;

  @override
  List<Object?> get props => [id, value, label, severity];
}

/// A line across the plot, as it is drawn.
class HUDReferenceRule extends Value {
  const HUDReferenceRule({
    required this.value,
    required this.label,
    required this.color,
    this.isDashed = false,
    this.isLeading = true,
    this.isAbove = true,
  });

  final double value;
  final String label;
  final Color color;
  final bool isDashed;
  final bool isLeading;
  final bool isAbove;

  @override
  List<Object?> get props =>
      [value, label, color, isDashed, isLeading, isAbove];
}

/// Line chart over time, shared by the trip and fuel charts.
Widget hudChart({
  required List<HUDChartPoint> points,
  required double lower,
  required double upper,
  required double height,
  List<double>? yTicks,
  int xTickCount = 4,
  List<HUDReferenceRule> rules = const [],
  String? yLabel,
  bool isSmooth = false,
}) =>
    _HUDPlot(
      points: points,
      lower: lower,
      upper: upper,
      height: height,
      yTicks: yTicks,
      xTickCount: xTickCount,
      rules: rules,
      yLabel: yLabel,
      isSmooth: isSmooth,
    );

class _HUDPlot extends StatelessWidget {
  const _HUDPlot({
    required this.points,
    required this.lower,
    required this.upper,
    required this.height,
    required this.yTicks,
    required this.xTickCount,
    required this.rules,
    required this.yLabel,
    required this.isSmooth,
  });

  final List<HUDChartPoint> points;
  final double lower;
  final double upper;
  final double height;
  final List<double>? yTicks;
  final int xTickCount;
  final List<HUDReferenceRule> rules;
  final String? yLabel;
  final bool isSmooth;

  @override
  Widget build(BuildContext context) {
    final scaled = MediaQuery.textScalerOf(context).scale(11);
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _PlotPainter(
          points: points,
          lower: lower,
          upper: upper,
          yTicks: yTicks ?? HUDAxis.ticks(lower, upper, 4),
          xTickCount: xTickCount,
          rules: rules,
          yLabel: yLabel,
          isSmooth: isSmooth,
          palette: HUDThemeScope.of(context),
          fontSize: scaled,
        ),
      ),
    );
  }
}

/// Round tick positions.
abstract final class HUDAxis {
  static List<double> ticks(double lower, double upper, int count) {
    final span = upper - lower;
    if (!span.isFinite || span <= 0 || count < 1) return const [];
    final raw = span / count;
    final power =
        math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
    var step = power * 10;
    for (final m in const <double>[1, 2, 5]) {
      if (power * m >= raw) {
        step = power * m;
        break;
      }
    }
    final first = (lower / step).ceil();
    final last = (upper / step).floor();
    return [for (var i = first; i <= last; i++) i * step];
  }

  static String label(double value, List<double> all) {
    final step = all.length > 1 ? (all[1] - all[0]).abs() : 1.0;
    final decimals = step >= 1 ? 0 : (step >= 0.1 ? 1 : 2);
    final text = value.toStringAsFixed(decimals);
    return (double.tryParse(text) ?? 0) == 0
        ? 0.0.toStringAsFixed(decimals)
        : text;
  }

  static const List<int> _timeSteps = [
    60, 120, 300, 600, 900, 1800, 3600, 7200, 10800, 21600, 43200, 86400, //
  ];

  /// Whole local clock times inside the range.
  static List<DateTime> times(DateTime from, DateTime to, int count) {
    final span = to.difference(from).inSeconds;
    if (span <= 0 || count < 1) return [from];
    var step = _timeSteps.last;
    for (final s in _timeSteps) {
      if (s * count >= span) {
        step = s;
        break;
      }
    }
    while (step * count * 2 < span) {
      step *= 2;
    }
    final offset = from.toLocal().timeZoneOffset.inSeconds;
    final start = from.millisecondsSinceEpoch ~/ 1000 + offset;
    var t = (start / step).ceil() * step - offset;
    final end = to.millisecondsSinceEpoch ~/ 1000;
    final out = <DateTime>[];
    while (t <= end) {
      out.add(DateTime.fromMillisecondsSinceEpoch(t * 1000, isUtc: true));
      t += step;
    }
    return out.isEmpty ? [from] : out;
  }

  static String clock(DateTime date) {
    final d = date.toLocal();
    return '${d.hour.toString().padLeft(2, '0')}:'
        '${d.minute.toString().padLeft(2, '0')}';
  }
}

class _PlotPainter extends CustomPainter {
  const _PlotPainter({
    required this.points,
    required this.lower,
    required this.upper,
    required this.yTicks,
    required this.xTickCount,
    required this.rules,
    required this.yLabel,
    required this.isSmooth,
    required this.palette,
    required this.fontSize,
  });

  final List<HUDChartPoint> points;
  final double lower;
  final double upper;
  final List<double> yTicks;
  final int xTickCount;
  final List<HUDReferenceRule> rules;
  final String? yLabel;
  final bool isSmooth;
  final HUDPalette palette;
  final double fontSize;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty || upper <= lower) return;
    final style = HUDTheme.axis
        .copyWith(color: palette.textSecondary, fontSize: fontSize);
    final yTexts = [
      for (final t in yTicks)
        HUDTextCache.layout(HUDAxis.label(t, yTicks), style),
    ];
    var yWidth = 0.0;
    for (final t in yTexts) {
      yWidth = math.max(yWidth, t.width);
    }
    final lineHeight = HUDTextCache.layout('0', style).height;
    final name = yLabel;
    final top = name == null ? 0.0 : lineHeight + 4;
    final plot = Rect.fromLTRB(0, top, math.max(1, size.width - yWidth - 6),
        math.max(top + 1, size.height - lineHeight - 4));
    if (name != null) {
      final t = HUDTextCache.layout(name, style);
      t.paint(canvas, Offset(size.width - t.width, 0));
    }

    var from = points.first.date;
    var to = points.last.date;
    if (!to.isAfter(from)) {
      from = from.subtract(const Duration(seconds: 30));
      to = to.add(const Duration(seconds: 30));
    }
    final span = to.difference(from).inMilliseconds.toDouble();
    double x(DateTime d) =>
        plot.left + plot.width * d.difference(from).inMilliseconds / span;
    double y(double v) =>
        plot.bottom -
        plot.height * ((v - lower) / (upper - lower)).clamp(0.0, 1.0);

    final grid = Paint()
      ..color = palette.hairline
      ..strokeWidth = 1;
    for (var i = 0; i < yTicks.length; i++) {
      final dy = y(yTicks[i]);
      canvas.drawLine(Offset(plot.left, dy), Offset(plot.right, dy), grid);
      yTexts[i]
          .paint(canvas, Offset(plot.right + 6, dy - yTexts[i].height / 2));
    }
    var lastEnd = double.negativeInfinity;
    for (final t in HUDAxis.times(from, to, xTickCount)) {
      final text = HUDTextCache.layout(HUDAxis.clock(t), style);
      final left = (x(t) - text.width / 2)
          .clamp(0.0, math.max(0.0, size.width - text.width))
          .toDouble();
      if (left < lastEnd + 6) continue;
      text.paint(canvas, Offset(left, plot.bottom + 4));
      lastEnd = left + text.width;
    }

    canvas.save();
    canvas.clipRect(plot.inflate(2));
    var start = 0;
    while (start < points.length) {
      var end = start + 1;
      while (end < points.length &&
          points[end].segment == points[start].segment) {
        end += 1;
      }
      _segment(canvas, plot, [
        for (var i = start; i < end; i++)
          Offset(x(points[i].date), y(points[i].value)),
      ]);
      start = end;
    }
    canvas.restore();

    for (final rule in rules) {
      if (rule.value < lower || rule.value > upper) continue;
      final dy = y(rule.value);
      final paint = Paint()
        ..color = rule.color
        ..strokeWidth = palette.isHighContrast ? 2 : 1;
      if (rule.isDashed) {
        for (var dx = plot.left; dx < plot.right; dx += 8) {
          canvas.drawLine(Offset(dx, dy),
              Offset(math.min(dx + 4, plot.right), dy), paint);
        }
      } else {
        canvas.drawLine(Offset(plot.left, dy), Offset(plot.right, dy), paint);
      }
      final text = HUDTextCache.layout(rule.label, style);
      text.paint(
        canvas,
        Offset(
          rule.isLeading
              ? plot.left
              : math.max(plot.left, plot.right - text.width),
          rule.isAbove ? dy - text.height - 2 : dy + 2,
        ),
      );
    }
  }

  void _segment(Canvas canvas, Rect plot, List<Offset> at) {
    if (at.length == 1) {
      canvas.drawCircle(at.first, 2.76, Paint()..color = palette.accent);
      return;
    }
    final line = isSmooth ? _monotone(at) : (Path()..addPolygon(at, false));
    if (!palette.isHighContrast) {
      final area = Path.from(line)
        ..lineTo(at.last.dx, plot.bottom)
        ..lineTo(at.first.dx, plot.bottom)
        ..close();
      canvas.drawPath(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              palette.accent.withValues(alpha: 0.16),
              palette.accent.withValues(alpha: 0),
            ],
          ).createShader(plot),
      );
    }
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = palette.accent
        ..strokeWidth = palette.isHighContrast ? 3 : 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  /// Smooth curve that never overshoots the samples.
  static Path _monotone(List<Offset> p) {
    final n = p.length;
    final slopes = <double>[
      for (var i = 0; i < n - 1; i++)
        p[i + 1].dx > p[i].dx
            ? (p[i + 1].dy - p[i].dy) / (p[i + 1].dx - p[i].dx)
            : 0.0,
    ];
    final m = List<double>.filled(n, 0);
    m[0] = slopes.first;
    m[n - 1] = slopes.last;
    for (var i = 1; i < n - 1; i++) {
      final a = slopes[i - 1];
      final b = slopes[i];
      m[i] = a * b <= 0 ? 0 : 2 * a * b / (a + b);
    }
    final path = Path()..moveTo(p.first.dx, p.first.dy);
    for (var i = 0; i < n - 1; i++) {
      final third = (p[i + 1].dx - p[i].dx) / 3;
      path.cubicTo(p[i].dx + third, p[i].dy + m[i] * third, p[i + 1].dx - third,
          p[i + 1].dy - m[i + 1] * third, p[i + 1].dx, p[i + 1].dy);
    }
    return path;
  }

  @override
  bool shouldRepaint(_PlotPainter old) =>
      !identical(old.points, points) ||
      old.lower != lower ||
      old.upper != upper ||
      old.xTickCount != xTickCount ||
      old.yLabel != yLabel ||
      old.isSmooth != isSmooth ||
      old.palette != palette ||
      old.fontSize != fontSize ||
      !deepEquals(old.yTicks, yTicks) ||
      !deepEquals(old.rules, rules);
}

/// A titled chart card with its lowest and highest value.
class HUDTimeChart extends StatelessWidget {
  const HUDTimeChart({
    super.key,
    required this.title,
    required this.unit,
    this.decimals = 0,
    required this.points,
    this.rules = const [],
  });

  final String title;
  final String unit;
  final int decimals;
  final List<HUDChartPoint> points;
  final List<HUDChartRule> rules;

  ({double lower, double upper}) _domain(double low, double high) {
    var bottom = low;
    var top = high;
    for (final r in rules) {
      bottom = math.min(bottom, r.value);
      top = math.max(top, r.value);
    }
    final double span = math.max(top - bottom, decimals > 0 ? 1.0 : 10.0);
    final below = bottom - span * 0.05;
    final double lower = bottom >= 0 ? math.max(0.0, below) : below;
    final double upper =
        math.max(top + span * (rules.isEmpty ? 0.05 : 0.14), lower + span);
    return (lower: lower, upper: upper);
  }

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final label = HUDTheme.label.copyWith(color: p.textSecondary);
    final List<Widget> body;
    if (points.isEmpty) {
      body = [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Center(
            heightFactor: 1,
            child: Text('No data recorded',
                style: HUDFonts.footnote.copyWith(color: p.textSecondary)),
          ),
        ),
      ];
    } else {
      var low = points.first.value;
      var high = low;
      for (final point in points) {
        low = math.min(low, point.value);
        high = math.max(high, point.value);
      }
      final domain = _domain(low, high);
      final lowText = low.toStringAsFixed(decimals);
      final highText = high.toStringAsFixed(decimals);
      final foot = label.copyWith(fontFeatures: HUDTheme.axis.fontFeatures);
      body = [
        Semantics(
          label: '$title chart',
          value: 'Minimum $lowText, maximum $highText $unit',
          child: hudChart(
            points: points,
            lower: domain.lower,
            upper: domain.upper,
            height: 140,
            rules: [
              for (final r in rules)
                HUDReferenceRule(
                  value: r.value,
                  label: r.label,
                  color: r.severity.color(p),
                  isLeading: r.id.isEven,
                ),
            ],
          ),
        ),
        ExcludeSemantics(
          child: Wrap(spacing: 16, runSpacing: 2, children: [
            Text('Min $lowText $unit', style: foot),
            Text('Max $highText $unit', style: foot),
          ]),
        ),
      ];
    }
    return HUDCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(child: HUDLabel(title)),
              const SizedBox(width: 8),
              Text(unit, style: label),
            ],
          ),
          ...body,
        ],
      ),
    );
  }
}
