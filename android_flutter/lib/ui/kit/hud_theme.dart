import 'dart:async';
import 'dart:math' as math;

import 'hud_fonts.dart';
import 'hud_icons.dart';
import 'material.dart';

/// Every colour of the app. Three fixed sets: standard, night and high contrast.
@immutable
class HUDPalette {
  const HUDPalette({
    this.bg = const Color(0xFF070B0E),
    this.surface = const Color(0xFF10181D),
    this.surfaceTop = const Color(0xFF131B20),
    this.surfaceBottom = const Color(0xFF0D1418),
    this.surfaceHi = const Color(0xFF1A252B),
    this.hairline = const Color(0xFF2A383F),
    this.edgeLight = const Color(0x24FFFFFF),
    this.dialCentre = const Color(0xFF162229),
    this.dialEdge = const Color(0xFF0A1013),
    this.segOff = const Color(0xFF1D2A31),
    this.redlineOff = const Color(0xFF5A1A20),
    this.accent = const Color(0xFF1FD6EA),
    this.accentHi = const Color(0xFF8CF2FB),
    this.accentDim = const Color(0xFF0B6F80),
    this.reference = const Color(0xFFDCC9A3),
    this.needle = const Color(0xFFF6F1E7),
    this.ridgeHi = const Color(0xFF2E7F8C),
    this.ridgeMid = const Color(0xFF17505B),
    this.ridgeLo = const Color(0xFF0C2A32),
    this.textPrimary = const Color(0xFFF1F5F4),
    this.textSecondary = const Color(0xFFA3B1B6),
    this.stale = const Color(0xFF74848B),
    this.warn = const Color(0xFFFFB020),
    this.crit = const Color(0xFFFF3B47),
    this.critFill = const Color(0xFFB00F1E),
    this.onAccent = const Color(0xFF04181C),
    this.onWarn = const Color(0xFF1A1200),
    this.glow = false,
    this.wake = true,
    this.strokeBoost = 0,
    this.isHighContrast = false,
    this.opaqueControls = false,
  });

  final Color bg;
  final Color surface;
  final Color surfaceTop;
  final Color surfaceBottom;
  final Color surfaceHi;
  final Color hairline;
  final Color edgeLight;
  final Color dialCentre;
  final Color dialEdge;
  final Color segOff;
  final Color redlineOff;
  final Color accent;
  final Color accentHi;
  final Color accentDim;
  final Color reference;
  final Color needle;
  final Color ridgeHi;
  final Color ridgeMid;
  final Color ridgeLo;
  final Color textPrimary;
  final Color textSecondary;
  final Color stale;
  final Color warn;
  final Color crit;
  final Color critFill;
  final Color onAccent;
  final Color onWarn;
  final bool glow;
  final bool wake;
  final double strokeBoost;
  final bool isHighContrast;
  final bool opaqueControls;

  static const HUDPalette standard = HUDPalette();

  static const HUDPalette night = HUDPalette(
    bg: Color(0xFF000000),
    surface: Color(0xFF0A0F12),
    surfaceTop: Color(0xFF0A0F12),
    surfaceBottom: Color(0xFF0A0F12),
    surfaceHi: Color(0xFF131A1E),
    hairline: Color(0xFF1D272C),
    edgeLight: Color(0x0FFFFFFF),
    dialCentre: Color(0xFF0A0F12),
    dialEdge: Color(0xFF000000),
    segOff: Color(0xFF151E23),
    redlineOff: Color(0xFF40141A),
    accent: Color(0xFF17A3B2),
    accentHi: Color(0xFF3FBFCC),
    accentDim: Color(0xFF0A4F5B),
    reference: Color(0xFFA89A7D),
    needle: Color(0xFFC9C5BC),
    ridgeHi: Color(0xFF17444C),
    ridgeMid: Color(0xFF0E2E34),
    ridgeLo: Color(0xFF08191D),
    textPrimary: Color(0xFFB9C6C7),
    textSecondary: Color(0xFF86959A),
    stale: Color(0xFF5F6E74),
    wake: false,
  );

