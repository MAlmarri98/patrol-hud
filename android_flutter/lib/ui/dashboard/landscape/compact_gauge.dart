import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;

import '../../../app/app_scope.dart';
import '../../../core/elm/consult_ii_metrics.dart';
import '../../../core/interfaces.dart';
import '../../../core/vehicle/app_settings.dart';
import '../../../core/vehicle/fuel_tank.dart';
import '../../../core/vehicle/landscape_fit.dart';
import '../../../core/vehicle/reading_formatter.dart';
import '../../components/hud_list.dart';
import '../../kit/arc_gauge_renderer.dart';
import '../../kit/arc_gauge_shape.dart';
import '../../kit/hud_components.dart';
import '../../kit/hud_fonts.dart';
import '../../kit/hud_icons.dart';
import '../../kit/hud_theme.dart';
import '../../kit/material.dart';
import '../gauge_motion.dart';
import '../hold_button.dart';
import '../metric_info.dart';

/// One reading of the sideways dashboard, sized by [LandscapeFit]: an arc card, or a tile with a straight
/// scale. The compact styles of SideGauge.swift.
class CompactGauge extends StatelessWidget {
  const CompactGauge({
    super.key,
    required this.metric,
    required this.fit,
    required this.height,
    required this.showsArc,
    this.sweepDelay = 0,
    this.onSelect,
    this.onLongPress,
  });

  final MetricKey metric;
  final LandscapeFit fit;

  /// Outer height of the card.
  final double height;
  final bool showsArc;
  final double sweepDelay;
  final ValueChanged<MetricKey>? onSelect;
  final VoidCallback? onLongPress;

  /// The short labels leave out "(approx.)", so the value itself says it is an estimate.
  bool get _isFuelEstimate =>
      metric == ConsultIIMetrics.fuelEconomy.key ||
      metric == ConsultIIMetrics.fuelRange.key ||
      metric == ConsultIIMetrics.instFuel.key ||
      metric == ConsultIIMetrics.fuelUsed.key;

