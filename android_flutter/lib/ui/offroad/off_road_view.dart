// Off-road: roll and pitch, heading, altitude, speeds and the largest tilt.
import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../../app/app_scope.dart';
import '../../core/interfaces.dart';
import '../../core/vehicle/off_road_heading.dart';
import '../components/hud_confirm.dart';
import '../components/hud_format.dart';
import '../components/hud_list.dart';
import '../components/hud_page.dart';
import '../dashboard/alert_banner.dart';
import '../dashboard/metric_info.dart';
import '../kit/hud_components.dart';
import '../components/hud_controls.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import 'off_road_warning_sheet.dart';
import 'tilt_instrument.dart';

enum _MenuItem { warning, reset }

class OffRoadView extends StatefulWidget {
  const OffRoadView({super.key});

  @override
  State<OffRoadView> createState() => _OffRoadViewState();
}

class _OffRoadViewState extends State<OffRoadView> {
  AppController? _controller;
  Listenable? _sensors;
  bool _isActive = false;
  bool _rollWarned = false;
  bool _pitchWarned = false;

  bool _isMuted = false;
  Timer? _muteTimer;

  bool _isSetting = false;
  LevelResult? _note;
  Timer? _noteTimer;

  TiltMax? _undo;
  Timer? _undoTimer;

  @override
  void initState() {
    super.initState();
    final AppController controller = AppScope.read(context);
    _controller = controller;
    final Listenable sensors = ObservableListenable(controller.phone);
    _sensors = sensors;
    sensors.addListener(_onReadings);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Another tab hides this screen without removing it.
    final bool isActive = HUDTabScope.isActiveOf(context);
    if (isActive == _isActive) return;
    _isActive = isActive;
    // Not during the build: starting notifies.
    scheduleMicrotask(isActive ? _start : _stop);
  }

  @override
  void dispose() {
    _sensors?.removeListener(_onReadings);
    _muteTimer?.cancel();
    _noteTimer?.cancel();
    _undoTimer?.cancel();
    if (_isActive) scheduleMicrotask(_stop);
    super.dispose();
  }

  void _start() {
    if (!mounted || !_isActive) return;
    final AppController? controller = _controller;
    if (controller == null) return;
    controller.phone.start(PhoneSensorConsumer.offRoad, const <PhoneSensorNeed>{
      PhoneSensorNeed.motion,
      PhoneSensorNeed.location,
      PhoneSensorNeed.compass,
    });
    unawaited(
        Future<void>.sync(() => controller.services.screenAwake.setAwake(true)));
  }

  void _stop() {
    final AppController? controller = _controller;
    if (controller == null) return;
    controller.phone.stop(PhoneSensorConsumer.offRoad);
    final bool keepAwake = controller.settings.keepAwake &&
        controller.sessionState is SessionPolling;
    unawaited(Future<void>.sync(
        () => controller.services.screenAwake.setAwake(keepAwake)));
  }

  void _onReadings() {
    final AppController? controller = _controller;
    if (!mounted || controller == null) return;
    final PhoneReadings readings = controller.phone.readings;
    final TiltWarning warning = controller.phone.warning;
    if (readings.rollWarning && !_rollWarned) _warn('Roll', warning.roll);
    if (readings.pitchWarning && !_pitchWarned) _warn('Pitch', warning.pitch);
    _rollWarned = readings.rollWarning;
    _pitchWarned = readings.pitchWarning;
  }

  void _warn(String name, double limit) {
    unawaited(HapticFeedback.heavyImpact());
    _announce('$name over your ${limit.toStringAsFixed(0)} degree warning');
  }

  void _announce(String text) => unawaited(SemanticsService.sendAnnouncement(
      View.of(context), text, TextDirection.ltr));

  void _mute() {
    _muteTimer?.cancel();
    setState(() => _isMuted = true);
    _muteTimer = Timer(const Duration(seconds: 60), () {
      if (mounted) setState(() => _isMuted = false);
    });
  }

