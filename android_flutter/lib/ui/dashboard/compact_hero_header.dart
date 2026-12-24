import 'dart:math' as math;

import '../../app/app_scope.dart';
import '../../core/interfaces.dart';
import '../../core/vehicle/reading_formatter.dart';
import '../components/hud_list.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import '../kit/tapered_arc.dart';
import 'gauge_motion.dart';
import 'metric_info.dart';
import 'speed_limit_sign_view.dart';
import 'speed_readout_driver.dart';

const MetricKey _rpmKey = StandardMetric(MetricID.rpm);
const MetricKey _speedKey = StandardMetric(MetricID.speed);

typedef _HeaderFrame = ({
  String speed,
  Color speedColor,
  bool isOver,
  double? fraction,
  double redline,
  HUDSeverity severity,
});

/// Speed, limit sign and engine speed in one line while the dial is scrolled away.
class CompactHeroHeader extends StatefulWidget {
  const CompactHeroHeader({
    super.key,
    required this.shown,
    required this.speedDriver,
    this.onSelect,
  });

  final bool shown;
  final SpeedReadoutDriver speedDriver;
  final ValueChanged<MetricKey>? onSelect;

  @override
  State<CompactHeroHeader> createState() => _CompactHeroHeaderState();
}

class _CompactHeroHeaderState extends GaugeTickerState<CompactHeroHeader> {
  final GaugeDriver _driver = GaugeDriver(timeConstant: 0.15);
  final ValueNotifier<_HeaderFrame> _frame = ValueNotifier<_HeaderFrame>((
    speed: ReadingFormatter.placeholder,
    speedColor: HUDPalette.standard.stale,
    isOver: false,
    fraction: null,
    redline: 1,
    severity: HUDSeverity.normal,
  ));
  HUDPalette _palette = HUDPalette.standard;
  bool _hasFrame = false;

  @override
  void didChangeDependencies() {
    _palette = HUDThemeScope.of(context);
    super.didChangeDependencies();
  }

  @override
  void dispose() {
    super.dispose();
    _frame.dispose();
  }

