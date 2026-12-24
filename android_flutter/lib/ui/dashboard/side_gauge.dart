import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;

import '../../app/app_scope.dart';
import '../../core/interfaces.dart';
import '../components/hud_list.dart';
import '../kit/arc_gauge_renderer.dart';
import '../kit/arc_gauge_shape.dart';
import '../kit/hud_components.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import 'gauge_motion.dart';
import 'hold_button.dart';
import 'metric_info.dart';

/// Size family of a [SideGauge].
enum SideGaugeStyle {
  /// Arc card under the hero dial.
  card,

  /// Small tile with a straight scale.
  tile,
}

/// One reading as a card with an arc, or as a small tile.
class SideGauge extends StatelessWidget {
  const SideGauge({
    super.key,
    required this.metric,
    this.style = SideGaugeStyle.card,
    this.sweepDelay = 0,
    this.regular = false,
    this.onSelect,
    this.onLongPress,
  });

  final MetricKey metric;
  final SideGaugeStyle style;
  final double sweepDelay;

  /// Wider phones get the larger arc.
  final bool regular;
  final ValueChanged<MetricKey>? onSelect;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final snapshot = HeldSnapshotScope.of(context) ?? app.snapshot;
    final info = MetricInfo.info(metric, app.settings);
    final reading = snapshot.reading(metric);
    final severity = snapshot.level(metric).hudSeverity;
    final select = onSelect;

    final spoken = StringBuffer(reading.status == ReadingStatus.unsupported
        ? 'Not supported by this vehicle'
        : info.spoken(reading));
    if (reading.status == ReadingStatus.stale) spoken.write(', stale');
    if (severity != HUDSeverity.normal) spoken.write(', ${severity.spoken}');