  static const HUDPalette highContrast = HUDPalette(
    bg: Color(0xFF000000),
    surface: Color(0xFF000000),
    surfaceTop: Color(0xFF000000),
    surfaceBottom: Color(0xFF000000),
    surfaceHi: Color(0xFF101416),
    hairline: Color(0xFF5C7078),
    edgeLight: Color(0xFF5C7078),
    dialCentre: Color(0xFF000000),
    dialEdge: Color(0xFF000000),
    segOff: Color(0xFF33454E),
    redlineOff: Color(0xFF7A2028),
    accent: Color(0xFF4DEBFF),
    accentHi: Color(0xFFA8F6FF),
    accentDim: Color(0xFF1591A3),
    reference: Color(0xFFF2E2BF),
    needle: Color(0xFFFFFFFF),
    ridgeHi: Color(0x00000000),
    ridgeMid: Color(0x00000000),
    ridgeLo: Color(0x00000000),
    textPrimary: Color(0xFFFFFFFF),
    textSecondary: Color(0xFFD5DEE1),
    stale: Color(0xFFA3B1B6),
    warn: Color(0xFFFFC24D),
    crit: Color(0xFFFF5560),
    wake: false,
    strokeBoost: 2,
    isHighContrast: true,
    opaqueControls: true,
  );

  static HUDPalette make({
    required bool night,
    required bool highContrast,
    bool reduceTransparency = false,
  }) {
    HUDPalette p;
    if (highContrast) {
      p = HUDPalette.highContrast;
      if (night) {
        p = p.copyWith(
          accent: HUDPalette.night.accent,
          accentHi: HUDPalette.night.accentHi,
          accentDim: HUDPalette.night.accentDim,
        );
      }
    } else {
      p = night ? HUDPalette.night : HUDPalette.standard;
    }
    return reduceTransparency
        ? p.copyWith(wake: false, opaqueControls: true)
        : p;
  }

  HUDPalette get withoutGlow => copyWith(glow: false, wake: false);

  HUDPalette copyWith({
    Color? accent,
    Color? accentHi,
    Color? accentDim,
    bool? glow,
    bool? wake,
    bool? opaqueControls,
  }) =>
      HUDPalette(
        bg: bg,
        surface: surface,
        surfaceTop: surfaceTop,
        surfaceBottom: surfaceBottom,
        surfaceHi: surfaceHi,
        hairline: hairline,
        edgeLight: edgeLight,
        dialCentre: dialCentre,
        dialEdge: dialEdge,
        segOff: segOff,
        redlineOff: redlineOff,
        accent: accent ?? this.accent,
        accentHi: accentHi ?? this.accentHi,
        accentDim: accentDim ?? this.accentDim,
        reference: reference,
        needle: needle,
        ridgeHi: ridgeHi,
        ridgeMid: ridgeMid,
        ridgeLo: ridgeLo,
        textPrimary: textPrimary,
        textSecondary: textSecondary,
        stale: stale,
        warn: warn,
        crit: crit,
        critFill: critFill,
        onAccent: onAccent,
        onWarn: onWarn,
        glow: glow ?? this.glow,
        wake: wake ?? this.wake,
        strokeBoost: strokeBoost,
        isHighContrast: isHighContrast,
        opaqueControls: opaqueControls ?? this.opaqueControls,
      );

  List<Object> get _props => [
        bg, surface, surfaceTop, surfaceBottom, surfaceHi, hairline, edgeLight,
        dialCentre, dialEdge, segOff, redlineOff, accent, accentHi, accentDim,
        reference, needle, ridgeHi, ridgeMid, ridgeLo, textPrimary,
        textSecondary, stale, warn, crit, critFill, onAccent, onWarn, glow,
        wake, strokeBoost, isHighContrast, opaqueControls, //
      ];

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! HUDPalette) return false;
    final a = _props;
    final b = other._props;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_props);
}

/// Hands the palette down the tree.
class HUDThemeScope extends InheritedWidget {
  const HUDThemeScope({super.key, required this.palette, required super.child});

  final HUDPalette palette;

  static HUDPalette of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HUDThemeScope>()?.palette ??
      HUDPalette.standard;

  @override
  bool updateShouldNotify(HUDThemeScope oldWidget) =>
      palette != oldWidget.palette;
}

/// Sizes, spacing and type of the design.
abstract final class HUDTheme {
  static const double grid = 4;
  static const double marginPortrait = 16;
  static const double marginLandscape = 24;
  static const double gap = 12;
  static const double sectionGap = 24;
  static const double cardPadding = 14;
  static const double cardRadius = 20;
  static const double innerRadius = 12;
  static const double minTouch = 44;
  static const double strokeMain = 10;
  static const double strokeMini = 6;
  static const double strokeStrip = 4;
  static const double segmentGap = 1.5;
  static const double testSpeedSize = 96;
  static const double detailValueSize = 80;
  static const double cardValueSize = 34;
  static const double tileValueSize = 26;