  Future<void> _choose(_MenuItem item) async {
    switch (item) {
      case _MenuItem.warning:
        await hudSheet(context, const OffRoadWarningSheet(),
            heightFactor: 0.55);
      case _MenuItem.reset:
        final bool isSure = await hudConfirm(
          context,
          title: 'Reset level? Angles will be measured from the phone again.',
          action: 'Reset level',
        );
        if (!isSure || !mounted) return;
        AppScope.read(context).phone.resetLevel();
        _forgetUndo();
    }
  }

  /// A new level makes the old maximum meaningless.
  void _forgetUndo() {
    _undoTimer?.cancel();
    setState(() => _undo = null);
  }

  void _resetMax(PhoneSensorsController phone) {
    final TiltMax? old = _undo;
    _undoTimer?.cancel();
    if (old != null) {
      phone.restoreMax(old);
      setState(() => _undo = null);
      return;
    }
    final TiltMax before = phone.resetMax();
    setState(() => _undo = before);
    _undoTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _undo = null);
    });
  }

  Future<void> _setLevel() async {
    if (_isSetting) return;
    final AppController controller = AppScope.read(context);
    final Reading speed =
        controller.snapshot.reading(const StandardMetric(MetricID.speed));
    _noteTimer?.cancel();
    setState(() {
      _isSetting = true;
      _note = null;
    });
    LevelResult result;
    try {
      result = await controller.phone.setLevel(
        vehicleSpeedKmh:
            speed.status == ReadingStatus.fresh ? speed.value : null,
      );
    } on Object {
      result = LevelResult.notSteady;
    }
    if (!mounted) return;
    setState(() {
      _isSetting = false;
      _note = result;
    });
    if (result == LevelResult.saved) {
      unawaited(HapticFeedback.mediumImpact());
      _forgetUndo();
    }
    _announce(_noteText(result));
    _noteTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _note = null);
    });
  }

  static String _noteText(LevelResult result) => switch (result) {
        LevelResult.saved => 'Level set',
        LevelResult.moving => 'Stop the vehicle to set level',
        LevelResult.notSteady =>
          'Not steady. Keep the vehicle still and try again',
      };

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    final AppController controller = AppScope.of(context);
    final PhoneSensorsController phone = controller.phone;
    final Widget? banner = _alertBanner(controller);
    return HUDNavPage(
      title: 'Off-road',
      trailing: PopupMenuButton<_MenuItem>(
        tooltip: 'Options',
        color: p.surfaceHi,
        position: PopupMenuPosition.under,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: p.hairline),
        ),
        icon: HUDIcon(HUDIcons.ellipsisCircle, size: 22, color: p.accent),
        onSelected: (_MenuItem item) => unawaited(_choose(item)),
        itemBuilder: (BuildContext context) => <PopupMenuEntry<_MenuItem>>[
          PopupMenuItem<_MenuItem>(
            value: _MenuItem.warning,
            child: HUDIconLabel('Warning angle', HUDIcons.warning,
                color: p.textPrimary),
          ),
          PopupMenuItem<_MenuItem>(
            value: _MenuItem.reset,
            child: HUDIconLabel(
                'Reset level', HUDIcons.arrowCounterclockwise,
                color: p.textPrimary),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (banner != null)
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: banner,
            ),
          Expanded(
            child: ListenableBuilder(
              listenable: ObservableListenable(phone),
              builder: (BuildContext context, Widget? child) =>
                  _content(context, controller),
            ),
          ),
        ],
      ),
    );
  }

  Widget? _alertBanner(AppController controller) {
    if (_isMuted) return null;
    ActiveAlert? top;
    for (final ActiveAlert alert in controller.snapshot.alerts) {
      final ActiveAlert? best = top;
      if (best == null || alert.level.index > best.level.index) top = alert;
    }
    final ActiveAlert? shown = top;
    if (shown == null || shown.level == AlertLevel.none) return null;
    return AlertBanner(
      alert: shown,
      info: MetricInfo.info(shown.metric, controller.settings),
      onAcknowledge: _mute,
    );
  }

  Widget _content(BuildContext context, AppController controller) {
    final HUDPalette p = HUDThemeScope.of(context);
    final Size screen = MediaQuery.sizeOf(context);
    final double bottom = MediaQuery.paddingOf(context).bottom;
    final bool isLandscape = screen.width > screen.height &&
        screen.height < 480 &&
        !isAccessibilitySize(context);
    final PhoneSensorsController phone = controller.phone;

    if (isLandscape) {
      return Padding(
        padding: EdgeInsets.fromLTRB(24, 8, 24, 8 + bottom),
        child: Row(
          spacing: 12,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              flex: 62,
              child: hudTextCap(
                maxScale: 1.1,
                child: Row(
                  spacing: 12,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(child: _tilt(phone, TiltAxis.roll, 34)),
                    Expanded(child: _tilt(phone, TiltAxis.pitch, 34)),
                  ],
                ),
              ),
            ),
            Expanded(
              flex: 38,
              child: SingleChildScrollView(
                child: Column(
                  spacing: 12,
                  children: <Widget>[
                    _status(p, phone),
                    ..._details(context, p, controller),
                    _levelControl(p, phone),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    final bool stacks = MediaQuery.textScalerOf(context).scale(17) >= 40;
    final double valueSize = screen.width < 360 ? 34 : 48;
    final Widget roll = _tilt(phone, TiltAxis.roll, valueSize);
    final Widget pitch = _tilt(phone, TiltAxis.pitch, valueSize);
    // Without room for a fixed bar, the button scrolls with the rest.
    final bool isPinned = screen.height >= 480;
    return Column(
      children: <Widget>[
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
                16, 12, 16, 12 + (isPinned ? 0 : bottom)),
            child: Column(
              spacing: 12,
              children: <Widget>[
                _status(p, phone),
                if (stacks) ...<Widget>[
                  roll,
                  pitch,
                ] else
                  Row(
                    spacing: 12,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(child: roll),
                      Expanded(child: pitch),
                    ],
                  ),
                ..._details(context, p, controller),
                if (!isPinned) _levelControl(p, phone),
              ],
            ),
          ),
        ),
        if (isPinned)
          hudPinnedBar(
            child: Padding(
              padding: EdgeInsets.only(bottom: bottom),
              child: _levelControl(p, phone),
            ),
          ),
      ],
    );
  }

  Widget _tilt(
      PhoneSensorsController phone, TiltAxis axis, double valueSize) {
    final PhoneReadings r = phone.readings;
    final TiltWarning warning = phone.warning;
    final bool isRoll = axis == TiltAxis.roll;
    return TiltInstrument(
      axis: axis,
      degrees:
          isRoll ? r.attitude?.rollDegrees : r.attitude?.pitchDegrees,
      warnAt: warning.enabled
          ? (isRoll ? warning.roll : warning.pitch)
          : null,
      isWarning: isRoll ? r.rollWarning : r.pitchWarning,
      isStale: r.attitude == null,
      valueSize: valueSize,
    );
  }

  Widget _status(HUDPalette p, PhoneSensorsController phone) {
    final LevelState level = phone.readings.level;
    final bool hasMotion = phone.isMotionAvailable;
    final DateTime? setAt = level.setAt;
    final String title = !hasMotion
        ? 'Motion not available'
        : switch (level.kind) {
            LevelStateKind.notSet => 'Level not set',
            LevelStateKind.set =>
              setAt == null ? 'Level set' : 'Level set ${_when(setAt)}',
            LevelStateKind.capturing => 'Hold still',
            LevelStateKind.phoneMoved => 'Phone moved',
          };
    final String? hint = !hasMotion
        ? null
        : switch (level.kind) {
            LevelStateKind.notSet => 'Park on flat ground and tap Set level.',
            LevelStateKind.phoneMoved =>
              'Park on flat ground and set level again.',
            LevelStateKind.set || LevelStateKind.capturing => null,
          };
    final bool isWarning =
        !hasMotion || level.kind == LevelStateKind.phoneMoved;
    return MergeSemantics(
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: <Widget>[
            Row(
              spacing: 8,
              children: <Widget>[
                if (phone.readings.isSimulated) const HUDTag('DEMO'),
                HUDIcon(
                  isWarning ? HUDIcons.warningFill : HUDIcons.level,
                  size: 16,
                  color: isWarning ? p.warn : p.textSecondary,
                ),
                Expanded(
                  child: Text(
                    title,
                    style: HUDFonts.text(15, FontWeight.w600)
                        .copyWith(color: p.textPrimary),
                  ),
                ),
              ],
            ),
            if (hint != null)
              Text(hint,
                  style: HUDFonts.footnote.copyWith(color: p.textSecondary)),
          ],
        ),
      ),
    );
  }

  /// "14:05", with the day in front when it was not today.
  String _when(DateTime date) {
    final DateTime now =
        (_controller?.services.time.now() ?? date).toLocal();
    final DateTime d = date.toLocal();
    final String time = '${d.hour.toString().padLeft(2, '0')}:'
        '${d.minute.toString().padLeft(2, '0')}';
    if (d.year == now.year && d.month == now.month && d.day == now.day) {
      return time;
    }
    final List<String> parts = hudDate(date).split(' ');
    return '${parts.take(2).join(' ')} $time';
  }

  List<Widget> _details(
      BuildContext context, HUDPalette p, AppController controller) {
    final TextStyle note = HUDFonts.footnote.copyWith(color: p.textSecondary);
    return <Widget>[
      _infoCard(context, p, controller),
      _maxCard(context, p, controller.phone),
      SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: <Widget>[
            Text(
              'Angles are approximate and drift while braking, accelerating or '
              'cornering. Not a rollover warning.',
              style: note,
            ),
            Text(
              'The phone must face straight back. Turned toward the driver, it '
              'mixes roll and pitch.',
              style: note,
            ),
          ],
        ),
      ),
    ];
  }

  static String _whole(double? value) =>
      value == null || !value.isFinite ? '--' : value.toStringAsFixed(0);

  static const Map<String, String> _directions = <String, String>{
    'N': 'north',
    'NE': 'north east',
    'E': 'east',
    'SE': 'south east',
    'S': 'south',
    'SW': 'south west',
    'W': 'west',
    'NW': 'north west',
  };

  Widget _infoCard(
      BuildContext context, HUDPalette p, AppController controller) {
    final PhoneReadings r = controller.phone.readings;
    final HeadingResult? heading = r.heading;
    final Reading speed =
        controller.snapshot.reading(const StandardMetric(MetricID.speed));
    final bool hasSpeed = speed.status == ReadingStatus.fresh ||
        speed.status == ReadingStatus.stale;

    Widget stat(String label, String value, String? unit) => HUDStat(
          label: label,
          value: value,
          unit: unit,
          size: HUDTheme.tileValueSize,
        );

    String headingText = '--';
    String headingSpoken = 'Heading, no data';
    if (heading != null) {
      final int degrees = OffRoadHeading.wholeDegrees(heading.degrees);
      final String name = OffRoadHeading.cardinal(heading.degrees);
      final String source =
          heading.source == HeadingSource.gps ? 'GPS' : 'compass';
      headingText = '$degrees° $name';
      headingSpoken = 'Heading, $degrees degrees, '
          '${_directions[name] ?? name}, from $source'
          '${heading.isInaccurate ? ', inaccurate' : ''}';
    }

    final List<Widget> cells = <Widget>[
      Semantics(
        container: true,
        label: headingSpoken,
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: <Widget>[
            stat('Heading', headingText, null),
            if (heading != null)
              if (heading.isInaccurate)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: <Widget>[
                    HUDIcon(HUDIcons.warningFill, size: 13, color: p.warn),
                    const Flexible(
                      child: HUDTag('Inaccurate', kind: HUDTagKind.warn),
                    ),
                  ],
                )
              else
                HUDTag(
                    heading.source == HeadingSource.gps ? 'GPS' : 'Compass'),
          ],
        ),
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: <Widget>[
          stat('Altitude', _whole(r.altitudeMeters), 'm'),
          if (r.altitudeMeters != null) const HUDTag('approx.'),
        ],
      ),
      stat('GPS speed', _whole(r.gpsSpeedKmh), 'km/h'),
      if (hasSpeed)
        stat(
          'Vehicle speed',
          speed.status == ReadingStatus.fresh ? _whole(speed.value) : '--',
          'km/h',
        ),
    ];

    return hudCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: <Widget>[
          _grid(cells, HUDTheme.columns(context, 2)),
          if (heading != null && heading.isInaccurate)
            Text(
              'Magnets and metal in the car affect the compass.',
              style: HUDFonts.footnote.copyWith(color: p.textSecondary),
            ),
          if (controller.phone.isLocationDenied) ...<Widget>[
            const HUDNote(
              'Location is off for this app, so heading, altitude and GPS '
              'speed are not available.',
              symbol: HUDIcons.locationSlashFill,
            ),
            HUDSecondaryButton(
              onPressed: () => unawaited(Future<void>.sync(
                  () => controller.services.system.openAppSettings())),
              child: const Text('Open Settings'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _maxCard(
      BuildContext context, HUDPalette p, PhoneSensorsController phone) {
    final TiltMax max = phone.readings.max;
    final bool isUndo = _undo != null;
    Widget stat(String label, double value) => HUDStat(
          label: label,
          value: phone.isMotionAvailable && value.isFinite
              ? '${value.round()}°'
              : '--',
          isReference: true,
        );
    return hudCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Expanded(child: HUDSectionHeader('Max tilt')),
              Semantics(
                button: true,
                label: isUndo ? 'Undo reset of max tilt' : 'Reset max tilt',
                excludeSemantics: true,
                onTap: () => _resetMax(phone),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _resetMax(phone),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                        minWidth: HUDTheme.minTouch,
                        minHeight: HUDTheme.minTouch),
                    child: Align(
                      widthFactor: 1,
                      heightFactor: 1,
                      alignment: Alignment.centerRight,
                      child: Text(
                        isUndo ? 'Undo' : 'Reset',
                        style: HUDFonts.text(15, FontWeight.w600)
                            .copyWith(color: p.accent),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          _grid(
            <Widget>[
              stat('Left', max.left),
              stat('Right', max.right),
              stat('Up', max.up),
              stat('Down', max.down),
            ],
            isAccessibilitySize(context) ? 2 : 4,
          ),
        ],
      ),
    );
  }

  static Widget _grid(List<Widget> cells, int columns) => Column(
        spacing: 12,
        children: <Widget>[
          for (int row = 0; row < cells.length; row += columns)
            Row(
              spacing: 12,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (int i = row; i < row + columns; i++)
                  Expanded(
                    child:
                        i < cells.length ? cells[i] : const SizedBox.shrink(),
                  ),
              ],
            ),
        ],
      );

  Widget _levelControl(HUDPalette p, PhoneSensorsController phone) {
    final LevelResult? note = _note;
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: <Widget>[
        if (note != null)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 8,
            children: <Widget>[
              HUDIcon(
                note == LevelResult.saved
                    ? HUDIcons.checkmarkCircleFill
                    : HUDIcons.warningFill,
                size: 16,
                color: note == LevelResult.saved ? p.accent : p.warn,
              ),
              Flexible(
                child: Text(
                  _noteText(note),
                  textAlign: TextAlign.center,
                  style: HUDFonts.text(15, FontWeight.w600)
                      .copyWith(color: p.textPrimary),
                ),
              ),
            ],
          ),
        HUDPrimaryButton(
          onPressed: _isSetting || !phone.isMotionAvailable
              ? null
              : () => unawaited(_setLevel()),
          child: Text(_isSetting ? 'Hold still' : 'Set level'),
        ),
      ],
    );
  }
}
