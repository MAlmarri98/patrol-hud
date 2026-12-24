import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import '../../app/app_scope.dart';
import '../../core/interfaces.dart';
import '../../core/vehicle/app_settings.dart';
import '../../core/vehicle/hero_collapse.dart';
import '../app_tab.dart';
import '../components/hud_list.dart';
import '../components/hud_page.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import 'alert_banner.dart';
import 'compact_hero_header.dart';
import 'connection_banner.dart';
import 'gauge_detail_sheet.dart';
import 'gauge_picker/gauge_picker_sheet.dart';
import 'metric_info.dart';
import 'rpm_arc_gauge.dart';
import 'secondary_strip.dart';
import 'side_gauge.dart';
import 'speed_readout_driver.dart';
import 'startup_sweep.dart';

/// What the services need to know about the dashboard. Applied only when it changes.
typedef _Sync = ({
  bool active,
  bool onScreen,
  bool present,
  bool limitEnabled,
  int toleranceKmh,
  bool isDemo,
  bool keepAwake,
});

/// The main screen: status row, alert, hero dial, two side gauges and six tiles.
class DashboardView extends StatefulWidget {
  const DashboardView({super.key, required this.openTab});

  final void Function(AppTab tab) openTab;

  @override
  State<DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends State<DashboardView>
    with WidgetsBindingObserver {
  static const Duration _muteFor = Duration(seconds: 60);

  final ScrollController _scroll = ScrollController();
  final SpeedReadoutDriver _speedDriver = SpeedReadoutDriver();
  final ValueNotifier<double> _progress = ValueNotifier<double>(0);
  final ValueNotifier<bool> _headerShown = ValueNotifier<bool>(false);
  final Map<String, DateTime> _mutedUntil = <String, DateTime>{};

  AppController? _app;
  AppLifecycleState _lifecycle = AppLifecycleState.resumed;
  _Sync? _applied;
  double? _baseline;
  double _heroSize = 300;
  bool _pickerOpen = false;
  Timer? _unmute;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lifecycle = WidgetsBinding.instance.lifecycleState ??
        AppLifecycleState.resumed;
    _scroll.addListener(_onScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _app = AppScope.read(context);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    setState(() => _lifecycle = state);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _unmute?.cancel();
    if (_applied?.keepAwake ?? false) {
      unawaited(_app?.services.screenAwake.setAwake(false));
    }
    _scroll.dispose();
    _progress.dispose();
    _headerShown.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final ScrollPosition position = _scroll.position;
    if (!position.hasContentDimensions) return;
    double next = 0;
    if (position.maxScrollExtent > 1) {
      final double offset = position.pixels.roundToDouble();
      final double base = HeroCollapse.baseline(
        current: _baseline,
        offset: offset,
        restingOffset: 0,
      );
      _baseline = base;
      final double raw = HeroCollapse.progress(
        offset: offset,
        baseline: base,
        distance: HeroCollapse.distance(heroSize: _heroSize),
      );
      next = (raw * 200).roundToDouble() / 200;
      if (next < HeroCollapse.snapBelow) next = 0;
    }
    _progress.value = next;
    _headerShown.value = HeroCollapse.headerVisible(
      progress: next,
      wasVisible: _headerShown.value,
    );
  }

  void _openDetail(MetricKey metric) =>
      unawaited(hudSheet(context, GaugeDetailSheet(metric: metric)));

  Future<void> _openPicker({bool haptic = true}) async {
    if (_pickerOpen) return;
    if (haptic) unawaited(HapticFeedback.lightImpact());
    setState(() => _pickerOpen = true);
    await hudSheet(context, const GaugePickerSheet());
    if (!mounted) return;
    setState(() => _pickerOpen = false);
  }

  void _acknowledge(String id) {
    final DateTime now = AppScope.read(context).services.time.now();
    setState(() => _mutedUntil[id] = now.add(_muteFor));
    _unmute?.cancel();
    _unmute = Timer(_muteFor + const Duration(seconds: 1), () {
      if (mounted) setState(() {});
    });
  }

  ActiveAlert? _topAlert(AppController app) {
    final DateTime now = app.services.time.now();
    ActiveAlert? top;
    for (final ActiveAlert alert in app.snapshot.alerts) {
      if (alert.level == AlertLevel.none) continue;
      final DateTime? until = _mutedUntil[alert.id];
      if (until != null && now.isBefore(until)) continue;
      if (top == null || alert.level.index > top.level.index) top = alert;
    }
    return top;
  }

  static bool _isActive(SessionState state) => switch (state) {
        SessionIdle() || SessionUnavailable() => false,
        SessionConnecting() ||
        SessionInitializing() ||
        SessionNegotiating() ||
        SessionDiscovering() ||
        SessionPolling() ||
        SessionWaitingForECU() ||
        SessionReconnecting() =>
          true,
      };

  void _scheduleSync(AppController app, _Sync next) {
    if (next == _applied) return;
    final _Sync? before = _applied;
    _applied = next;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      app.speedLimit.setContext(
        sessionRunning: next.active,
        dashboardVisible: next.onScreen,
        enabled: next.limitEnabled,
        toleranceKmh: next.toleranceKmh,
        isDemo: next.isDemo,
      );
      if (before?.present != next.present) {
        app.dashboardVisible(DashboardPageID.main, onScreen: next.present);
      }
      if ((before?.keepAwake ?? false) != next.keepAwake) {
        unawaited(app.services.screenAwake.setAwake(next.keepAwake));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    final HUDPalette palette = HUDThemeScope.of(context);
    final AppSettings settings = app.settings;
    final SessionState state = app.sessionState;
    final bool visible = HUDTabScope.isActiveOf(context);
    final bool isDemo = settings.transport is DemoTransport;
    final bool active = _isActive(state);
    final bool polling = state is SessionPolling;
    final bool onScreen =
        visible && _lifecycle == AppLifecycleState.resumed;

    _scheduleSync(app, (
      active: active,
      onScreen: onScreen,
      present: visible &&
          _lifecycle != AppLifecycleState.paused &&
          _lifecycle != AppLifecycleState.hidden &&
          _lifecycle != AppLifecycleState.detached,
      limitEnabled: settings.speedLimitWarningEnabled,
      toleranceKmh: settings.speedLimitToleranceKmh,
      isDemo: isDemo,
      keepAwake:
          onScreen && settings.keepAwake && active && (isDemo || polling),
    ));

    // A car that answers standard OBD-II only does not have every reading: leave those tiles out.
    final bool hideUnsupported =
        polling && !settings.vehicleProtocol.usesConsultSession;
    final List<MetricKey> strip = <MetricKey>[
      for (final MetricKey key in settings.layout.strip.take(6))
        if (!hideUnsupported ||
            app.snapshot.reading(key).status != ReadingStatus.unsupported)
          key,
    ];

    final ActiveAlert? alert = _topAlert(app);

    return StartupSweep(
      child: ColoredBox(
        color: palette.bg,
        child: SafeArea(
          bottom: false,
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            label: 'Dashboard gauges',
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints box) {
                final double width = box.maxWidth;
                final double contentWidth =
                    math.max(width - 2 * HUDTheme.marginPortrait, 1);
                final double hero = math.min(
                  math.min(
                    math.max(
                      math.min(contentWidth, box.maxHeight * 0.46),
                      260,
                    ),
                    420,
                  ),
                  contentWidth,
                );
                _heroSize = hero;
                return Stack(
                  children: <Widget>[
                    Positioned.fill(child: _HoldArea(onHold: _openPicker)),
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: HUDTheme.marginPortrait,
                            ),
                            child: _pinned(
                              app: app,
                              state: state,
                              isDemo: isDemo,
                              active: active,
                              alert: alert,
                              width: contentWidth,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Expanded(
                            child: Stack(
                              children: <Widget>[
                                Positioned.fill(
                                  child: _scrolling(
                                    layout: settings.layout,
                                    strip: strip,
                                    hero: hero,
                                    regular: width >= 400,
                                  ),
                                ),
                                Positioned(
                                  top: 0,
                                  left: HUDTheme.marginPortrait,
                                  right: HUDTheme.marginPortrait,
                                  child: ValueListenableBuilder<bool>(
                                    valueListenable: _headerShown,
                                    builder: (BuildContext context, bool shown,
                                            Widget? child) =>
                                        CompactHeroHeader(
                                      shown: shown,
                                      speedDriver: _speedDriver,
                                      onSelect: _openDetail,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _pinned({
    required AppController app,
    required SessionState state,
    required bool isDemo,
    required bool active,
    required ActiveAlert? alert,
    required double width,
  }) {
    final HUDPalette palette = HUDThemeScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: ConnectionBanner(
                  state: state,
                  isDemo: isDemo,
                  showsSymbol: width >= 300,
                  lastError: app.diagnostics.lastError,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Semantics(
              button: true,
              label: 'Customise gauges',
              hint: 'Choose which gauges appear on the dashboard',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => unawaited(_openPicker(haptic: false)),
                child: Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: palette.surfaceHi,
                    shape: BoxShape.circle,
                    border: Border.all(color: palette.hairline),
                  ),
                  child: HUDIcon(
                    HUDIcons.sliders,
                    size: 18,
                    color:
                        _pickerOpen ? palette.accent : palette.textSecondary,
                  ),
                ),
              ),
            ),
            SizedBox(width: width < 350 ? 0 : 8),
            _SessionButton(
              title: active ? 'Stop' : 'Start',
              tint: active ? palette.textSecondary : palette.accent,
              onTap: active ? app.stopSession : app.startSession,
            ),
          ],
        ),
        HUDBannerTransition(
          child: alert == null
              ? null
              : Padding(
                  key: ValueKey<String>(alert.id),
                  padding: const EdgeInsets.only(top: 6),
                  child: AlertBanner(
                    alert: alert,
                    info: MetricInfo.info(alert.metric, app.settings),
                    onAcknowledge: () => _acknowledge(alert.id),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _scrolling({
    required GaugeLayout layout,
    required List<MetricKey> strip,
    required double hero,
    required bool regular,
  }) {
    final bool reduce = HUDTheme.reduceMotion(context);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) =>
          SingleChildScrollView(
        controller: _scroll,
        physics: const ClampingScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Stack(
            children: <Widget>[
              Positioned.fill(child: _HoldArea(onHold: _openPicker)),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  HUDTheme.marginPortrait,
                  4,
                  HUDTheme.marginPortrait,
                  16,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Center(
                      child: ValueListenableBuilder<double>(
                        valueListenable: _progress,
                        builder: (BuildContext context, double progress,
                                Widget? child) =>
                            Opacity(
                          opacity: HeroCollapse.heroOpacity(progress: progress),
                          child: Transform.scale(
                            scale: reduce
                                ? 1
                                : HeroCollapse.heroScale(progress: progress),
                            child: child,
                          ),
                        ),
                        child: SizedBox(
                          width: hero,
                          height: hero,
                          child: RPMArcGauge(
                            speedDriver: _speedDriver,
                            onSelect: _openDetail,
                            onLongPress: _openPicker,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _EdgeParallax(
                      scroll: _scroll,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Expanded(
                            child: SideGauge(
                              metric: layout.left,
                              sweepDelay: 0.15,
                              regular: regular,
                              onSelect: _openDetail,
                              onLongPress: _openPicker,
                            ),
                          ),
                          const SizedBox(width: HUDTheme.gap),
                          Expanded(
                            child: SideGauge(
                              metric: layout.right,
                              sweepDelay: 0.15,
                              regular: regular,
                              onSelect: _openDetail,
                              onLongPress: _openPicker,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (strip.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 12),
                      _EdgeParallax(
                        scroll: _scroll,
                        child: SecondaryStrip(
                          keys: strip,
                          regular: regular,
                          onSelect: _openDetail,
                          onLongPress: _openPicker,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Start and Stop: tinted capsule.
class _SessionButton extends StatelessWidget {
  const _SessionButton({
    required this.title,
    required this.tint,
    required this.onTap,
  });

  final String title;
  final Color tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(22),
            ),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: hudTextCap(
                maxScale: 1.35,
                child: Text(
                  title,
                  maxLines: 1,
                  style: HUDFonts.text(17, FontWeight.w600)
                      .copyWith(color: tint),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Empty dashboard area: a 0.6 second hold opens the picker.
class _HoldArea extends StatelessWidget {
  const _HoldArea({required this.onHold});

  final VoidCallback onHold;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: <Type, GestureRecognizerFactory>{
            LongPressGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              () => LongPressGestureRecognizer(
                duration: const Duration(milliseconds: 600),
              ),
              (LongPressGestureRecognizer recognizer) =>
                  recognizer.onLongPress = onHold,
            ),
          },
        ),
      );
}

/// Shifts, shrinks and fades a card row while it crosses the edge of the scroll area.
class _EdgeParallax extends StatefulWidget {
  const _EdgeParallax({required this.scroll, required this.child});

  final ScrollController scroll;
  final Widget child;

  @override
  State<_EdgeParallax> createState() => _EdgeParallaxState();
}

class _EdgeParallaxState extends State<_EdgeParallax> {
  final ValueNotifier<double> _phase = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    widget.scroll.addListener(_measure);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void dispose() {
    widget.scroll.removeListener(_measure);
    _phase.dispose();
    super.dispose();
  }

  /// -1 when fully above the scroll area, 0 inside, 1 when fully below.
  void _measure() {
    if (!mounted) return;
    final RenderObject? row = context.findRenderObject();
    final RenderObject? area =
        Scrollable.maybeOf(context)?.context.findRenderObject();
    if (row is! RenderBox || area is! RenderBox) return;
    if (!row.hasSize || !area.hasSize || row.size.height <= 0) return;
    final double height = row.size.height;
    final double top = row.localToGlobal(Offset.zero, ancestor: area).dy;
    final double above = -top / height;
    final double below = (top + height - area.size.height) / height;
    double phase = 0;
    if (above > 0) {
      phase = -math.min(above, 1.0);
    } else if (below > 0) {
      phase = math.min(below, 1.0);
    }
    _phase.value = phase;
  }

  @override
  Widget build(BuildContext context) {
    final bool reduce = HUDTheme.reduceMotion(context);
    return ValueListenableBuilder<double>(
      valueListenable: _phase,
      builder: (BuildContext context, double phase, Widget? child) {
        final double amount = phase.abs();
        return Opacity(
          opacity: 1 - 0.4 * amount,
          child: Transform.translate(
            offset: Offset(0, reduce ? 0 : phase * -14),
            child: Transform.scale(
              scale: reduce ? 1 : 1 - 0.04 * amount,
              child: child,
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}
