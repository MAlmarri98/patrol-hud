import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';

import '../../../app/app_scope.dart';
import '../../../core/elm/consult_ii_metrics.dart';
import '../../../core/interfaces.dart';
import '../../../core/vehicle/app_settings.dart';
import '../../../core/vehicle/dashboard_page.dart';
import '../../components/hud_chart.dart';
import '../../kit/arc_gauge_renderer.dart';
import '../../kit/hud_components.dart';
import '../../kit/hud_fonts.dart';
import '../../kit/hud_theme.dart';
import '../../kit/material.dart';
import 'widget_source_info.dart';

/// Moving graph of one value (DESIGN 14.5): the line is redrawn as time passes,
/// the points are read from the history twice per second.
class GraphWidget extends StatefulWidget {
  const GraphWidget({
    super.key,
    required this.source,
    required this.span,
    required this.sample,
    required this.isWide,
    required this.isActive,
    this.fillsHeight = false,
    this.onSummary,
  });

  final WidgetSource source;
  final GraphSpan span;
  final WidgetSample sample;
  final bool isWide;
  final bool isActive;

  /// Sideways: the plot takes the height the card has left.
  final bool fillsHeight;
  final ValueChanged<String>? onSummary;

  @override
  State<GraphWidget> createState() => _GraphWidgetState();
}

/// What the plot draws; replaced twice per second.
class _GraphData {
  const _GraphData({
    this.points = const <HUDChartPoint>[],
    this.average,
    this.axis = const NumRange(0, 1),
    this.loadedAt,
  });

  final List<HUDChartPoint> points;
  final double? average;
  final NumRange axis;
  final DateTime? loadedAt;
}

