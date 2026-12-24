import 'dart:async';
import 'dart:math' as math;

import '../../app/app_scope.dart';
import '../../core/interfaces.dart';
import '../../core/vehicle/reading_formatter.dart';
import '../components/hud_list.dart';
import '../kit/arc_gauge_renderer.dart';
import '../kit/arc_gauge_shape.dart';
import '../kit/hud_components.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import '../kit/tapered_arc.dart';
import 'gauge_motion.dart';
import 'metric_info.dart';
import 'speed_limit_sign_view.dart';
import 'speed_readout_driver.dart';

/// Fixed type sizes for the hero dial. Null fields keep the upright sizes.
class HeroTypeSizes {
  const HeroTypeSizes({this.speed, this.unit, this.rpm, this.numeral});

  final double? speed;
  final double? unit;
  final double? rpm;
  final double? numeral;
}

/// What the static dial needs.
typedef _FaceFrame = ({double tickOpacity, double ridge});

/// What moves on every frame.
typedef _HeroFrame = ({
  double? fraction,
  double? peak,
  HUDSeverity severity,
  double outline,
});

typedef _SpeedFrame = ({String text, Color color, bool isOver});

/// The hero dial: engine speed as a tapered arc with a needle, road speed in the middle.
class RPMArcGauge extends StatefulWidget {
  const RPMArcGauge({
    super.key,
    this.landscape = false,
    this.sizes,
    required this.speedDriver,
    this.onSelect,
    this.onLongPress,
  });

  final bool landscape;
  final HeroTypeSizes? sizes;
  final SpeedReadoutDriver speedDriver;
  final ValueChanged<MetricKey>? onSelect;

  /// Called with the peak reset when the dial is held.
  final VoidCallback? onLongPress;

  @override
  State<RPMArcGauge> createState() => _RPMArcGaugeState();
}

class _RPMArcGaugeState extends GaugeTickerState<RPMArcGauge> {
  static const MetricKey _rpmKey = StandardMetric(MetricID.rpm);

  final GaugeDriver _driver = GaugeDriver(timeConstant: 0.25);
  final PeakTracker _peak = PeakTracker();
  final ValueNotifier<_FaceFrame> _face =
      ValueNotifier<_FaceFrame>((tickOpacity: 1, ridge: 0));
  final ValueNotifier<_HeroFrame> _frame = ValueNotifier<_HeroFrame>((
    fraction: null,
    peak: null,
    severity: HUDSeverity.normal,
    outline: 0,
  ));
  final ValueNotifier<_SpeedFrame> _speed = ValueNotifier<_SpeedFrame>((
    text: ReadingFormatter.placeholder,
    color: HUDPalette.standard.stale,
    isOver: false,
  ));

  HUDPalette _palette = HUDPalette.standard;
  DateTime? _tripStartedAt;
  Timer? _longPress;
  bool _suppressTap = false;

  @override
  void didChangeDependencies() {
    _palette = HUDThemeScope.of(context);
    super.didChangeDependencies();
  }

  @override
  void dispose() {
    _longPress?.cancel();
    super.dispose();
    _face.dispose();
    _frame.dispose();
    _speed.dispose();
  }

  static bool _isLive(AppController app) => switch (app.sessionState) {
        SessionIdle() || SessionUnavailable() => false,
        SessionPolling() => true,
        SessionConnecting() ||
        SessionInitializing() ||
        SessionNegotiating() ||
        SessionDiscovering() ||
        SessionWaitingForECU() ||
        SessionReconnecting() =>
          app.settings.transport is DemoTransport,
      };

  static double _maxRPM(AppSettings settings) =>
      math.max(settings.engine.gaugeMaxRPM, 1000.0);