  @override
  void onFrame(DateTime now, VehicleSnapshot snapshot) {
    if (_hasFrame && !widget.shown) return;
    _hasFrame = true;
    final AppController app = AppScope.read(context);
    final EngineProfile engine = app.settings.engine;
    final double maxRPM = math.max(engine.gaugeMaxRPM, 1000);
    final Reading rpm = snapshot.reading(_rpmKey);
    final double? value = rpm.value;
    final bool live =
        rpm.status == ReadingStatus.fresh && value != null && value.isFinite;
    final double? fraction = _driver.fraction(
      target: live ? TaperedArc.clamp(value / maxRPM) : null,
      now: now,
      reduceMotion: reduceMotion,
    );
    final Reading speed = snapshot.reading(_speedKey);
    final Color color = widget.speedDriver.color(
      speed,
      isOver: app.speedLimit.isOver,
      now: now,
      palette: _palette,
    );
    _frame.value = (
      speed: widget.speedDriver.text(
        speed,
        snapshot: snapshot,
        gps: app.speedLimit.gpsFix,
        now: now,
      ),
      speedColor: color,
      isOver: color == _palette.crit,
      fraction: fraction,
      redline: TaperedArc.clamp(engine.redlineRPM / maxRPM),
      severity: snapshot.level(_rpmKey).hudSeverity,
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    final HUDPalette palette = HUDThemeScope.of(context);
    final VehicleSnapshot snapshot = app.snapshot;
    final Reading rpm = snapshot.reading(_rpmKey);
    final HUDSeverity severity = snapshot.level(_rpmKey).hudSeverity;
    final String rpmText = ReadingFormatter.string(rpm, decimals: 0);
    final Color rpmColor = rpm.status != ReadingStatus.fresh
        ? palette.stale
        : (severity == HUDSeverity.normal
            ? palette.textPrimary
            : severity.color(palette));
    final TextStyle unitStyle =
        HUDTheme.label.copyWith(color: palette.textSecondary);

    final Widget row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: <Widget>[
          ValueListenableBuilder<_HeaderFrame>(
            valueListenable: _frame,
            builder: (BuildContext context, _HeaderFrame f, Widget? _) => Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: <Widget>[
                    Text(
                      f.speed,
                      maxLines: 1,
                      style: HUDTheme.numeral(size: 36)
                          .copyWith(color: f.speedColor),
                    ),
                    const SizedBox(width: 6),
                    Text('km/h', maxLines: 1, style: unitStyle),
                  ],
                ),
                const SizedBox(width: 6),
                Opacity(
                  opacity: f.isOver ? 1 : 0,
                  child: HUDIcon(HUDIcons.warningFill,
                      size: 14, color: palette.crit),
                ),
              ],
            ),
          ),
          ListenableBuilder(
            listenable: ObservableListenable(app.speedLimit),
            builder: (BuildContext context, Widget? _) {
              final double? limit = app.speedLimit.limitKmh;
              if (limit == null || !limit.isFinite) {
                return const SizedBox.shrink();
              }
              return Padding(
                padding: const EdgeInsets.only(left: 6),
                child: SpeedLimitSignView(
                  limitKmh: limit.round(),
                  size: 30,
                  approximate: app.speedLimit.limitIsApproximate,
                ),
              );
            },
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: <Widget>[
                  Text(
                    rpmText,
                    maxLines: 1,
                    style: HUDTheme.numeral(size: 20).copyWith(color: rpmColor),
                  ),
                  const SizedBox(width: 4),
                  Text('rpm', maxLines: 1, style: unitStyle),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    final Widget content = Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        Positioned(
          left: -24,
          right: -24,
          top: -12,
          bottom: 0,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: palette.surface,
              border: Border(bottom: BorderSide(color: palette.hairline)),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              row,
              const SizedBox(height: 6),
              SizedBox(
                height: 6,
                width: double.infinity,
                child: CustomPaint(painter: _RPMBarPainter(_frame, palette)),
              ),
            ],
          ),
        ),
      ],
    );

    return IgnorePointer(
      ignoring: !widget.shown,
      child: ExcludeSemantics(
        excluding: !widget.shown,
        child: AnimatedOpacity(
          opacity: widget.shown ? 1 : 0,
          duration: HUDMotion.header.duration(context),
          curve: HUDMotion.header.curve,
          child: Semantics(
            button: true,
            excludeSemantics: true,
            label: 'Engine speed and vehicle speed',
            value: '$rpmText RPM, '
                '${ReadingFormatter.string(snapshot.reading(_speedKey), decimals: 0)} '
                'kilometres per hour',
            onTap: () => widget.onSelect?.call(_rpmKey),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => widget.onSelect?.call(_rpmKey),
              child: hudTextCap(child: content),
            ),
          ),
        ),
      ),
    );
  }
}

/// Rising wedge, 2 dp high at rest and full height at the end of the scale.
class _RPMBarPainter extends CustomPainter {
  _RPMBarPainter(this.frame, this.palette) : super(repaint: frame);

  final ValueNotifier<_HeaderFrame> frame;
  final HUDPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final _HeaderFrame f = frame.value;

    double top(double fraction) => h - (2 + (h - 2) * fraction);

    void wedge(double from, double to, Color color) {
      if (to <= from) return;
      final Path path = Path()
        ..moveTo(from * w, h)
        ..lineTo(from * w, top(from))
        ..lineTo(to * w, top(to))
        ..lineTo(to * w, h)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }

    wedge(0, f.redline, palette.segOff);
    if (f.redline < 1) wedge(f.redline, 1, palette.redlineOff);
    final double? raw = f.fraction;
    if (raw == null) return;
    final double fraction = TaperedArc.clamp(raw);
    wedge(0, math.min(fraction, f.redline), f.severity.color(palette));
    wedge(f.redline, fraction, palette.crit);
  }

  @override
  bool shouldRepaint(_RPMBarPainter oldDelegate) =>
      oldDelegate.frame != frame || oldDelegate.palette != palette;
}