  Reading _reading(AppController app, VehicleSnapshot snapshot) {
    final reading = snapshot.reading(metric);
    if (metric == ConsultIIMetrics.fuelRange.key && reading.value == null) {
      // The range is known from the tank before the car has sent anything.
      final range = app.fuelTank
          .rangeKm(litersPer100: app.settings.fuelTargetLitersPer100);
      if (range != null) {
        return Reading(value: range, status: ReadingStatus.fresh);
      }
    }
    return reading;
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final snapshot = HeldSnapshotScope.of(context) ?? app.snapshot;
    final info = MetricInfo.info(metric, app.settings);
    final reading = _reading(app, snapshot);
    final severity = snapshot.level(metric).hudSeverity;
    final select = onSelect;
    // Fuel economy switches to L/h at standstill.
    final perHour = metric == ConsultIIMetrics.fuelEconomy.key &&
        app.fuel.display()?.unit == FuelDisplayUnit.litersPerHour;
    final unit = perHour ? 'L/h' : info.unit;

    final plain = info.text(reading);
    final hasValue = plain != ReadingFormatter.placeholder;
    final text = _isFuelEstimate && hasValue ? '\u2248$plain' : plain;

    final spoken = StringBuffer();
    if (reading.status == ReadingStatus.unsupported) {
      spoken.write('Not supported by this vehicle');
    } else {
      if (_isFuelEstimate && hasValue) spoken.write('about ');
      spoken.write(perHour && hasValue ? '$plain L/h' : info.spoken(reading));
    }
    if (reading.status == ReadingStatus.stale) spoken.write(', stale');
    if (severity != HUDSeverity.normal) spoken.write(', ${severity.spoken}');

    final double padding;
    if (showsArc) {
      padding = 6;
    } else {
      padding = fit.tileIsOneRow ? 4 : 2;
    }
    final rules = app.settings.alerts.rules;
    final large = isAccessibilitySize(context);

    // An L/h value does not belong on the L/100 km scale.
    double? target(VehicleSnapshot live) {
      if (perHour && !showsArc) return null;
      final now = _reading(app, live);
      final value = now.value;
      return now.status == ReadingStatus.fresh &&
              value != null &&
              value.isFinite
          ? info.fraction(value)
          : null;
    }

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
          padding: EdgeInsets.all(padding),
          severity: severity,
          child: SizedBox(
            width: double.infinity,
            height: math.max(height - padding * 2, 0.0),
            // The sizes come from the space there is, not from the text size.
            child: MediaQuery.withNoTextScaling(
              child: showsArc
                  ? _ArcBody(
                      fit: fit,
                      info: info,
                      text: text,
                      unit: unit,
                      reading: reading,
                      severity: severity,
                      sweepDelay: sweepDelay,
                      bands: info.bandsResolved(rules),
                      target: target,
                    )
                  : _TileBody(
                      fit: fit,
                      height: height,
                      info: info,
                      text: text,
                      unit: unit,
                      reading: reading,
                      severity: severity,
                      sweepDelay: sweepDelay,
                      marks: info.thresholdMarks(rules),
                      large: large,
                      target: target,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

Color _valueColor(HUDPalette p, Reading reading, HUDSeverity severity) {
  if (reading.status != ReadingStatus.fresh) return p.stale;
  return severity == HUDSeverity.normal ? p.textPrimary : severity.color(p);
}

/// Arc with the value inside and the label in its bottom opening.
class _ArcBody extends StatelessWidget {
  const _ArcBody({
    required this.fit,
    required this.info,
    required this.text,
    required this.unit,
    required this.reading,
    required this.severity,
    required this.sweepDelay,
    required this.bands,
    required this.target,
  });

  final LandscapeFit fit;
  final MetricInfo info;
  final String text;
  final String unit;
  final Reading reading;
  final HUDSeverity severity;
  final double sweepDelay;
  final List<ArcBand> bands;
  final double? Function(VehicleSnapshot snapshot) target;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final side = fit.gaugeArc;
    return Center(
      child: SizedBox(
        width: double.infinity,
        height: side * 0.92,
        child: Stack(
          alignment: Alignment.topCenter,
          children: [
            ArcFrame(
              side: side,
              height: side * 0.92,
              child: LiveFraction(
                target: target,
                sweepDelay: sweepDelay,
                builder: (context, fraction) => CustomPaint(
                  painter: SideArcPainter(
                    fraction: fraction,
                    zero: info.zeroFraction,
                    severity: severity,
                    bands: bands,
                    palette: p,
                    strokeWidth: side * 0.07 + p.strokeBoost,
                  ),
                ),
              ),
            ),
            Positioned(
              top: side * 0.16,
              child: SizedBox(
                width: side * 0.68,
                height: side * 0.60,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(text,
                          maxLines: 1,
                          softWrap: false,
                          style: HUDFonts.digits(
                                  fit.sideValueSize, FontWeight.w600)
                              .copyWith(
                                  height: 1.1,
                                  color: _valueColor(p, reading, severity))),
                      Text(unit.isEmpty ? ' ' : unit,
                          maxLines: 1,
                          softWrap: false,
                          style:
                              HUDFonts.text(fit.sideUnitSize, FontWeight.w500)
                                  .copyWith(
                                      height: 1.1, color: p.textSecondary)),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 4,
                children: [
                  SeveritySlot(severity),
                  Flexible(
                    child: HUDFitText(
                      info.compactLabel,
                      alignment: Alignment.center,
                      style: HUDFonts.text(fit.sideLabelSize, FontWeight.w600)
                          .copyWith(color: p.textSecondary),
                    ),
                  ),
                  const SizedBox(width: 14),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Label and value side by side, or the label on top in narrow columns and at large text sizes.
class _TileBody extends StatelessWidget {
  const _TileBody({
    required this.fit,
    required this.height,
    required this.info,
    required this.text,
    required this.unit,
    required this.reading,
    required this.severity,
    required this.sweepDelay,
    required this.marks,
    required this.large,
    required this.target,
  });

  final LandscapeFit fit;
  final double height;
  final MetricInfo info;
  final String text;
  final String unit;
  final Reading reading;
  final HUDSeverity severity;
  final double sweepDelay;
  final List<ScaleMark> marks;
  final bool large;
  final double? Function(VehicleSnapshot snapshot) target;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final oneRow = fit.tileIsOneRow;
    // Beside the value, a long unit such as L/100 km would take the label's room.
    final unitUnderLabel = oneRow && unit.length > 4;
    final name = info.compactLabel;
    final labelStyle =
        HUDFonts.text(large ? 17 : fit.tileLabelSize, FontWeight.w600)
            .copyWith(height: 1.15, color: p.textSecondary);
    // Only a label of several words may take a second line.
    final twoLines =
        ((oneRow && !unitUnderLabel) || large) && name.contains(' ');

    final label = Row(
      spacing: 4,
      children: [
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (twoLines)
                Text(name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: labelStyle)
              else
                HUDFitText(name, style: labelStyle),
              if (unitUnderLabel)
                HUDFitText(unit,
                    style: HUDFonts.text(12, FontWeight.w500)
                        .copyWith(height: 1.15, color: p.textSecondary)),
            ],
          ),
        ),
        if (severity != HUDSeverity.normal) SeveritySlot(severity),
      ],
    );
    final value = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: oneRow ? Alignment.centerRight : Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        spacing: 3,
        children: [
          Text(text,
              maxLines: 1,
              softWrap: false,
              style: HUDFonts.digits(
                      fit.tileValueSizeFor(height: height), FontWeight.w600)
                  .copyWith(
                      height: 1.1, color: _valueColor(p, reading, severity))),
          if (unit.isNotEmpty && !unitUnderLabel)
            Text(unit,
                maxLines: 1,
                softWrap: false,
                style: HUDFonts.text(fit.tileUnitSize, FontWeight.w500)
                    .copyWith(height: 1.1, color: p.textSecondary)),
        ],
      ),
    );

    final Widget content;
    if (oneRow) {
      // The value goes first; the label takes what is left.
      final inner = math.max(fit.column - 24, 0.0);
      content = Row(
        spacing: 4,
        children: [
          Expanded(child: label),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: inner * 0.66),
            child: value,
          ),
        ],
      );
    } else {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [label, Expanded(child: value)],
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Stack(
        children: [
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.only(bottom: oneRow ? 4 : 3),
              child: content,
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: LiveFraction(
              target: target,
              sweepDelay: sweepDelay,
              builder: (context, fraction) => CustomPaint(
                foregroundPainter: ScaleNotchPainter(marks, p),
                child: HUDLinearScale(
                  fraction: fraction,
                  zero: info.zeroFraction,
                  height: 3,
                  tint: severity.color(p),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A square arc of [side] in a lower frame: the arc is open at the bottom, so that part takes no room.
class ArcFrame extends StatelessWidget {
  const ArcFrame(
      {super.key,
      required this.side,
      required this.height,
      required this.child});

  final double side;
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: side,
        height: height,
        child: OverflowBox(
          alignment: Alignment.topCenter,
          minWidth: side,
          maxWidth: side,
          minHeight: side,
          maxHeight: side,
          child: child,
        ),
      );
}

/// Moves a needle or a bar on the frame clock. Only this subtree is rebuilt between readings.
class LiveFraction extends StatelessWidget {
  const LiveFraction({
    super.key,
    required this.target,
    this.sweepDelay = 0,
    this.sweeps = true,
    this.isActive = true,
    required this.builder,
  });

  /// Where the needle should be, 0...1; null empties the scale.
  final double? Function(VehicleSnapshot snapshot) target;
  final double sweepDelay;

  /// Takes part in the start sweep.
  final bool sweeps;

  /// False stops the frames.
  final bool isActive;
  final Widget Function(BuildContext context, double? fraction) builder;

  @override
  Widget build(BuildContext context) => TickerMode(
        enabled: isActive,
        child: _Live(
          target: target,
          sweepDelay: sweepDelay,
          sweeps: sweeps,
          builder: builder,
        ),
      );
}

class _Live extends StatefulWidget {
  const _Live({
    required this.target,
    required this.sweepDelay,
    required this.sweeps,
    required this.builder,
  });

  final double? Function(VehicleSnapshot snapshot) target;
  final double sweepDelay;
  final bool sweeps;
  final Widget Function(BuildContext context, double? fraction) builder;

  @override
  State<_Live> createState() => _LiveState();
}

class _LiveState extends GaugeTickerState<_Live> {
  final GaugeDriver _driver = GaugeDriver(timeConstant: 0.6);
  final ValueNotifier<({double? fraction, double opacity})> _frame =
      ValueNotifier<({double? fraction, double opacity})>(
          (fraction: null, opacity: 1));

  @override
  void onFrame(DateTime now, VehicleSnapshot snapshot) {
    final sweep = widget.sweeps
        ? sweepClock?.frame(
            at: now, delay: widget.sweepDelay, reduceMotion: reduceMotion)
        : null;
    final fraction = _driver.fraction(
      target: widget.target(snapshot),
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

/// Severity symbol in a fixed place, empty when normal.
class SeveritySlot extends StatelessWidget {
  const SeveritySlot(this.severity, {super.key});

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

/// Threshold notches over a straight scale.
class ScaleNotchPainter extends CustomPainter {
  const ScaleNotchPainter(this.marks, this.palette);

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
  bool shouldRepaint(ScaleNotchPainter oldDelegate) =>
      !listEquals(oldDelegate.marks, marks) || oldDelegate.palette != palette;
}

/// The 240 degree arc of the small gauges.
class SideArcPainter extends CustomPainter {
  const SideArcPainter({
    required this.fraction,
    required this.zero,
    required this.severity,
    required this.bands,
    required this.palette,
    required this.strokeWidth,
  });

  static const double _start = 150;
  static const double _sweep = 240;

  /// Null = stale or missing, so the track stays empty.
  final double? fraction;
  final double? zero;
  final HUDSeverity severity;
  final List<ArcBand> bands;
  final HUDPalette palette;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final width = strokeWidth;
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
  bool shouldRepaint(SideArcPainter oldDelegate) =>
      oldDelegate.fraction != fraction ||
      oldDelegate.zero != zero ||
      oldDelegate.severity != severity ||
      oldDelegate.palette != palette ||
      oldDelegate.strokeWidth != strokeWidth ||
      !listEquals(oldDelegate.bands, bands);
}