  @override
  void onFrame(DateTime now, VehicleSnapshot snapshot) {
    final app = AppScope.read(context);
    final maxRPM = _maxRPM(app.settings);
    final started = app.tripStartedAt;
    if (started != _tripStartedAt) {
      _tripStartedAt = started;
      _peak.reset();
    }

    final reading = snapshot.reading(_rpmKey);
    final value = reading.value;
    final live =
        reading.status == ReadingStatus.fresh && value != null && value.isFinite
            ? value
            : null;
    final sweep = sweepClock?.frame(
        at: now, delay: 0, reduceMotion: reduceMotion);
    final fraction = _driver.fraction(
      target: live == null ? null : TaperedArc.clamp(live / maxRPM),
      now: now,
      reduceMotion: reduceMotion,
      sweep: sweep,
    );
    _peak.update(live: live, now: now, reduceMotion: reduceMotion);
    final peak = _peak.peak;
    final severity = snapshot.level(_rpmKey).hudSeverity;

    final sweepFraction = sweep?.fraction;
    final double ridge;
    if (_isLive(app)) {
      ridge = sweep != null && sweep.isRising ? sweepFraction ?? 1 : 1;
    } else {
      ridge = sweepFraction ?? 0;
    }
    _face.value = (tickOpacity: sweep?.tickOpacity ?? 1, ridge: ridge);

    final seconds = now.microsecondsSinceEpoch % 1000000 / 1e6;
    _frame.value = (
      fraction: fraction,
      peak: peak != null && live != null && peak - live > 50
          ? TaperedArc.clamp(peak / maxRPM)
          : null,
      severity: severity,
      outline: severity != HUDSeverity.critical
          ? 0
          : (reduceMotion
              ? 1
              : 0.775 + 0.225 * math.sin(2 * math.pi * seconds)),
    );

    final speed = snapshot.standard(MetricID.speed);
    final text = widget.speedDriver.text(speed,
        snapshot: snapshot, gps: app.speedLimit.gpsFix, now: now);
    final color = widget.speedDriver.color(speed,
        isOver: app.speedLimit.isOver, now: now, palette: _palette);
    _speed.value =
        (text: text, color: color, isOver: color == _palette.crit);
  }

  void _pressDown() {
    _suppressTap = false;
    _longPress?.cancel();
    _longPress = Timer(const Duration(milliseconds: 600), () {
      _suppressTap = true;
      _held();
    });
  }

  void _held() {
    _peak.reset();
    widget.onLongPress?.call();
  }

  void _pressEnd() {
    _longPress?.cancel();
    _longPress = null;
  }

