// Acceleration test: 0-100, 100-200, 0-200 km/h, quarter mile and saved runs.
import 'dart:async';

import '../../app/app_scope.dart';
import '../../core/interfaces.dart';
import '../../core/vehicle/acceleration_test.dart';
import '../components/hud_list.dart';
import '../components/hud_page.dart';
import '../dashboard/alert_banner.dart';
import '../dashboard/metric_info.dart';
import '../kit/hud_components.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import '../trips/delete_row.dart';
import '../trips/trip_detail_view.dart';
import '../trips/trip_format.dart';

String _time(double? seconds) =>
    seconds == null || !seconds.isFinite ? '--' : seconds.toStringAsFixed(1);

String _sourceName(AccelerationSource source) =>
    source == AccelerationSource.gps ? 'phone GPS' : 'car';

class AccelerationTestView extends StatefulWidget {
  const AccelerationTestView({super.key});

  @override
  State<AccelerationTestView> createState() => _AccelerationTestViewState();
}

class _AccelerationTestViewState extends State<AccelerationTestView> {
  AppController? _controller;
  bool _isMuted = false;
  Timer? _muteTimer;

  /// Runs deleted here, hidden before the store has answered.
  final Set<String> _deleted = <String>{};

  @override
  void initState() {
    super.initState();
    final AppController controller = AppScope.read(context);
    _controller = controller;
    // After the frame: loading notifies the widgets being built now.
    scheduleMicrotask(() => unawaited(controller.reloadAccelerationHistory()));
  }

  @override
  void dispose() {
    _muteTimer?.cancel();
    final AppController? controller = _controller;
    if (controller != null) scheduleMicrotask(controller.stopAccelerationTest);
    super.dispose();
  }

  void _mute() {
    _muteTimer?.cancel();
    setState(() => _isMuted = true);
    _muteTimer = Timer(const Duration(seconds: 60), () {
      if (mounted) setState(() => _isMuted = false);
    });
  }