    final bool isCard = switch (style) {
      SideGaugeStyle.card => true,
      SideGaugeStyle.tile => false,
    };
    return Semantics(
      button: true,
      label: info.name,
      value: spoken.toString(),
      hint: 'Opens details',
      excludeSemantics: true,
      onTap: () => select?.call(metric),
      onLongPress: onLongPress,
      child: HoldButton(
        onTap: () => select?.call(metric),
        onHold: onLongPress,
        child: hudCard(
          padding: EdgeInsets.all(isCard ? 12 : 10),
          severity: severity,
          child: hudTextCap(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: isCard ? 108 : 92),
              child: isCard
                  ? _CardBody(
                      info: info,
                      reading: reading,
                      severity: severity,
                      sweepDelay: sweepDelay,
                      side: regular ? 132 : 108,
                      bands: info.bandsResolved(app.settings.alerts.rules),
                    )
                  : _TileBody(
                      info: info,
                      reading: reading,
                      severity: severity,
                      sweepDelay: sweepDelay,
                      marks: info.thresholdMarks(app.settings.alerts.rules),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CardBody extends StatelessWidget {
  const _CardBody({
    required this.info,
    required this.reading,
    required this.severity,
    required this.sweepDelay,
    required this.side,
    required this.bands,
  });

  final MetricInfo info;
  final Reading reading;
  final HUDSeverity severity;
  final double sweepDelay;
  final double side;
  final List<ArcBand> bands;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        // The arc is open at the bottom, so only its upper part takes room.
        SizedBox(
          width: side,
          height: side * 0.82,
          child: OverflowBox(
            alignment: Alignment.topCenter,
            minWidth: side,
            maxWidth: side,
            minHeight: side,
            maxHeight: side,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: _LiveFraction(
                    info: info,
                    sweepDelay: sweepDelay,
                    builder: (context, fraction) => CustomPaint(
                      painter: _SideArcPainter(
                        fraction: fraction,
                        zero: info.zeroFraction,
                        severity: severity,
                        bands: bands,
                        palette: p,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.only(top: side * 0.08),
                  child: SizedBox(
                    width: side * 0.68,
                    child: hudTextCap(
                      maxScale: 1.24,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          HUDValueText(
                            info.text(reading),
                            size: HUDTheme.cardValueSize,
                            severity: severity,
                            isStale: reading.status != ReadingStatus.fresh,
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              info.unit.isEmpty ? ' ' : info.unit,
                              maxLines: 1,
                              softWrap: false,
                              style: HUDTheme.unit
                                  .copyWith(color: p.textSecondary),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Row(
          spacing: 4,
          children: [
            _SeveritySlot(severity),
            Expanded(
              child: HUDLabel(info.label, textAlign: TextAlign.center),
            ),
            const SizedBox(width: 14),
          ],
        ),
        _StatusCaption(reading, alignment: Alignment.center),
      ],
    );
  }
}

class _TileBody extends StatelessWidget {
  const _TileBody({
    required this.info,
    required this.reading,
    required this.severity,
    required this.sweepDelay,
    required this.marks,
  });

  final MetricInfo info;
  final Reading reading;
  final HUDSeverity severity;
  final double sweepDelay;
  final List<ScaleMark> marks;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final isFresh = reading.status == ReadingStatus.fresh;
    final Color valueColor;
    if (!isFresh) {
      valueColor = p.stale;
    } else {
      valueColor = severity == HUDSeverity.normal
          ? p.textPrimary
          : severity.color(p);
    }
    final labelStyle = HUDTheme.label.copyWith(color: p.textSecondary);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: [
            Expanded(
              // The empty text keeps room for two lines in every tile.
              child: Stack(children: [
                Text(' \n ', maxLines: 2, style: labelStyle),
                Text(info.label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: labelStyle),
              ]),
            ),
            _SeveritySlot(severity),
          ],
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            spacing: 3,
            children: [
              Text(info.text(reading),
                  maxLines: 1,
                  softWrap: false,
                  style: HUDTheme.numeral(size: HUDTheme.tileValueSize)
                      .copyWith(color: valueColor)),
              if (info.unit.isNotEmpty)
                Text(info.unit,
                    maxLines: 1,
                    softWrap: false,
                    style: HUDFonts.footnote.copyWith(
                        fontWeight: FontWeight.w500,
                        color: p.textSecondary)),
            ],
          ),
        ),
        _LiveFraction(
          info: info,
          sweepDelay: sweepDelay,
          builder: (context, fraction) => CustomPaint(
            foregroundPainter: _NotchPainter(marks, p),
            child: HUDLinearScale(
              fraction: fraction,
              zero: info.zeroFraction,
              tint: severity.color(p),
            ),
          ),
        ),
        _StatusCaption(reading),
      ],
    );
  }
}

/// The moving part. Only this subtree is rebuilt between readings.
class _LiveFraction extends StatefulWidget {
  const _LiveFraction({
    required this.info,
    required this.sweepDelay,
    required this.builder,
  });

  final MetricInfo info;
  final double sweepDelay;
  final Widget Function(BuildContext context, double? fraction) builder;

  @override
  State<_LiveFraction> createState() => _LiveFractionState();
}

class _LiveFractionState extends GaugeTickerState<_LiveFraction> {
  final GaugeDriver _driver = GaugeDriver(timeConstant: 0.6);
  final ValueNotifier<({double? fraction, double opacity})> _frame =
      ValueNotifier<({double? fraction, double opacity})>(
          (fraction: null, opacity: 1));

  @override
  void onFrame(DateTime now, VehicleSnapshot snapshot) {
    final reading = snapshot.reading(widget.info.key);
    final value = reading.value;
    final sweep = sweepClock?.frame(
        at: now, delay: widget.sweepDelay, reduceMotion: reduceMotion);
    final fraction = _driver.fraction(
      target: reading.status == ReadingStatus.fresh &&
              value != null &&
              value.isFinite
          ? widget.info.fraction(value)
          : null,
      now: now,
      reduceMotion: reduceMotion,
      sweep: sweep,
    );
    _frame.value = (fraction: fraction, opacity: sweep?.tickOpacity ?? 1);
  }

  @override
  void dispose() {
    super.dispose();
    _frame.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: ValueListenableBuilder<({double? fraction, double opacity})>(
          valueListenable: _frame,
          builder: (context, frame, _) => Opacity(
            opacity: frame.opacity.clamp(0.0, 1.0).toDouble(),
            child: widget.builder(context, frame.fraction),
          ),
        ),
      );
}

class _SeveritySlot extends StatelessWidget {
  const _SeveritySlot(this.severity);

  final HUDSeverity severity;

  @override
  Widget build(BuildContext context) {
    final symbol = severity.symbol;
    return SizedBox(
      width: 14,
      height: 15,
      child: symbol == null
          ? null
          : HUDCriticalPulse(
              isActive: severity == HUDSeverity.critical,
              child: Center(
                child: HUDIcon(symbol,
                    size: 12, color: severity.color(HUDThemeScope.of(context))),
              ),
            ),
    );
  }
}

/// "Not supported", "Last ... ago", or an empty line that keeps the height.
class _StatusCaption extends StatefulWidget {
  const _StatusCaption(this.reading, {this.alignment = Alignment.centerLeft});

  final Reading reading;
  final Alignment alignment;

  @override
  State<_StatusCaption> createState() => _StatusCaptionState();
}

class _StatusCaptionState extends State<_StatusCaption> {
  Timer? _timer;

  bool get _counts =>
      widget.reading.status == ReadingStatus.stale &&
      widget.reading.date != null;

  @override
  void initState() {
    super.initState();
    _updateTimer();
  }

  @override
  void didUpdateWidget(_StatusCaption oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateTimer();
  }

  void _updateTimer() {
    if (!_counts) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final date = widget.reading.date;
    final text = switch (widget.reading.status) {
      ReadingStatus.unsupported => 'Not supported',
      ReadingStatus.stale when date != null =>
        'Last ${relativeAge(AppScope.read(context).services.time.now().difference(date))} ago',
      ReadingStatus.stale || ReadingStatus.fresh || ReadingStatus.missing => ' ',
    };
    return HUDFitText(
      text,
      alignment: widget.alignment,
      style: HUDFonts.caption2
          .copyWith(color: HUDThemeScope.of(context).textSecondary),
    );
  }
}

/// "12 sec", "3 min, 5 sec", "2 hr, 10 min".
String relativeAge(Duration age) {
  final s = math.max(age.inSeconds, 0);
  if (s < 60) return '$s sec';
  if (s < 3600) {
    return s % 60 == 0 ? '${s ~/ 60} min' : '${s ~/ 60} min, ${s % 60} sec';
  }
  final m = s % 3600 ~/ 60;
  return m == 0 ? '${s ~/ 3600} hr' : '${s ~/ 3600} hr, $m min';
}

class _NotchPainter extends CustomPainter {
  const _NotchPainter(this.marks, this.palette);

  final List<ScaleMark> marks;
  final HUDPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    for (final mark in marks) {
      final x = (size.width * mark.position - 1)
          .clamp(0.0, math.max(size.width - 2, 0.0))
          .toDouble();
      canvas.drawRect(
          Rect.fromLTWH(x, 1, 2, math.max(size.height - 2, 0.0)),
          Paint()..color = mark.severity.color(palette));
    }
  }

  @override
  bool shouldRepaint(_NotchPainter oldDelegate) =>
      !listEquals(oldDelegate.marks, marks) || oldDelegate.palette != palette;
}

class _SideArcPainter extends CustomPainter {
  const _SideArcPainter({
    required this.fraction,
    required this.zero,
    required this.severity,
    required this.bands,
    required this.palette,
  });

  static const double _start = 150;
  static const double _sweep = 240;

  /// Null = stale or missing, so the track stays empty.
  final double? fraction;
  final double? zero;
  final HUDSeverity severity;
  final List<ArcBand> bands;
  final HUDPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final width = 8 + palette.strokeBoost;
    final center = size.center(Offset.zero);
    // 6 outside the arc is always kept for the bands.
    final radius =
        math.max(math.min(size.width, size.height) / 2 - 6 - width / 2, 1.0);

    void arc(double from, double to, double r, Paint paint) {
      canvas.drawPath(
        ArcGeometry.arc(
          center: center,
          radius: r,
          from: _start + _sweep * from,
          to: _start + _sweep * to,
        ),
        paint,
      );
    }

    void tick(double position, double overhang, Paint paint) {
      final degrees = _start + _sweep * position;
      canvas.drawLine(
        ArcGeometry.point(
            center: center,
            radius: radius - width / 2 - overhang,
            degrees: degrees),
        ArcGeometry.point(
            center: center,
            radius: radius + width / 2 + overhang,
            degrees: degrees),
        paint,
      );
    }

    Paint stroke(double w) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.butt
      ..strokeWidth = w;

    arc(0, 1, radius, stroke(width)..color = palette.segOff);
    for (final band in bands) {
      arc(band.from, band.to, radius + width / 2 + 3,
          stroke(2)..color = band.severity.color(palette));
    }
    final f = fraction;
    final z = zero;
    if (f != null) {
      final from = math.min(z ?? 0.0, f);
      final to = math.max(z ?? 0.0, f);
      if (to > from) {
        final paint = stroke(width);
        if (severity == HUDSeverity.normal && z == null) {
          // Starts 10 degrees early so the gradient seam stays off the arc.
          paint.shader = SweepGradient(
            colors: [palette.accentDim, palette.accent],
            stops: const [0, (_sweep + 10) / 360],
            transform: const GradientRotation((_start - 10) * math.pi / 180),
          ).createShader(Rect.fromCircle(center: center, radius: radius));
        } else {
          paint.color = severity.color(palette);
        }
        arc(from, to, radius, paint);
      }
    }
    if (z != null) tick(z, 1, stroke(2)..color = palette.textSecondary);
    if (f != null) tick(f, 1, stroke(3)..color = palette.needle);
  }

  @override
  bool shouldRepaint(_SideArcPainter oldDelegate) =>
      oldDelegate.fraction != fraction ||
      oldDelegate.zero != zero ||
      oldDelegate.severity != severity ||
      oldDelegate.palette != palette ||
      !listEquals(oldDelegate.bands, bands);
}