  String _spoken(VehicleSnapshot snapshot) {
    final rpm = ReadingFormatter.string(snapshot.reading(_rpmKey), decimals: 0);
    final speed =
        ReadingFormatter.string(snapshot.standard(MetricID.speed), decimals: 0);
    final a =
        rpm == ReadingFormatter.placeholder ? 'RPM no data' : '$rpm RPM';
    final b = speed == ReadingFormatter.placeholder
        ? 'speed no data'
        : '$speed kilometres per hour';
    return '$a, $b';
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final snapshot = HeldSnapshotScope.of(context) ?? app.snapshot;
    final p = HUDThemeScope.of(context);
    final maxRPM = _maxRPM(app.settings);
    final red = TaperedArc.clamp(app.settings.engine.redlineRPM / maxRPM);

    return Semantics(
      button: true,
      label: 'Engine speed and vehicle speed',
      value: _spoken(snapshot),
      hint: 'Long press to reset the peak marker',
      excludeSemantics: true,
      onTap: () => widget.onSelect?.call(_rpmKey),
      onLongPress: _held,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _pressDown(),
        onTapUp: (_) => _pressEnd(),
        onTapCancel: _pressEnd,
        onTap: () {
          if (!_suppressTap) widget.onSelect?.call(_rpmKey);
          _suppressTap = false;
        },
        child: AspectRatio(
          aspectRatio: 1,
          child: LayoutBuilder(
            builder: (context, box) {
              final side = box.biggest.shortestSide;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _FacePainter(
                          frame: _face,
                          palette: p,
                          maxRPM: maxRPM,
                          red: red,
                          redlineRPM: app.settings.engine.redlineRPM,
                          numeral: widget.sizes?.numeral,
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _HeroPainter(
                            frame: _frame, palette: p, red: red),
                      ),
                    ),
                  ),
                  ..._centre(app, snapshot, p, side, box.biggest),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// Puts the middle of [child] at [y] of the dial side.
  Widget _at(double y, double width, double side, Size box, Widget child) =>
      Positioned(
        left: (box.width - width) / 2,
        width: width,
        top: (box.height - side) / 2 + y * side,
        child: FractionalTranslation(
          translation: const Offset(0, -0.5),
          child: child,
        ),
      );

  List<Widget> _centre(AppController app, VehicleSnapshot snapshot,
      HUDPalette p, double side, Size box) {
    final sizes = widget.sizes;
    final rpm = snapshot.reading(_rpmKey);
    final isFresh = rpm.status == ReadingStatus.fresh;
    final severity = snapshot.level(_rpmKey).hudSeverity;
    final rpmSize = sizes?.rpm ?? math.min(24.0, 0.075 * side);
    final signSize = math.max(0.11 * side, 28.0);
    final slot = signSize + 4;
    final unitSize = sizes?.unit;

    return [
      _at(
        0.42,
        0.58 * side,
        side,
        box,
        ValueListenableBuilder<_SpeedFrame>(
          valueListenable: _speed,
          builder: (context, speed, _) => FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              speed.text,
              maxLines: 1,
              textScaler: TextScaler.noScaling,
              style: HUDTheme.numeral(
                      size: sizes?.speed ??
                          HUDTheme.heroSpeedSize(side, widget.landscape))
                  .copyWith(color: speed.color, height: 1),
            ),
          ),
        ),
      ),
      _at(
        0.60,
        0.7 * side,
        side,
        box,
        SizedBox(
          height: signSize,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 6,
            children: [
              SizedBox(
                width: slot,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: ValueListenableBuilder<_SpeedFrame>(
                    valueListenable: _speed,
                    builder: (context, speed, child) =>
                        Opacity(opacity: speed.isOver ? 1 : 0, child: child),
                    child: HUDIcon(HUDIcons.warningFill,
                        size: 14, color: p.crit),
                  ),
                ),
              ),
              Flexible(
                child: hudTextCap(
                  maxScale: 1.24,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'km/h',
                      maxLines: 1,
                      style: (unitSize == null
                              ? HUDTheme.unit
                              : HUDFonts.text(unitSize, FontWeight.w500))
                          .copyWith(color: p.textSecondary),
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: slot,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ListenableBuilder(
                    listenable: ObservableListenable(app.speedLimit),
                    builder: (context, _) {
                      final limit = app.speedLimit.limitKmh;
                      if (limit == null || !limit.isFinite) {
                        return const SizedBox.shrink();
                      }
                      return SpeedLimitSignView(
                        limitKmh: limit.round(),
                        size: signSize,
                        approximate: app.speedLimit.limitIsApproximate,
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      _at(
        0.73,
        0.44 * side,
        side,
        box,
        FittedBox(
          fit: BoxFit.scaleDown,
          child: MediaQuery.withNoTextScaling(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              spacing: 4,
              children: [
                Text(
                  ReadingFormatter.string(rpm, decimals: 0),
                  maxLines: 1,
                  style: HUDTheme.numeral(size: rpmSize).copyWith(
                    color: !isFresh
                        ? p.stale
                        : (severity == HUDSeverity.normal
                            ? p.textPrimary
                            : severity.color(p)),
                  ),
                ),
                Text(
                  'rpm',
                  maxLines: 1,
                  style: HUDFonts.text(
                          math.min(13.0, 0.7 * rpmSize), FontWeight.w500)
                      .copyWith(color: p.textSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
    ];
  }
}

/// Shared measurements of the dial.
class _DialGeometry {
  _DialGeometry(Size size, HUDPalette p)
      : side = size.shortestSide,
        centre = size.center(Offset.zero),
        radius = math.max(size.shortestSide / 2 - 6, 1),
        thin = 8 * size.shortestSide / 360 + p.strokeBoost,
        thick = 18 * size.shortestSide / 360 + p.strokeBoost;

  static const double start = 135;
  static const double sweep = 270;

  final double side;
  final Offset centre;
  final double radius;
  final double thin;
  final double thick;

  double inner(double f) => radius - TaperedArc.thickness(f, thin, thick);

  double degrees(double f) => start + sweep * f;

  Offset at(double r, double f) =>
      ArcGeometry.point(center: centre, radius: r, degrees: degrees(f));

  Rect get bounds => Rect.fromCircle(center: centre, radius: radius);

  Path arc(double from, double to, {bool roundStart = false}) =>
      TaperedArc.path(
        center: centre,
        outerRadius: radius,
        startAngle: start,
        sweep: sweep,
        from: from,
        to: to,
        thicknessStart: thin,
        thicknessEnd: thick,
        roundStart: roundStart,
      );
}

class _FacePainter extends CustomPainter {
  _FacePainter({
    required this.frame,
    required this.palette,
    required this.maxRPM,
    required this.red,
    required this.redlineRPM,
    required this.numeral,
  }) : super(repaint: frame);

  final ValueNotifier<_FaceFrame> frame;
  final HUDPalette palette;
  final double maxRPM;
  final double red;
  final double redlineRPM;
  final double? numeral;

  @override
  void paint(Canvas canvas, Size size) {
    final g = _DialGeometry(size, palette);
    if (g.side <= 40) return;
    _dial(canvas, g);
    canvas.drawPath(g.arc(0, red < 1 ? red : 1, roundStart: true),
        Paint()..color = palette.segOff);
    _redline(canvas, g);
    final opacity = frame.value.tickOpacity;
    if (opacity > 0.01) _ticks(canvas, g, opacity.clamp(0.0, 1.0).toDouble());
  }

  void _dial(Canvas canvas, _DialGeometry g) {
    final ridge = frame.value.ridge;
    final r = g.radius + 3;
    final disc = Rect.fromCircle(center: g.centre, radius: r);
    canvas.drawCircle(
      g.centre,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [palette.dialCentre, palette.dialEdge],
        ).createShader(disc),
    );
    final s = g.side;
    final x = g.centre.dx - s / 2;
    final y = g.centre.dy - s / 2;
    canvas.save();
    canvas.clipPath(Path()..addOval(disc));
    HUDRidgeRenderer.draw(
      canvas,
      Rect.fromLTWH(x + 0.20 * s, y + 0.80 * s, 0.60 * s, 0.18 * s),
      isLit: ridge > 0,
      progress: ridge,
      palette: palette,
    );
    canvas.restore();
    canvas.drawCircle(
      g.centre,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.center,
          colors: [palette.edgeLight, palette.hairline],
        ).createShader(disc),
    );
  }

  /// The red zone in cells of 250 rpm.
  void _redline(Canvas canvas, _DialGeometry g) {
    if (red >= 1) return;
    final halfGap = (1 / g.radius * 180 / math.pi) / _DialGeometry.sweep;
    final paint = Paint()..color = palette.redlineOff;
    var from = math.max(redlineRPM, 0.0);
    while (from < maxRPM - 0.5) {
      final to = math.min(
          ((from / 250 + 0.001).floorToDouble() + 1) * 250, maxRPM);
      canvas.drawPath(
        g.arc(from / maxRPM + halfGap,
            to >= maxRPM ? 1 : to / maxRPM - halfGap),
        paint,
      );
      from = to;
    }
  }

  void _ticks(Canvas canvas, _DialGeometry g, double opacity) {
    final size = numeral ?? (0.045 * g.side).clamp(10.0, 13.0).toDouble();
    final inset = 19 + math.max(size - 13, 0.0) * 0.5;
    final base = HUDTheme.numeral(size: size);
    Color fade(Color c) => c.withValues(alpha: c.a * opacity);
    final major = Paint()
      ..strokeWidth = 2
      ..color = fade(palette.textSecondary);
    final minor = Paint()
      ..strokeWidth = 1
      ..color = fade(palette.hairline);
    for (var v = 0; v <= maxRPM + 0.5; v += 500) {
      final f = v / maxRPM;
      final outer = g.inner(f) - 3;
      if (v % 1000 == 0) {
        canvas.drawLine(g.at(outer, f), g.at(outer - 10, f), major);
        final isRed = red < 1 && f >= red - 0.0001;
        HUDTextCache.drawCentred(
          canvas,
          '${v ~/ 1000}',
          base.copyWith(
              color: fade(isRed ? palette.textPrimary : palette.textSecondary)),
          g.at(outer - inset, f),
        );
      } else if (g.side >= 280) {
        canvas.drawLine(g.at(outer, f), g.at(outer - 5, f), minor);
      }
    }
  }

  @override
  bool shouldRepaint(_FacePainter oldDelegate) =>
      oldDelegate.frame != frame ||
      oldDelegate.palette != palette ||
      oldDelegate.maxRPM != maxRPM ||
      oldDelegate.red != red ||
      oldDelegate.redlineRPM != redlineRPM ||
      oldDelegate.numeral != numeral;
}

class _HeroPainter extends CustomPainter {
  _HeroPainter({required this.frame, required this.palette, required this.red})
      : super(repaint: frame);

  final ValueNotifier<_HeroFrame> frame;
  final HUDPalette palette;
  final double red;

  /// Where the sweep gradients begin, in the gap at the bottom of the dial.
  static const double _seam = 115;

  static double _location(double degrees) =>
      ((degrees - _seam) / 360).clamp(0.0, 1.0).toDouble();

  Shader _sweep(_DialGeometry g, List<Color> colors, List<double> stops) =>
      SweepGradient(
        colors: colors,
        stops: stops,
        transform: const GradientRotation(_seam * math.pi / 180),
      ).createShader(g.bounds);

  @override
  void paint(Canvas canvas, Size size) {
    final g = _DialGeometry(size, palette);
    if (g.side <= 40) return;
    final f = frame.value;
    final fraction = f.fraction;
    if (fraction != null && fraction.isFinite) {
      _moving(canvas, g, TaperedArc.clamp(fraction), f);
    }
    if (f.outline > 0.01) {
      canvas.drawPath(
        g.arc(0, 1, roundStart: true),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = palette.crit.withValues(
              alpha: f.outline.clamp(0.0, 1.0).toDouble()),
      );
    }
  }

  void _moving(Canvas canvas, _DialGeometry g, double at, _HeroFrame f) {
    final needleInner = 0.64 * g.radius;
    if (palette.wake) _wake(canvas, g, at, needleInner);

    final lit = math.min(at, red);
    if (lit > 0.0005) {
      final paint = Paint();
      if (f.severity == HUDSeverity.normal) {
        final first = _location(_DialGeometry.start);
        final end = math.max(first, _location(g.degrees(lit)));
        paint.shader = _sweep(
          g,
          [palette.accentDim, palette.accent, palette.accentHi],
          [first, math.max(first, end - 12 / 360), end],
        );
      } else {
        paint.color = f.severity.color(palette);
      }
      canvas.drawPath(g.arc(0, lit, roundStart: true), paint);
    }
    if (at > red) {
      canvas.drawPath(g.arc(red, at), Paint()..color = palette.crit);
    }

    final peak = f.peak;
    if (peak != null) _peak(canvas, g, peak);
    _needle(canvas, g, at, needleInner);
  }

  void _wake(Canvas canvas, _DialGeometry g, double at, double needleInner) {
    final end = g.degrees(at);
    final span = math.min(40.0, end - _DialGeometry.start);
    if (span < 0.5) return;
    final begin = end - span;
    const steps = 12;
    Offset point(double r, double degrees) =>
        ArcGeometry.point(center: g.centre, radius: r, degrees: degrees);
    final points = <Offset>[
      for (var i = 0; i <= steps; i++)
        point(needleInner, begin + span * i / steps),
      for (var i = steps; i >= 0; i--)
        point(
          g.inner((begin + span * i / steps - _DialGeometry.start) /
              _DialGeometry.sweep),
          begin + span * i / steps,
        ),
    ];
    final from = _location(begin);
    final to = _location(end);
    canvas.drawPath(
      Path()..addPolygon(points, true),
      Paint()
        ..shader = _sweep(
          g,
          [
            palette.accent.withValues(alpha: 0),
            palette.accent.withValues(alpha: 0.22),
            palette.accent.withValues(alpha: 0),
          ],
          [from, to, math.min(to + 0.02, 1)],
        ),
    );
  }

  void _peak(Canvas canvas, _DialGeometry g, double at) {
    canvas.drawLine(
      g.at(g.inner(at), at),
      g.at(g.radius, at),
      Paint()
        ..strokeWidth = 3
        ..color = palette.reference,
    );
    final degrees = g.degrees(at);
    final half = 4 / g.radius * 180 / math.pi;
    Offset point(double r, double d) =>
        ArcGeometry.point(center: g.centre, radius: r, degrees: d);
    canvas.drawPath(
      Path()
        ..addPolygon([
          point(g.radius, degrees),
          point(g.radius + 5.5, degrees - half),
          point(g.radius + 5.5, degrees + half),
        ], true),
      Paint()..color = palette.reference,
    );
  }

  void _needle(Canvas canvas, _DialGeometry g, double at, double inner) {
    final a = g.degrees(at) * math.pi / 180;
    final normal = Offset(-math.sin(a), math.cos(a));
    final from = g.at(inner, at);
    final to = g.at(g.radius, at);
    final path = Path()
      ..addPolygon([
        from + normal * 3.5,
        to + normal * 1.25,
        to - normal * 1.25,
        from - normal * 3.5,
      ], true);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round
        ..color = palette.bg,
    );
    canvas.drawPath(path, Paint()..color = palette.needle);
  }

  @override
  bool shouldRepaint(_HeroPainter oldDelegate) =>
      oldDelegate.frame != frame ||
      oldDelegate.palette != palette ||
      oldDelegate.red != red;
}
