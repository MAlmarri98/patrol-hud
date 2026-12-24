import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';

import '../../app/app_scope.dart';
import '../../app/session_log.dart';
import '../../core/interfaces.dart';
import '../../core/vehicle/app_settings.dart';
import '../components/hud_controls.dart';
import '../components/hud_format.dart';
import '../components/hud_list.dart';
import '../components/hud_page.dart';
import '../dashboard/metric_info.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import '../settings/adapter_picker_view.dart';
import '../console/raw_console_view.dart';
import '../consult/consult_ii_live_view.dart';
import '../consult/consult_probe_view.dart';
import '../custompids/custom_pid_list_view.dart';

/// What Diagnostics tells the speed limit service. Applied only when it changes.
typedef _Sync = ({
  bool visible,
  bool active,
  bool enabled,
  int toleranceKmh,
  bool isDemo,
});

/// Connection, protocol, performance and service state in plain rows.
class DiagnosticsView extends StatefulWidget {
  const DiagnosticsView({super.key});

  @override
  State<DiagnosticsView> createState() => _DiagnosticsViewState();
}

class _DiagnosticsViewState extends State<DiagnosticsView>
    with WidgetsBindingObserver {
  AppController? _app;
  AppLifecycleState _lifecycle = AppLifecycleState.resumed;
  _Sync? _applied;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lifecycle = WidgetsBinding.instance.lifecycleState ??
        AppLifecycleState.resumed;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    setState(() => _lifecycle = state);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final _Sync? last = _applied;
    if (last != null && last.visible) {
      _app?.speedLimit.setDiagnosticsVisible(
        false,
        sessionRunning: last.active,
        enabled: last.enabled,
        toleranceKmh: last.toleranceKmh,
        isDemo: last.isDemo,
      );
    }
    super.dispose();
  }

  void _scheduleSync(AppController app, _Sync next) {
    if (next == _applied) return;
    _applied = next;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      app.speedLimit.setDiagnosticsVisible(
        next.visible,
        sessionRunning: next.active,
        enabled: next.enabled,
        toleranceKmh: next.toleranceKmh,
        isDemo: next.isDemo,
      );
    });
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

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    _app = app;
    final AppSettings settings = app.settings;
    final Diagnostics diagnostics = app.diagnostics;
    final SessionState state = app.sessionState;
    final HUDPalette palette = HUDThemeScope.of(context);
    final bool isDemo = settings.transport is DemoTransport;
    final bool shown = HUDTabScope.isActiveOf(context) &&
        (ModalRoute.of(context)?.isCurrent ?? true);

    _scheduleSync(app, (
      visible: shown && _lifecycle == AppLifecycleState.resumed,
      active: _isActive(state),
      enabled: settings.speedLimitWarningEnabled,
      toleranceKmh: settings.speedLimitToleranceKmh,
      isDemo: isDemo,
    ));

    final String? lastError = diagnostics.lastError;
    final List<(String, double)> rates = <(String, double)>[
      for (final MapEntry<MetricKey, double> entry
          in diagnostics.rateHz.entries)
        (MetricInfo.info(entry.key, settings).name, entry.value),
    ]..sort(((String, double) a, (String, double) b) => a.$1.compareTo(b.$1));
    final bool rateLive = state is SessionPolling || isDemo;

    Widget mono(String title, String? value) =>
        hudRow(child: HUDValueRow(title, value ?? '--', isMono: true));
    Widget tool(String title, HUDIcons symbol, Widget page) => HUDNavRow(
          onTap: () => unawaited(hudPush(context, page)),
          child: HUDRowLabel(title, symbol),
        );

    return HUDNavPage(
      title: 'Diagnostics',
      large: true,
      children: <Widget>[
        HUDListSection(
          header: const HUDListHeader('Connection'),
          children: <Widget>[
            hudRow(child: _stateRow(state, palette)),
            mono(
              'Adapter',
              diagnostics.adapterName ?? settings.adapter?.name,
            ),
            mono('ELM version', diagnostics.elmVersion),
            hudRow(
              onTap: () =>
                  unawaited(hudSheet(context, const AdapterPickerView())),
              child: const HUDRowLabel('Choose adapter', HUDIcons.radioWaves),
            ),
            hudRow(
              child: HUDAdaptiveStack(
                children: <Widget>[
                  HUDPrimaryButton(
                    fillsWidth: false,
                    onPressed: app.startSession,
                    child: const HUDIconLabel('Start', HUDIcons.playFill),
                  ),
                  HUDSecondaryButton(
                    fillsWidth: false,
                    onPressed: app.stopSession,
                    child: const HUDDestructiveLabel('Stop', HUDIcons.stopFill),
                  ),
                ],
              ),
            ),
          ],
        ),
        HUDListSection(
          header: const HUDListHeader('Protocol'),
          children: <Widget>[
            mono('Active (ATDPN)', diagnostics.protocolDescription),
            mono(
              'Remembered',
              switch (settings.session.rememberedProtocol) {
                null => null,
                final OBDProtocol protocol => _protocolName(protocol),
              },
            ),
            mono(
              'Voltage source',
              switch (diagnostics.voltageSource) {
                VoltageSource.pid0142 => 'PID 0142',
                VoltageSource.atrv => 'ATRV (adapter pin)',
                VoltageSource.none => null,
              },
            ),
            if (lastError != null)
              hudRow(
                child: HUDValueRow(
                  'Last error',
                  lastError,
                  symbol: HUDIcons.warningFill,
                  tint: palette.warn,
                ),
              ),
            HUDNavRow(
              onTap: () => unawaited(hudPush(context, const LogView())),
              child: const HUDRowLabel(
                'Init and session log',
                HUDIcons.listRectangle,
              ),
            ),
            hudRow(child: const LogActions()),
          ],
        ),
        HUDListSection(
          header: const HUDListHeader('Performance'),
          children: <Widget>[
            hudRow(
              child: MergeSemantics(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: <Widget>[
                    Text(
                      rateLive
                          ? diagnostics.totalRateHz.toStringAsFixed(1)
                          : '--',
                      style: HUDTheme.numeral(size: 34).copyWith(
                        color: rateLive ? palette.accent : palette.stale,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'readings / s',
                        style: HUDTheme.unit
                            .copyWith(color: palette.textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            for (final (String name, double hz) in rates)
              mono(name, '${hz.toStringAsFixed(2)} Hz'),
            mono('Timeouts', '${diagnostics.timeouts}'),
            mono('NO DATA', '${diagnostics.noData}'),
          ],
        ),
        HUDListSection(
          header: const HUDListHeader('Supported PIDs (mode 01)'),
          children: <Widget>[
            hudRow(child: _SupportedPIDs(supported: diagnostics.supported)),
          ],
        ),
        _SpeedLimitSection(app: app, active: shown),
        HUDListSection(
          header: const HUDListHeader('Fuel model'),
          children: <Widget>[
            mono(
              'Method',
              switch (app.fuel.method) {
                FuelMethod.injector => 'Injector pulse',
                FuelMethod.maf => 'MAF fallback',
                null => null,
              },
            ),
            mono(
              'Km learned',
              '${app.fuel.totals.km.toStringAsFixed(1)} km',
            ),
            mono(
              'k (L per injector-ms)',
              _exponent(
                _currentK(app.fuel.totals, settings.fuelTargetLitersPer100),
              ),
            ),
            mono(
              'Calibrated vs raw',
              'x${app.fuel.calibrationVsRaw(settings.fuelTargetLitersPer100).toStringAsFixed(3)}',
            ),
          ],
        ),
        HUDListSection(
          header: const HUDListHeader('Tools'),
          children: <Widget>[
            tool(
              'Raw console',
              HUDIcons.listBullet,
              const RawConsoleView(),
            ),
            tool(
              'Custom PIDs',
              HUDIcons.function,
              const CustomPIDListView(),
            ),
            tool(
              'Nissan Consult II probe',
              HUDIcons.search,
              const ConsultProbeView(),
            ),
            tool(
              'Nissan Consult II live',
              HUDIcons.waveform,
              const ConsultIILiveView(),
            ),
          ],
        ),
      ],
    );
  }

  static HUDValueRow _stateRow(SessionState state, HUDPalette palette) {
    final (String, HUDIcons, Color) look = switch (state) {
      SessionIdle() => (
          'Idle',
          HUDIcons.pauseCircle,
          palette.textSecondary,
        ),
      SessionConnecting() => (
          'Connecting',
          HUDIcons.ellipsisCircle,
          palette.textSecondary,
        ),
      SessionInitializing(:final String step) => (
          'Initialising ($step)',
          HUDIcons.ellipsisCircle,
          palette.textSecondary,
        ),
      SessionNegotiating() => (
          'Negotiating protocol',
          HUDIcons.ellipsisCircle,
          palette.textSecondary,
        ),
      SessionDiscovering() => (
          'Reading supported PIDs',
          HUDIcons.ellipsisCircle,
          palette.textSecondary,
        ),
      SessionPolling() => (
          'Live',
          HUDIcons.checkmarkCircleFill,
          palette.accent,
        ),
      SessionWaitingForECU() => (
          'Waiting for ECU',
          HUDIcons.clockFill,
          palette.warn,
        ),
      SessionReconnecting(:final int attempt) => (
          'Reconnecting (attempt $attempt)',
          HUDIcons.arrowClockwise,
          palette.warn,
        ),
      SessionUnavailable(:final TransportUnavailable why) => (
          'Unavailable (${_whyText(why)})',
          HUDIcons.warningFill,
          palette.crit,
        ),
    };
    return HUDValueRow('State', look.$1, symbol: look.$2, tint: look.$3);
  }

  static String _whyText(TransportUnavailable why) => switch (why) {
        TransportUnavailable.bluetoothOff => 'Bluetooth off',
        TransportUnavailable.unauthorized => 'no Bluetooth permission',
        TransportUnavailable.unsupported => 'Bluetooth not supported',
        TransportUnavailable.noAdapterSelected => 'no adapter selected',
      };

  static String _protocolName(OBDProtocol protocol) => switch (protocol) {
        OBDProtocol.auto => 'Automatic',
        OBDProtocol.j1850pwm => 'SAE J1850 PWM',
        OBDProtocol.j1850vpw => 'SAE J1850 VPW',
        OBDProtocol.iso9141 => 'ISO 9141-2',
        OBDProtocol.kwpSlow => 'ISO 14230-4 KWP (5 baud)',
        OBDProtocol.kwpFast => 'ISO 14230-4 KWP (fast)',
        OBDProtocol.can11x500 => 'ISO 15765-4 CAN (11/500)',
        OBDProtocol.can29x500 => 'ISO 15765-4 CAN (29/500)',
        OBDProtocol.can11x250 => 'ISO 15765-4 CAN (11/250)',
        OBDProtocol.can29x250 => 'ISO 15765-4 CAN (29/250)',
      };

  /// Litres per injector-ms: learned after 20 km, before that the seed from air flow.
  static double? _currentK(FuelTotals totals, double? target) {
    if (target != null && totals.injectorKm >= 20 && totals.injectorMs > 0) {
      return target * totals.injectorKm / 100 / totals.injectorMs;
    }
    if (totals.seedMs > 0 && totals.seedLiters > 0) {
      return totals.seedLiters / totals.seedMs;
    }
    return null;
  }

  /// 1.234e-05, like printf %.3e.
  static String? _exponent(double? value) {
    if (value == null || !value.isFinite) return null;
    final List<String> parts = value.toStringAsExponential(3).split('e');
    if (parts.length != 2) return value.toString();
    final String sign = parts[1].startsWith('-') ? '-' : '+';
    final String digits = parts[1].replaceAll(RegExp('[+-]'), '');
    return '${parts[0]}e$sign${digits.padLeft(2, '0')}';
  }
}

/// PIDs 01 to 60 in three groups. Supported ones are filled and edged.
class _SupportedPIDs extends StatelessWidget {
  const _SupportedPIDs({required this.supported});

  final Set<PID> supported;

  @override
  Widget build(BuildContext context) {
    final HUDPalette palette = HUDThemeScope.of(context);
    if (supported.isEmpty) {
      return Text(
        'Not read yet. Supported PIDs appear after connecting.',
        style: HUDFonts.bodyText.copyWith(color: palette.textSecondary),
      );
    }
    final Set<int> codes = <int>{
      for (final PID pid in supported)
        if (pid.mode == 1) pid.code,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final (int start, String title) in const <(int, String)>[
          (0x01, '01-20'),
          (0x21, '21-40'),
          (0x41, '41-60'),
        ]) ...<Widget>[
          if (start > 0x01) const SizedBox(height: 12),
          HUDLabel(title),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints box) {
              const double gap = 6;
              final int columns =
                  math.max(1, ((box.maxWidth + gap) / (40 + gap)).floor());
              final double width =
                  ((box.maxWidth - gap * (columns - 1)) / columns)
                      .floorToDouble();
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: <Widget>[
                  for (int code = start; code < start + 0x20; code++)
                    _chip(code, codes.contains(code), width, palette),
                ],
              );
            },
          ),
        ],
      ],
    );
  }

  Widget _chip(int code, bool isSupported, double width, HUDPalette palette) {
    final String text = code.toRadixString(16).padLeft(2, '0').toUpperCase();
    return Semantics(
      label: 'PID $text ${isSupported ? 'supported' : 'not supported'}',
      excludeSemantics: true,
      child: Container(
        width: width,
        height: 28,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSupported ? palette.surfaceHi : null,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isSupported ? palette.accent : palette.hairline,
            width: isSupported ? 1.5 : 1,
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            text,
            style: HUDTheme.console.copyWith(
              fontWeight: isSupported ? FontWeight.w700 : FontWeight.w400,
              color:
                  isSupported ? palette.textPrimary : palette.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Speed limit service state, refreshed every second because it shows ages.
class _SpeedLimitSection extends StatefulWidget {
  const _SpeedLimitSection({required this.app, required this.active});

  final AppController app;
  final bool active;

  @override
  State<_SpeedLimitSection> createState() => _SpeedLimitSectionState();
}

class _SpeedLimitSectionState extends State<_SpeedLimitSection> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.active) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  List<(String, String)> _lines() => speedLimitStatusLines(
        widget.app.speedLimit.status,
        widget.app.services.time.now(),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: ObservableListenable(widget.app.speedLimit),
        builder: (BuildContext context, Widget? child) => HUDListSection(
          header: const HUDListHeader('Speed limit'),
          children: <Widget>[
            hudRow(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: <Widget>[
                  for (final (String label, String value) in _lines())
                    HUDValueRow(label, value, isMono: true),
                ],
              ),
            ),
            hudRow(
              onTap: () => unawaited(
                Clipboard.setData(
                  ClipboardData(
                    text: <String>[
                      'Speed limit status',
                      for (final (String label, String value) in _lines())
                        '$label: $value',
                    ].join('\n'),
                  ),
                ),
              ),
              child: const HUDRowLabel('Copy status', HUDIcons.copy),
            ),
          ],
        ),
      );
}

/// The lines of the "Speed limit" section, same order and wording as the iPhone app.
List<(String, String)> speedLimitStatusLines(
  SpeedLimitStatus s,
  DateTime now,
) {
  int age(DateTime date) => now.difference(date).inSeconds;
  final SpeedLimitDataSource? source = s.dataSource;
  final SpeedLimitInactiveReason? reason = s.inactiveReason;
  final DateTime? fixDate = s.fixDate;
  final double? accuracy = s.fixAccuracyMeters;
  final double? course = s.courseDegrees;
  final double? cached = s.cachedAreaMeters;
  final SpeedLimitNearestRoad? nearest = s.nearest;
  final double? speed = s.speedKmh;
  final SpeedLimitIgnoredRoad? ignored = s.ignoredRoad;
  final double? limit = s.limitKmh;
  final double? limitDistance = s.limitDistanceMeters;

  return <(String, String)>[
    (
      'Feature',
      s.enabled ? 'On, tolerance ${s.toleranceKmh} km/h' : 'Off',
    ),
    (
      'Lookup',
      s.lookupActive
          ? 'Active'
          : 'Inactive${reason == null ? '' : ' (${reason.text})'}',
    ),
    if (s.isDemo)
      (
        'Source',
        'Demo mode: speed is simulated; the limit uses the device GPS, which '
            'does not follow the demo route',
      ),
    (
      'Location permission',
      switch (s.permission) {
        LocationPermission.notAsked => 'not asked',
        LocationPermission.denied => 'denied',
        LocationPermission.granted => 'when in use',
      },
    ),
    (
      'Last GPS fix',
      fixDate == null
          ? 'none'
          : 'accuracy ${accuracy == null ? '-' : '${accuracy.toStringAsFixed(0)} m'}, '
              'age ${age(fixDate)} s, '
              'course ${course == null ? '-' : '${course.toStringAsFixed(0)} deg'}',
    ),
    ('Overpass request', _requestText(s, now)),
    if (source != null)
      (
        'Road data source',
        switch (source.kind) {
          SpeedLimitDataKind.bundled =>
            'built-in UAE data (OSM, ${_day(source.date)} UTC)',
          SpeedLimitDataKind.network =>
            'Overpass server ${source.host ?? '-'}',
          SpeedLimitDataKind.disk => _diskText(source.date, now),
        },
      ),
    for (final OverpassServerError error in s.serverErrors)
      ('Server ${error.host}', error.message),
    (
      'Cached area',
      cached == null ? 'none' : '${cached.toStringAsFixed(0)} m across',
    ),
    if (nearest == null)
      (
        'Nearest road',
        'none in cache (roads without a maxspeed tag are not fetched)',
      )
    else ...<(String, String)>[
      ('Nearest road', _roadText(nearest)),
      (
        'Distance',
        '${nearest.distanceMeters.toStringAsFixed(0)} m, '
            '${nearest.withinMatchDistance ? 'within' : 'outside'} 30 m match',
      ),
      ('maxspeed tag', nearest.rawMaxspeed ?? 'none'),
    ],
    (
      'Speed used',
      speed == null
          ? 'unknown'
          : '${speed.toStringAsFixed(0)} km/h (${s.speedSource ?? '-'})',
    ),
    if (ignored != null)
      (
        'Ignored road',
        '${ignored.name ?? 'unnamed road'} '
            '${ignored.limitKmh.toStringAsFixed(0)} km/h ignored (<60)',
      ),
    (
      'Current limit',
      limit != null
          ? '${limit.toStringAsFixed(0)} km/h'
          : ignored != null
              ? 'none (no main road in range)'
              : 'unknown',
    ),
    if (limit != null && s.limitIsApproximate)
      (
        'Limit source',
        'approximate: nearest main road ${s.limitWayName ?? 'unnamed road'}'
            ', ${limitDistance == null ? '?' : limitDistance.toStringAsFixed(0)} m',
      ),
    ('Over limit', s.isOver ? 'Yes' : 'No'),
  ];
}

String _requestText(SpeedLimitStatus s, DateTime now) {
  final OverpassOutcome? outcome = s.requestOutcome;
  final DateTime? date = s.requestDate;
  final DateTime? retry = s.nextRetryDate;
  if (s.dataSource?.kind == SpeedLimitDataKind.bundled &&
      outcome == null &&
      !s.requestInFlight) {
    return 'not needed (built-in data)';
  }
  final List<String> parts = <String>[
    if (s.requestInFlight) 'in flight',
    if (outcome != null)
      switch (outcome.kind) {
        OverpassOutcomeKind.ok => 'OK, ${outcome.number ?? 0} roads',
        OverpassOutcomeKind.http => 'HTTP ${outcome.number ?? '-'}',
        OverpassOutcomeKind.timeout => 'timeout',
        OverpassOutcomeKind.offline => 'offline',
        OverpassOutcomeKind.failed => 'failed (${outcome.message ?? '-'})',
        OverpassOutcomeKind.invalidResponse => 'invalid response',
      },
    if (outcome != null && date != null)
      '${now.difference(date).inSeconds} s ago',
  ];
  if (parts.isEmpty) parts.add('none yet');
  if (outcome?.kind != OverpassOutcomeKind.ok &&
      retry != null &&
      retry.isAfter(now)) {
    final int seconds = (retry.difference(now).inMilliseconds / 1000).ceil();
    parts.add('throttled, next retry in $seconds s');
  }
  return parts.join(', ');
}

String _roadText(SpeedLimitNearestRoad road) {
  final String? name = road.name;
  final String? highway = road.highway;
  if (name == null) return highway ?? 'unnamed road';
  return highway == null ? name : '$name ($highway)';
}

String _day(DateTime? date) {
  if (date == null) return '-';
  final DateTime d = date.toUtc();
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

String _diskText(DateTime? date, DateTime now) {
  if (date == null) return 'disk cache';
  final int days = math.max(0, now.difference(date).inDays);
  return 'disk cache, $days ${days == 1 ? 'day' : 'days'} old';
}

/// The session log as plain text, oldest first, with what is needed to read it.
String sessionLogText(AppController app) {
  final Diagnostics d = app.diagnostics;
  final String? lastError = d.lastError;
  return <String>[
    'PATROL HUD session log',
    'Adapter: ${d.adapterName ?? app.settings.adapter?.name ?? '--'}',
    'ELM version: ${d.elmVersion ?? '--'}',
    'Protocol: ${d.protocolDescription ?? '--'}',
    'Vehicle protocol: ${app.settings.vehicleProtocol.name}',
    'Last error: ${lastError == null ? '--' : SessionLog().masked(lastError)}',
    '',
    for (final LogEntry e in app.log)
      '${e.date.toLocal().toIso8601String()} ${e.level.name} '
          '${e.category.name} ${e.message}',
  ].join('\n');
}

/// Share log and Copy log.
class LogActions extends StatefulWidget {
  const LogActions({super.key});

  @override
  State<LogActions> createState() => _LogActionsState();
}

class _LogActionsState extends State<LogActions> {
  Timer? _reset;
  String? _message;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  void _show(String message) {
    if (!mounted) return;
    setState(() => _message = message);
    _reset?.cancel();
    _reset = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _message = null);
    });
  }

  Future<void> _share() async {
    final AppController app = AppScope.read(context);
    try {
      await app.services.share.shareTextFile(
        fileName: 'patrol-hud-log.txt',
        text: sessionLogText(app),
      );
    } on Object {
      _show('Could not open sharing. Use Copy log.');
    }
  }

  Future<void> _copy() async {
    final AppController app = AppScope.read(context);
    try {
      await Clipboard.setData(ClipboardData(text: sessionLogText(app)));
      _show('Log copied');
    } on Object {
      _show('Could not copy the log.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final String? message = _message;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        HUDAdaptiveStack(
          children: <Widget>[
            HUDSecondaryButton(
              fillsWidth: false,
              onPressed: () => unawaited(_share()),
              child: const HUDIconLabel('Share log', HUDIcons.share),
            ),
            HUDSecondaryButton(
              fillsWidth: false,
              onPressed: () => unawaited(_copy()),
              child: const HUDIconLabel('Copy log', HUDIcons.copy),
            ),
          ],
        ),
        if (message != null) ...<Widget>[
          const SizedBox(height: 6),
          Semantics(
            liveRegion: true,
            child: Text(
              message,
              style: HUDFonts.footnote.copyWith(
                color: HUDThemeScope.of(context).textSecondary,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Init and session log, newest first.
class LogView extends StatelessWidget {
  const LogView({super.key});

  @override
  Widget build(BuildContext context) {
    final List<LogEntry> log = AppScope.of(context).log;
    final HUDPalette palette = HUDThemeScope.of(context);
    return HUDNavPage(
      title: 'Session log',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: LogActions(),
          ),
          Expanded(
            child: log.isEmpty
                ? Center(
                    child: Text(
                      'No log entries yet',
                      style: HUDFonts.bodyText
                          .copyWith(color: palette.textSecondary),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                    itemCount: log.length,
                    itemBuilder: (BuildContext context, int index) =>
                        _LogRow(entry: log[log.length - 1 - index]),
                  ),
          ),
        ],
      ),
    );
  }
}

class _LogRow extends StatelessWidget {
  const _LogRow({required this.entry});

  final LogEntry entry;

  @override
  Widget build(BuildContext context) {
    final HUDPalette palette = HUDThemeScope.of(context);
    final (HUDIcons, Color, String)? mark = switch (entry.level) {
      LogLevel.error => (HUDIcons.xmarkOctagonFill, palette.crit, 'Error'),
      LogLevel.warning => (HUDIcons.warningFill, palette.warn, 'Warning'),
      LogLevel.debug || LogLevel.info => null,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.hairline)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: <Widget>[
            Text(
              '${hudTime(entry.date)} ${entry.category.name}',
              style: HUDTheme.axis.copyWith(color: palette.textSecondary),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (mark != null) ...<Widget>[
                  Semantics(
                    label: mark.$3,
                    child: HUDIcon(mark.$1, size: 14, color: mark.$2),
                  ),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    entry.message,
                    style:
                        HUDTheme.console.copyWith(color: palette.textPrimary),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
