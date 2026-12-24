// One tilt card: a drawing that leans with the vehicle, the angle and its side.
import 'dart:math' as math;

import '../../core/vehicle/off_road_attitude.dart';
import '../kit/hud_components.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import 'vehicle_shapes.dart';

enum TiltAxis { roll, pitch }

class TiltInstrument extends StatefulWidget {
  const TiltInstrument({
    super.key,
    required this.axis,
    required this.degrees,
    required this.warnAt,
    this.isWarning = false,
    this.isStale = false,
    this.valueSize = 48,
  });

  final TiltAxis axis;

  /// Roll: + = right side low. Pitch: + = nose up.
  final double? degrees;

  /// Null while the warning is off.
  final double? warnAt;
  final bool isWarning;
  final bool isStale;
  final double valueSize;

  @override
  State<TiltInstrument> createState() => _TiltInstrumentState();
}

class _TiltInstrumentState extends State<TiltInstrument> {
  final HeldDegree _held = HeldDegree();
  int? _shown;

  @override
  void initState() {
    super.initState();
    _shown = _held.show(widget.degrees);
  }

  @override
  void didUpdateWidget(TiltInstrument oldWidget) {
    super.didUpdateWidget(oldWidget);
    _shown = _held.show(widget.degrees);
  }

  String get _title => widget.axis == TiltAxis.roll ? 'Roll' : 'Pitch';

  static String _word(TiltAxis axis, int? n) {
    if (n == null) return ' ';
    if (n == 0) return 'Level';
    return switch (axis) {
      TiltAxis.roll => n > 0 ? 'Right' : 'Left',
      TiltAxis.pitch => n > 0 ? 'Up' : 'Down',
    };
  }

  String _spoken(int? n) {
    if (n == null) return '$_title, no data';
    if (n == 0) return '$_title, level';
    final String side = switch (widget.axis) {
      TiltAxis.roll => n > 0 ? 'right side low' : 'left side low',
      TiltAxis.pitch => n > 0 ? 'nose up' : 'nose down',
    };
    final double? warn = widget.warnAt;
    final String over = widget.isWarning && warn != null
        ? ', over your ${warn.toStringAsFixed(0)} degree warning'
        : '';
    return '$_title, ${n.abs()} degrees, $side$over';
  }

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    final int? n = _shown;
    final double? warn = widget.warnAt;
    final Color valueColor = n == null
        ? p.stale
        : widget.isWarning
            ? p.warn
            : p.textPrimary;
    final TextStyle number = HUDTheme.numeral(size: widget.valueSize);

    final Widget heading = Row(
      children: <Widget>[
        Expanded(child: HUDLabel(_title, color: p.textSecondary)),
        Opacity(
          opacity: widget.isWarning ? 1 : 0,
          child: HUDIcon(HUDIcons.warningFill, size: 15, color: p.warn),
        ),
      ],
    );

    final Widget value = Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: <Widget>[
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              // Keeps the card still while the number of digits changes.
              Visibility(
                visible: false,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: Text('00°', style: number),
              ),
              Text(
                n == null ? '--' : '${n.abs()}°',
                maxLines: 1,
                style: number.copyWith(color: valueColor),
              ),
            ],
          ),
        ),
        HUDFitText(
          _word(widget.axis, n),
          alignment: Alignment.center,
          style: HUDFonts.headline.copyWith(color: p.textPrimary),
        ),
        if (warn != null)
          Opacity(
            opacity: widget.isWarning ? 1 : 0,
            child: HUDFitText(
              'Over ${warn.toStringAsFixed(0)}°',
              alignment: Alignment.center,
              style: HUDTheme.label.copyWith(color: p.warn),
            ),
          ),
      ],
    );

    return Semantics(
      container: true,
      label: _spoken(n),
      excludeSemantics: true,
      child: hudCard(
        severity:
            widget.isWarning ? HUDSeverity.warning : HUDSeverity.normal,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints box) {
            final bool isBounded = box.hasBoundedHeight;
            final Widget drawing = Center(
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: 220, maxHeight: 220),
                child: AspectRatio(aspectRatio: 1, child: _drawing(context, p)),
              ),
            );
            return Column(
              mainAxisSize: isBounded ? MainAxisSize.max : MainAxisSize.min,
              spacing: 8,
              children: <Widget>[
                heading,
                if (isBounded) Expanded(child: drawing) else drawing,
                value,
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _drawing(BuildContext context, HUDPalette p) {
    final bool still = HUDTheme.reduceMotion(context);
    final double raw = still
        ? (_shown ?? 0).toDouble()
        : (widget.degrees ?? 0);
    final double shown = raw.isFinite ? raw.clamp(-45.0, 45.0) : 0;
    final double turn = widget.axis == TiltAxis.roll ? shown : -shown;
    final Widget scene = RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: TiltScenePainter(
          axis: widget.axis,
          colors: TiltSceneColors(palette: p, isStale: widget.isStale),
        ),
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        if (still)
          Transform.rotate(angle: turn * math.pi / 180, child: scene)
        else
          AnimatedRotation(
            turns: turn / 360,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            child: scene,
          ),
        CustomPaint(
          size: Size.infinite,
          painter: TiltRingPainter(palette: p, warnAt: widget.warnAt),
        ),
      ],
    );
  }
}