class _GraphWidgetState extends State<GraphWidget>
    with SingleTickerProviderStateMixin {
  final GraphScaler _scaler = GraphScaler();
  final ValueNotifier<int> _frame = ValueNotifier<int>(0);
  _GraphData _data = const _GraphData();
  Timer? _timer;
  Ticker? _ticker;
  bool _started = false;
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = HUDTheme.reduceMotion(context);
    if (!_started) {
      _started = true;
      _restart();
    } else {
      _updateTicker();
    }
  }

  @override
  void didUpdateWidget(GraphWidget old) {
    super.didUpdateWidget(old);
    if (old.source != widget.source ||
        old.span != widget.span ||
        old.isActive != widget.isActive) {
      _restart();
    }
  }

  /// Called while building, so the data is replaced without setState.
  void _restart() {
    _timer?.cancel();
    _timer = null;
    _scaler.reset();
    _data = _read();
    _reportSummary(_data);
    if (widget.isActive) {
      _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
        if (!mounted) return;
        final next = _read();
        setState(() => _data = next);
        _reportSummary(next);
      });
    }
    _updateTicker();
  }

  void _updateTicker() {
    final runs = widget.isActive && !_reduceMotion;
    final ticker = _ticker ??= createTicker((_) => _frame.value += 1);
    if (runs && !ticker.isActive) {
      unawaited(ticker.start());
    } else if (!runs && ticker.isActive) {
      ticker.stop();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ticker?.dispose();
    _frame.dispose();
    super.dispose();
  }

  _GraphData _read() {
    final app = AppScope.read(context);
    final now = app.services.time.now();
    final raw = app
        .history(widget.source, widget.span)
        .where((point) => point.value.isFinite)
        .toList();
    if (raw.isEmpty) return _GraphData(loadedAt: now);
    var low = raw.first.value;
    var high = raw.first.value;
    var sum = 0.0;
    for (final point in raw) {
      low = math.min(low, point.value);
      high = math.max(high, point.value);
      sum += point.value;
    }
    final points = <HUDChartPoint>[
      for (final (index, point) in raw.indexed)
        HUDChartPoint(
            id: index,
            date: point.date,
            value: point.value,
            segment: point.segment),
    ];
    final axis = _scaler.update(
        GraphScaler.fit(
            low: low,
            high: high,
            source: widget.source,
            range: widget.sample.info.range),
        now);
    return _GraphData(
      points: HUDChartPoint.decimated(points, limit: 300),
      average: raw.length > 1 ? sum / raw.length : null,
      axis: axis,
      loadedAt: now,
    );
  }

  void _reportSummary(_GraphData data) {
    final report = widget.onSummary;
    if (report == null) return;
    final average = data.average;
    var text = '';
    if (average != null && data.points.isNotEmpty) {
      final info = widget.sample.info;
      final values = data.points.map((point) => point.value);
      text = 'average ${info.number(average)}, '
          'lowest ${info.number(values.reduce(math.min))}, '
          'highest ${info.number(values.reduce(math.max))}';
    }
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) report(text);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final sample = widget.sample;
    final average = _data.average;
    final plot = ExcludeSemantics(child: _plot(context, p));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            HUDValueText(sample.text,
                unit: sample.unit,
                size: widget.isWide
                    ? HUDTheme.cardValueSize
                    : HUDTheme.tileValueSize,
                severity: sample.severity,
                isStale: !sample.isFresh),
            if (average != null)
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                          color: p.reference, shape: BoxShape.circle),
                    ),
                    Text('Avg ${sample.info.number(average)}',
                        maxLines: 1,
                        style: HUDTheme.unit.copyWith(
                            color: p.reference,
                            fontFeatures: const [
                              FontFeature.tabularFigures()
                            ])),
                  ],
                ),
              ),
          ],
        ),
        if (widget.fillsHeight) Expanded(child: plot) else plot,
      ],
    );
  }

  Widget _plot(BuildContext context, HUDPalette p) {
    final settings = AppScope.of(context).settings;
    final isFuel = widget.source.metricKey == ConsultIIMetrics.fuelEconomy.key;
    final severity = widget.sample.severity;
    final canvas = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        _yLabels(p),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              ClipRect(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _GraphPainter(
                      frame: _frame,
                      data: _data,
                      seconds: widget.span.duration.inMilliseconds / 1000,
                      still: !widget.isActive || _reduceMotion,
                      now: AppScope.read(context).services.time.now,
                      isWide: widget.isWide,
                      line: severity == HUDSeverity.normal
                          ? p.accent
                          : severity.color(p),
                      target: widget.isWide && isFuel
                          ? settings.fuelTargetLitersPer100
                          : null,
                      palette: p,
                    ),
                  ),
                ),
              ),
              if (_data.points.length < 2)
                Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Graph fills as you drive',
                        maxLines: 1,
                        style: HUDFonts.caption2
                            .copyWith(color: p.textSecondary)),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    final axisStyle = HUDTheme.axis.copyWith(color: p.textSecondary);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 2,
      children: [
        if (widget.fillsHeight)
          Expanded(child: canvas)
        else
          SizedBox(height: widget.isWide ? 112 : 64, child: canvas),
        if (widget.isWide)
          Padding(
            padding: const EdgeInsets.only(left: 40),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                    child: HUDFitText('-${widget.span.minutes} min',
                        style: axisStyle)),
                Flexible(
                    child: HUDFitText('Now',
                        style: axisStyle, alignment: Alignment.centerRight)),
              ],
            ),
          ),
      ],
    );
  }

  Widget _yLabels(HUDPalette p) {
    final axis = _data.axis;
    final step = axis.max - axis.min;
    final decimals =
        (step < 10 && step != step.roundToDouble()) || step < 4 ? 1 : 0;
    final values = [
      axis.max,
      if (widget.isWide) (axis.max + axis.min) / 2,
      axis.min,
    ];
    return Opacity(
      opacity: _data.points.isEmpty ? 0 : 1,
      child: SizedBox(
        width: widget.isWide ? 34 : 24,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final value in values)
              Flexible(
                child: HUDFitText(value.toStringAsFixed(decimals),
                    alignment: Alignment.centerRight,
                    style: HUDTheme.axis.copyWith(color: p.textSecondary)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Keeps the vertical scale calm: it grows at once and shrinks only after 5 s.
class GraphScaler {
  NumRange? _current;
  DateTime? _smallerSince;

  void reset() {
    _current = null;
    _smallerSince = null;
  }

  NumRange update(NumRange wanted, DateTime now) {
    final current = _current;
    if (current == null) {
      _smallerSince = null;
      return _current = wanted;
    }
    if (wanted.min == current.min && wanted.max == current.max) {
      _smallerSince = null;
      return current;
    }
    if (wanted.min < current.min || wanted.max > current.max) {
      _smallerSince = null;
      return _current = NumRange(math.min(wanted.min, current.min),
          math.max(wanted.max, current.max));
    }
    final since = _smallerSince ??= now;
    if (now.difference(since) >= const Duration(seconds: 5)) {
      _smallerSince = null;
      return _current = wanted;
    }
    return current;
  }

  /// Clean axis around the points, with a smallest height per kind of value.
  static NumRange fit({
    required double low,
    required double high,
    required WidgetSource source,
    required NumRange? range,
  }) {
    double lo;
    double hi;
    if (source.metricKey == ConsultIIMetrics.fuelEconomy.key) {
      lo = 0;
      hi = (high * 1.1).clamp(4.0, 40.0).toDouble();
    } else {
      final pad = (high - low) * 0.1;
      lo = low - pad;
      hi = high + pad;
      final least = _minimumHeight(source, range, low, high);
      if (hi - lo < least) {
        final mid = (hi + lo) / 2;
        lo = mid - least / 2;
        hi = mid + least / 2;
      }
      if (low >= 0 && lo < 0) {
        hi -= lo;
        lo = 0;
      }
    }
    final step = cleanStep((hi - lo) / 4);
    final bottom = (lo / step).floorToDouble() * step;
    final top = (hi / step).ceilToDouble() * step;
    return NumRange(bottom, math.max(top, bottom + step));
  }

  static double _minimumHeight(
      WidgetSource source, NumRange? range, double low, double high) {
    final key = source.metricKey;
    if (key == const StandardMetric(MetricID.coolant)) return 20;
    if (key == const StandardMetric(MetricID.voltage)) return 2;
    if (source == const PhoneSource(PhoneValue.altitude)) return 20;
    if (range != null) return math.max((range.max - range.min) * 0.1, 0.1);
    return math.max(math.max(low.abs(), high.abs()) * 0.1, 1);
  }

  /// 1, 2, 5 or 10 times a power of ten, not below [raw].
  static double cleanStep(double raw) {
    if (!raw.isFinite || raw <= 0) return 1;
    final power =
        math.pow(10, (math.log(raw) / math.ln10).floorToDouble()).toDouble();
    final factor = raw / power;
    final clean = factor <= 1
        ? 1
        : factor <= 2
            ? 2
            : factor <= 5
                ? 5
                : 10;
    return clean * power;
  }
}

class _GraphPainter extends CustomPainter {
  _GraphPainter({
    required ValueNotifier<int> frame,
    required this.data,
    required this.seconds,
    required this.still,
    required this.now,
    required this.isWide,
    required this.line,
    required this.target,
    required this.palette,
  }) : super(repaint: frame);

  final _GraphData data;
  final double seconds;

  /// Off screen or reduced motion: the plot moves only with new data.
  final bool still;
  final DateTime Function() now;
  final bool isWide;
  final Color line;
  final double? target;
  final HUDPalette palette;

  static const double _inset = 3;

  @override
  void paint(Canvas canvas, Size size) {
    final height = size.height - _inset * 2;
    if (height <= 0 || size.width <= _inset || seconds <= 0) return;
    final axis = data.axis;
    final span = axis.max - axis.min;

    double y(double value) {
      final fraction = span > 0 ? (value - axis.min) / span : 0.5;
      return _inset + height * (1 - fraction.clamp(0.0, 1.0));
    }

    final rule = Paint()
      ..color = palette.hairline
      ..strokeWidth = 1;
    for (final value in [
      axis.min,
      if (isWide) (axis.min + axis.max) / 2,
      axis.max,
    ]) {
      canvas.drawLine(Offset(0, y(value)), Offset(size.width, y(value)), rule);
    }

    final loadedAt = data.loadedAt;
    if (loadedAt == null || data.points.isEmpty) return;
    var time = loadedAt;
    if (!still) {
      final current = now();
      if (current.isAfter(loadedAt)) time = current;
    }
    // The right end keeps room for the end dot.
    final plotWidth = size.width - _inset;
    double x(DateTime date) =>
        plotWidth *
        (1 - time.difference(date).inMicroseconds / 1000000 / seconds);

    _drawRuns(canvas, size, x, y);
    _drawRules(canvas, size, y);

    final last = data.points.last;
    final end = Offset(x(last.date), y(last.value));
    if (end.dx >= 0) canvas.drawCircle(end, 3, Paint()..color = line);
  }

  void _drawRuns(Canvas canvas, Size size, double Function(DateTime) x,
      double Function(double) y) {
    final stroke = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = palette.isHighContrast ? 3 : 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final area = palette.isHighContrast
        ? null
        : (Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [line.withValues(alpha: 0.16), line.withValues(alpha: 0)],
          ).createShader(Offset.zero & size));

    final points = data.points;
    var start = 0;
    while (start < points.length) {
      var end = start + 1;
      while (
          end < points.length && points[end].segment == points[start].segment) {
        end += 1;
      }
      final first = Offset(x(points[start].date), y(points[start].value));
      if (end - start == 1) {
        canvas.drawRect(Rect.fromCenter(center: first, width: 2, height: 2),
            Paint()..color = line);
      } else {
        final path = Path()..moveTo(first.dx, first.dy);
        var lastX = first.dx;
        for (var i = start + 1; i < end; i++) {
          lastX = x(points[i].date);
          path.lineTo(lastX, y(points[i].value));
        }
        if (area != null) {
          final fill = Path.from(path)
            ..lineTo(lastX, size.height)
            ..lineTo(first.dx, size.height)
            ..close();
          canvas.drawPath(fill, area);
        }
        canvas.drawPath(path, stroke);
      }
      start = end;
    }
  }

  void _drawRules(Canvas canvas, Size size, double Function(double) y) {
    final axis = data.axis;
    final paint = Paint()
      ..color = palette.reference
      ..strokeWidth = 1;
    final style = HUDTheme.axis.copyWith(color: palette.reference);

    final target = this.target;
    if (target != null && target >= axis.min && target <= axis.max) {
      final at = y(target);
      canvas.drawLine(Offset(0, at), Offset(size.width, at), paint);
      final text = HUDTextCache.layout('Target', style);
      text.paint(canvas, Offset(2, at > 16 ? at - text.height - 1 : at + 1));
    }

    final average = data.average;
    if (average != null) {
      final at = y(average);
      for (var dx = 0.0; dx < size.width; dx += 8) {
        canvas.drawLine(
            Offset(dx, at), Offset(math.min(dx + 4, size.width), at), paint);
      }
      if (isWide) {
        final text = HUDTextCache.layout('Avg', style);
        text.paint(
            canvas,
            Offset(size.width * 0.5 - text.width / 2,
                at > 16 ? at - text.height - 1 : at + 1));
      }
    }
  }

  @override
  bool shouldRepaint(_GraphPainter old) =>
      old.data != data ||
      old.seconds != seconds ||
      old.still != still ||
      old.isWide != isWide ||
      old.line != line ||
      old.target != target ||
      old.palette != palette;
}