  static const Color accent = Color(0xFF1FD6EA);

  static double heroSpeedSize(double side, bool landscape) =>
      math.min(side * 0.24, landscape ? 104.0 : 88.0);

  static TextStyle numeral({required double size}) => HUDFonts.digits(size);

  static TextStyle get label => HUDFonts.text(12, FontWeight.w600);
  static TextStyle get unit => HUDFonts.text(17, FontWeight.w500);
  static TextStyle get section => HUDFonts.text(17, FontWeight.w600);
  static TextStyle get axis =>
      HUDFonts.text(11).copyWith(fontFeatures: HUDFonts.tabular);
  static TextStyle get console => HUDFonts.code(13);

  /// Fewer columns when the text is very large.
  static int columns(BuildContext context, int base) {
    final scale = MediaQuery.textScalerOf(context).scale(17) / 17;
    if (scale >= 2.35) return 1;
    if (scale >= 1.64) return math.min(base, 2);
    return base;
  }

  static bool reduceMotion(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;
}

enum HUDSeverity {
  normal,
  warning,
  critical;

  Color color(HUDPalette p) => switch (this) {
        HUDSeverity.normal => p.accent,
        HUDSeverity.warning => p.warn,
        HUDSeverity.critical => p.crit,
      };

  HUDIcons? get symbol => switch (this) {
        HUDSeverity.normal => null,
        HUDSeverity.warning => HUDIcons.warningFill,
        HUDSeverity.critical => HUDIcons.criticalFill,
      };

  String get spoken => switch (this) {
        HUDSeverity.normal => 'normal',
        HUDSeverity.warning => 'warning',
        HUDSeverity.critical => 'critical',
      };

  Color bannerFill(HUDPalette p) => switch (this) {
        HUDSeverity.normal => p.surfaceHi,
        HUDSeverity.warning => p.warn,
        HUDSeverity.critical => p.critFill,
      };

  Color onBanner(HUDPalette p) => switch (this) {
        HUDSeverity.normal => p.textPrimary,
        HUDSeverity.warning => p.onWarn,
        HUDSeverity.critical => const Color(0xFFFFFFFF),
      };
}

/// One line of text that shrinks instead of being cut (SwiftUI minimumScaleFactor).
class HUDFitText extends StatelessWidget {
  const HUDFitText(this.text,
      {super.key, required this.style, this.alignment = Alignment.centerLeft});

  final String text;
  final TextStyle style;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: alignment,
        child: Text(text, style: style, maxLines: 1, softWrap: false),
      );
}

class HUDLabel extends StatelessWidget {
  const HUDLabel(this.text, {super.key, this.color, this.textAlign});

  final String text;
  final Color? color;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) => Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: textAlign,
        style: HUDTheme.label.copyWith(
            color: color ?? HUDThemeScope.of(context).textSecondary),
      );
}

/// Durations and curves. Severity and header changes are instant under reduce motion.
enum HUDMotion {
  severity(Duration(milliseconds: 200), Curves.easeInOut),
  header(Duration(milliseconds: 200), Curves.easeOut),
  banner(Duration(milliseconds: 250), Curves.easeOut);

  const HUDMotion(this._duration, this.curve);

  final Duration _duration;
  final Curve curve;

  Duration duration(BuildContext context) =>
      this != HUDMotion.banner && HUDTheme.reduceMotion(context)
          ? Duration.zero
          : _duration;
}

/// Slides a banner in from the top while fading; only fades under reduce motion.
class HUDBannerTransition extends StatelessWidget {
  const HUDBannerTransition({super.key, required this.child});

  /// Null hides the banner.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final reduce = HUDTheme.reduceMotion(context);
    return AnimatedSwitcher(
      duration: HUDMotion.banner.duration(context),
      switchInCurve: HUDMotion.banner.curve,
      switchOutCurve: HUDMotion.banner.curve.flipped,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [...previous, ?current],
      ),
      transitionBuilder: (child, animation) {
        final faded = FadeTransition(opacity: animation, child: child);
        if (reduce) return faded;
        return SizeTransition(
          sizeFactor: animation,
          child: SlideTransition(
            position: Tween<Offset>(
                    begin: const Offset(0, -1), end: Offset.zero)
                .animate(animation),
            child: faded,
          ),
        );
      },
      child: child ?? const SizedBox(width: double.infinity),
    );
  }
}