  void _delete(String id) {
    setState(() => _deleted.add(id));
    unawaited(AppScope.read(context).deleteAccelerationRun(id));
  }

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    final AppController controller = AppScope.of(context);
    final AccelerationView? test = controller.acceleration;
    final bool isActive = test != null && test.phase.isActive;
    final List<AccelerationRun> runs = controller.accelerationHistory
        .where((AccelerationRun r) => !_deleted.contains(r.id))
        .toList();
    final Widget? banner = _alertBanner(controller);
    return HUDNavPage(
      title: 'Acceleration',
      body: Column(
        children: <Widget>[
          if (banner != null)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: HUDTheme.marginPortrait,
                vertical: 6,
              ),
              child: banner,
            ),
          Expanded(
            child: hudList(
              children: <Widget>[
                _status(p, controller, test, isActive),
                const SizedBox(height: HUDTheme.gap),
                _results(test?.results ?? const AccelerationResults()),
                const SizedBox(height: HUDTheme.gap),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    HUDIcon(HUDIcons.warningFill, size: 18, color: p.warn),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Closed road or track only.',
                        style: HUDFonts.text(15, FontWeight.w600)
                            .copyWith(color: p.textPrimary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: HUDTheme.gap),
                _button(p, controller, isActive),
                const SizedBox(height: HUDTheme.gap),
                Text(
                  'Times are approximate. Only speed and coolant are read '
                  'while the test is on; other gauges and alerts pause.',
                  textAlign: TextAlign.center,
                  style: HUDFonts.footnote.copyWith(color: p.textSecondary),
                ),
                const SizedBox(height: HUDTheme.sectionGap),
                if (runs.isNotEmpty)
                  HUDListSection(
                    header: const HUDSectionHeader('Past runs'),
                    children: <Widget>[
                      for (final AccelerationRun run in runs)
                        HUDDeleteRow(
                          key: ValueKey<String>(run.id),
                          id: run.id,
                          onDelete: () => _delete(run.id),
                          child: _row(p, run),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Same banner as the dashboard. On equal levels coolant wins: it is the only
  /// alert still updating during a test.
  Widget? _alertBanner(AppController controller) {
    if (_isMuted) return null;
    ActiveAlert? top;
    for (final ActiveAlert alert in controller.snapshot.alerts) {
      final ActiveAlert? best = top;
      if (best == null ||
          alert.level.index > best.level.index ||
          (alert.level == best.level &&
              alert.metric == const StandardMetric(MetricID.coolant))) {
        top = alert;
      }
    }
    final ActiveAlert? shown = top;
    if (shown == null || shown.level == AlertLevel.none) return null;
    return AlertBanner(
      alert: shown,
      info: MetricInfo.info(shown.metric, controller.settings),
      onAcknowledge: _mute,
    );
  }

  Widget _status(HUDPalette p, AppController controller, AccelerationView? test,
      bool isActive) {
    final double? kmh = isActive ? test?.speedKmh : null;
    final String? speed =
        kmh == null || !kmh.isFinite ? null : kmh.toStringAsFixed(0);
    final (HUDIcons, Color)? symbol = _headlineSymbol(p, test);
    return hudCard(
      child: SizedBox(
        width: double.infinity,
        child: Column(
          spacing: 6,
          children: <Widget>[
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                if (symbol != null) ...<Widget>[
                  HUDIcon(symbol.$1, size: 22, color: symbol.$2),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    _headline(controller, test),
                    textAlign: TextAlign.center,
                    style: HUDFonts.text(20, FontWeight.w600)
                        .copyWith(color: p.textPrimary),
                  ),
                ),
              ],
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: HUDValueText(
                speed ?? '--',
                unit: 'km/h',
                size: HUDTheme.testSpeedSize,
                isStale: speed == null,
              ),
            ),
            _Elapsed(
              startedAt: test != null && test.phase == AccelerationPhase.running
                  ? test.startedAt
                  : null,
              time: controller.services.time,
            ),
            if (test != null)
              Text(
                'Speed from ${_sourceName(test.source)}',
                style: HUDFonts.footnote.copyWith(color: p.textSecondary),
              ),
          ],
        ),
      ),
    );
  }

  String _headline(AppController controller, AccelerationView? test) {
    if (test == null) {
      return controller.sessionState is SessionPolling
          ? 'Tap Start test'
          : 'Connect to the car first';
    }
    return switch (test.phase) {
      AccelerationPhase.armed => 'Stop the car, or pass 100 km/h for 100-200',
      AccelerationPhase.ready => 'Ready. Go.',
      AccelerationPhase.running =>
        test.isRolling ? 'Running 100-200' : 'Running',
      AccelerationPhase.finished => 'Finished',
      AccelerationPhase.cancelled => switch (test.cancelReason) {
          AccelerationCancelReason.user || null => 'Test stopped',
          AccelerationCancelReason.slowedDown =>
            'Run ended: car slowed down',
          AccelerationCancelReason.signalLost =>
            'Run ended: speed signal lost',
          AccelerationCancelReason.timeout => 'Test timed out',
        },
    };
  }

  (HUDIcons, Color)? _headlineSymbol(HUDPalette p, AccelerationView? test) {
    if (test == null) return null;
    return switch (test.phase) {
      AccelerationPhase.armed => null,
      AccelerationPhase.ready => (HUDIcons.checkmarkCircle, p.accent),
      AccelerationPhase.running => (HUDIcons.stopwatch, p.accent),
      AccelerationPhase.finished => (HUDIcons.checkmarkCircleFill, p.accent),
      AccelerationPhase.cancelled =>
        test.cancelReason == AccelerationCancelReason.user
            ? (HUDIcons.stopFill, p.warn)
            : (HUDIcons.warningFill, p.warn),
    };
  }

  Widget _results(AccelerationResults r) {
    final double? trap = r.trapSpeedKmh;
    final List<Widget> tiles = <Widget>[
      _ResultTile(title: '0-100 km/h', seconds: r.zeroTo100),
      _ResultTile(title: '100-200 km/h', seconds: r.hundredTo200),
      _ResultTile(title: '0-200 km/h', seconds: r.zeroTo200),
      _ResultTile(
        title: '1/4 mile',
        seconds: r.quarterMile,
        note: trap == null || !trap.isFinite
            ? null
            : 'at ${trap.toStringAsFixed(0)} km/h',
      ),
    ];
    final int columns = HUDTheme.columns(context, 2);
    return Column(
      spacing: HUDTheme.gap,
      children: <Widget>[
        for (int start = 0; start < tiles.length; start += columns)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: HUDTheme.gap,
            children: <Widget>[
              for (int i = start; i < start + columns; i++)
                Expanded(
                  child: i < tiles.length ? tiles[i] : const SizedBox.shrink(),
                ),
            ],
          ),
      ],
    );
  }

  Widget _button(HUDPalette p, AppController controller, bool isActive) {
    if (isActive) {
      return _TestButton(
        title: 'Stop',
        symbol: HUDIcons.stopFill,
        fill: p.surfaceHi,
        text: p.textPrimary,
        onTap: controller.stopAccelerationTest,
      );
    }
    return _TestButton(
      title: 'Start test',
      fill: p.accent,
      text: p.onAccent,
      onTap: controller.sessionState is SessionPolling
          ? controller.startAccelerationTest
          : null,
    );
  }

  Widget _row(HUDPalette p, AccelerationRun run) {
    final AccelerationResults r = run.results;
    final double? trapSpeed = r.trapSpeedKmh;
    final String trap = trapSpeed == null || !trapSpeed.isFinite
        ? ''
        : '1/4 mile at ${trapSpeed.toStringAsFixed(0)} km/h. ';
    return MergeSemantics(
      child: hudRow(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: <Widget>[
              Text(
                hudDateTime(run.date),
                style: HUDFonts.headline.copyWith(color: p.textPrimary),
              ),
              HUDStatGrid(
                columns: HUDTheme.columns(context, 4),
                rowSpacing: 8,
                children: <Widget>[
                  HUDStat(label: '0-100', value: _time(r.zeroTo100)),
                  HUDStat(label: '100-200', value: _time(r.hundredTo200)),
                  HUDStat(label: '0-200', value: _time(r.zeroTo200)),
                  HUDStat(label: '1/4 mile', value: _time(r.quarterMile)),
                ],
              ),
              Text(
                '${trap}Speed from ${_sourceName(run.source)}',
                style: HUDFonts.footnote.copyWith(color: p.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Running time. Always the same height, so nothing moves when a run starts.
class _Elapsed extends StatefulWidget {
  const _Elapsed({required this.startedAt, required this.time});

  final DateTime? startedAt;
  final TimeSource time;

  @override
  State<_Elapsed> createState() => _ElapsedState();
}

class _ElapsedState extends State<_Elapsed> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _update();
  }

  @override
  void didUpdateWidget(_Elapsed oldWidget) {
    super.didUpdateWidget(oldWidget);
    _update();
  }

  void _update() {
    if (widget.startedAt == null) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer.periodic(const Duration(milliseconds: 100), (_) {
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
    final HUDPalette p = HUDThemeScope.of(context);
    final DateTime? start = widget.startedAt;
    double seconds = 0;
    if (start != null) {
      final int ms = widget.time.now().difference(start).inMilliseconds;
      if (ms > 0) seconds = ms / 1000;
    }
    return Opacity(
      opacity: start == null ? 0 : 1,
      child: Text(
        '${seconds.toStringAsFixed(1)} s',
        style: HUDTheme.numeral(size: HUDTheme.cardValueSize)
            .copyWith(color: p.accent),
      ),
    );
  }
}

/// One result. Flashes once when its time lands, never when an old result is shown again.
class _ResultTile extends StatefulWidget {
  const _ResultTile({required this.title, required this.seconds, this.note});

  final String title;
  final double? seconds;
  final String? note;

  @override
  State<_ResultTile> createState() => _ResultTileState();
}

class _ResultTileState extends State<_ResultTile> {
  int _landed = 0;

  @override
  void didUpdateWidget(_ResultTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.seconds == null && widget.seconds != null) _landed += 1;
  }

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    final bool hasResult = widget.seconds != null;
    return MergeSemantics(
      child: HUDResultFlash(
        trigger: _landed,
        child: hudCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(child: HUDLabel(widget.title)),
                  const SizedBox(width: 6),
                  ExcludeSemantics(
                    child: Opacity(
                      opacity: hasResult ? 1 : 0,
                      child: HUDIcon(HUDIcons.checkmarkCircleFill,
                          size: 16, color: p.accent),
                    ),
                  ),
                ],
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: HUDValueText(_time(widget.seconds),
                    size: 40, isStale: !hasResult),
              ),
              Text(
                widget.note ?? 'seconds',
                style: HUDFonts.caption.copyWith(color: p.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-width solid capsule. Grey when disabled.
class _TestButton extends StatelessWidget {
  const _TestButton({
    required this.title,
    required this.fill,
    required this.text,
    required this.onTap,
    this.symbol,
  });

  final String title;
  final HUDIcons? symbol;
  final Color fill;
  final Color text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    final Color color = onTap == null ? p.stale : text;
    final HUDIcons? icon = symbol;
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: Material(
        color: onTap == null ? p.surfaceHi : fill,
        shape: StadiumBorder(side: BorderSide(color: p.hairline)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 50),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    HUDIcon(icon, size: 20, color: color),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      title,
                      style: HUDFonts.text(20, FontWeight.w600)
                          .copyWith(color: color),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