/// Fades 1 to 0.55 and back once a second while active.
class HUDCriticalPulse extends StatefulWidget {
  const HUDCriticalPulse(
      {super.key, required this.isActive, required this.child});

  final bool isActive;
  final Widget child;

  @override
  State<HUDCriticalPulse> createState() => _HUDCriticalPulseState();
}

class _HUDCriticalPulseState extends State<HUDCriticalPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 500));
    _opacity = Tween<double>(begin: 1, end: 0.55).animate(
        CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(HUDCriticalPulse oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final run = widget.isActive && !HUDTheme.reduceMotion(context);
    if (run == _controller.isAnimating) return;
    if (run) {
      unawaited(_controller.repeat(reverse: true));
    } else {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _opacity, child: widget.child);
}

/// Accent border that flashes once each time [trigger] changes.
class HUDResultFlash extends StatefulWidget {
  const HUDResultFlash({super.key, required this.trigger, required this.child});

  final Object? trigger;
  final Widget child;

  @override
  State<HUDResultFlash> createState() => _HUDResultFlashState();
}

class _HUDResultFlashState extends State<HUDResultFlash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 200))
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          unawaited(_controller.reverse());
        }
      });
  }

  @override
  void didUpdateWidget(HUDResultFlash oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trigger != widget.trigger &&
        !HUDTheme.reduceMotion(context)) {
      unawaited(_controller.forward(from: 0));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    return Stack(children: [
      widget.child,
      Positioned.fill(
        child: IgnorePointer(
          child: FadeTransition(
            opacity: _controller,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: p.accent, width: 2),
                borderRadius: BorderRadius.circular(HUDTheme.cardRadius),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}

class _CardBorderPainter extends CustomPainter {
  const _CardBorderPainter(this.top, this.bottom, this.width, this.radius);

  final Color top;
  final Color bottom;
  final double width;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [top, bottom],
      ).createShader(rect);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            rect.deflate(width / 2), Radius.circular(radius - width / 2)),
        paint);
  }

  @override
  bool shouldRepaint(_CardBorderPainter old) =>
      old.top != top ||
      old.bottom != bottom ||
      old.width != width ||
      old.radius != radius;
}

/// Edge-lit panel. Warning and critical get a solid severity border.
class HUDCard extends StatelessWidget {
  const HUDCard({
    super.key,
    this.padding = const EdgeInsets.all(HUDTheme.cardPadding),
    this.severity = HUDSeverity.normal,
    required this.child,
  });

  final EdgeInsetsGeometry padding;
  final HUDSeverity severity;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final normal = severity == HUDSeverity.normal;
    final line = severity.color(p);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(HUDTheme.cardRadius),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [p.surfaceTop, p.surfaceBottom],
        ),
      ),
      child: Stack(children: [
        Padding(padding: padding, child: child),
        Positioned.fill(
          child: IgnorePointer(
            child: HUDCriticalPulse(
              isActive: severity == HUDSeverity.critical,
              child: AnimatedSwitcher(
                duration: HUDMotion.severity.duration(context),
                child: SizedBox.expand(
                  key: ValueKey<HUDSeverity>(severity),
                  child: CustomPaint(
                    painter: _CardBorderPainter(
                      normal ? p.edgeLight : line,
                      normal ? p.hairline : line,
                      normal ? 1 : 2,
                      HUDTheme.cardRadius,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Function form of [HUDCard].
Widget hudCard({
  EdgeInsetsGeometry padding = const EdgeInsets.all(HUDTheme.cardPadding),
  HUDSeverity severity = HUDSeverity.normal,
  required Widget child,
}) =>
    HUDCard(padding: padding, severity: severity, child: child);

/// Full-width coloured strip.
class HUDBanner extends StatelessWidget {
  const HUDBanner({super.key, required this.severity, required this.child});

  final HUDSeverity severity;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final fg = severity.onBanner(p);
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 48),
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: severity.bannerFill(p),
        borderRadius: BorderRadius.circular(HUDTheme.innerRadius),
      ),
      child: IconTheme.merge(
        data: IconThemeData(color: fg, size: 15),
        child: DefaultTextStyle.merge(
          style: HUDFonts.text(15, FontWeight.w600).copyWith(color: fg),
          child: child,
        ),
      ),
    );
  }
}
