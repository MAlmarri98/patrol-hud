import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../../../app/app_scope.dart';
import '../../../core/interfaces.dart';
import '../../../core/vehicle/landscape_fit.dart';
import '../../../core/vehicle/reading_formatter.dart';
import '../../../core/vehicle/widget_catalogue.dart';
import '../../components/hud_confirm.dart';
import '../../components/hud_list.dart';
import '../../components/hud_page.dart';
import '../../kit/hud_fonts.dart';
import '../../kit/hud_icons.dart';
import '../../kit/hud_theme.dart';
import '../../kit/material.dart';
import '../../offroad/off_road_view.dart';
import '../gauge_motion.dart';
import '../speed_readout_driver.dart';
import 'widget_card.dart';
import 'widget_card_fit.dart';
import 'widget_data_picker.dart';
import 'widget_edit_bar.dart';
import 'widget_grid.dart';
import 'widget_source_info.dart';

/// Sideways layout of the page (DESIGN 16.8).
class WidgetPageLandscape {
  const WidgetPageLandscape(
      {required this.fit, required this.speedDriver, this.message});

  final LandscapeFit fit;
  final SpeedReadoutDriver speedDriver;

  /// Shown at full width between the speed and the grid.
  final Widget? message;
}

/// The second dashboard page: widget grid, edit mode, add flow and Undo
/// (DESIGN 14.2-14.7).
class WidgetPageView extends StatefulWidget {
  const WidgetPageView({
    super.key,
    required this.isEditing,
    required this.onEditingChanged,
    required this.isActive,
    required this.isSettled,
    required this.height,
    required this.margin,
    required this.onSelect,
    required this.onMainPage,
    required this.onRemovePage,
    this.onOffRoadClosed,
    this.landscape,
  });

  final bool isEditing;
  final ValueChanged<bool> onEditingChanged;

  /// Visible, also while pages move. Hidden pages keep their last content.
  final bool isActive;

  /// The settled page on screen: only then do phone sensors run.
  final bool isSettled;

  /// Height of the whole dashboard.
  final double height;
  final double margin;
  final ValueChanged<MetricKey> onSelect;
  final VoidCallback onMainPage;
  final VoidCallback onRemovePage;
  final VoidCallback? onOffRoadClosed;

  /// Null = upright.
  final WidgetPageLandscape? landscape;

  @override
  State<WidgetPageView> createState() => _WidgetPageViewState();
}

class _WidgetPageViewState extends State<WidgetPageView> {
  ({String text, List<DashboardWidget> widgets})? _undo;
  Timer? _undoTimer;
  bool _showsOffRoad = false;
  PhoneSensorsController? _phone;
  Set<PhoneSensorNeed> _runningNeeds = const {};

  List<DashboardWidget> get _widgets =>
      AppScope.read(context).extraPage?.widgets ?? const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _phone = AppScope.of(context).phone;
  }

  @override
  void didUpdateWidget(WidgetPageView old) {
    super.didUpdateWidget(old);
    if (old.isEditing && !widget.isEditing) {
      _clearUndo();
      final app = AppScope.read(context);
      // The model tells its listeners, which must not happen during a build.
      WidgetsBinding.instance
          .addPostFrameCallback((_) => app.endEditingExtraPage());
    }
  }

  @override
  void dispose() {
    _undoTimer?.cancel();
    final phone = _phone;
    if (phone != null && _runningNeeds.isNotEmpty) {
      // Listeners may not be told while the tree is being taken down.
      scheduleMicrotask(() => phone.stop(PhoneSensorConsumer.widgets));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final widgets = app.extraPage?.widgets ?? const <DashboardWidget>[];
    final needs = widget.isSettled && !_showsOffRoad
        ? _phoneNeeds(widgets)
        : const <PhoneSensorNeed>{};
    _schedulePhoneSensors(needs);
    final landscape = widget.landscape;
    final undo = _undo;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'My page',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Outside the scroll view, so cards never pass under the speed or
          // the corner controls.
          if (landscape != null) _landscapeHeader(app, widgets, landscape),
          Expanded(child: _grid(widgets, landscape?.fit)),
          if (undo != null)
            WidgetUndoBar(
              text: undo.text,
              onUndo: () {
                _editPage((page) => page.copyWith(widgets: undo.widgets));
                setState(_clearUndo);
                if (!widget.isEditing) app.endEditingExtraPage();
              },
            ),
          if (widget.isEditing && landscape == null)
            _editBar(app, widgets, compact: false),
        ],
      ),
    );
  }

  Widget _grid(List<DashboardWidget> widgets, LandscapeFit? fit) {
    final int columns;
    if (isAccessibilitySize(context)) {
      columns = 1;
    } else {
      columns = fit?.pageTwoColumns ?? 2;
    }
    final scroll = SingleChildScrollView(
      clipBehavior: fit == null ? Clip.hardEdge : Clip.none,
      padding: EdgeInsets.only(
        left: fit?.leadingMargin ?? widget.margin,
        right: fit?.trailingMargin ?? widget.margin,
        top: fit == null ? 4 : 0,
        bottom: fit?.bottomMargin ?? 16,
      ),
      child: _HoldBackground(
        onHold: _beginEditing,
        child: ConstrainedBox(
          constraints: BoxConstraints(
              minHeight: widget.height * (fit == null ? 0.7 : 0.5)),
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: 1,
            child: widgets.isEmpty
                ? WidgetEmptyState(onStarterSet: _useStarterSet, onAdd: _add)
                : WidgetGrid(
                    widgets: widgets,
                    columns: columns,
                    isActive: widget.isActive,
                    isEditing: widget.isEditing,
                    actions: _actions,
                    onReorder: (order) =>
                        _change((page) => page.copyWith(widgets: order)),
                    fit: fit == null ? null : WidgetCardFit(fit),
                  ),
          ),
        ),
      ),
    );
    return fit == null
        ? scroll
        : ClipRect(clipper: const _TopClipper(), child: scroll);
  }

  /// Live speed between the corner controls, or the edit buttons in place of
  /// it and the leading corner.
  Widget _landscapeHeader(AppController app, List<DashboardWidget> widgets,
      WidgetPageLandscape landscape) {
    final fit = landscape.fit;
    final message = landscape.message;
    return Padding(
      padding: EdgeInsets.only(
          left: fit.leadingMargin,
          right: fit.trailingMargin,
          top: fit.topMargin),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: LandscapeFit.cornerHeight,
            child: widget.isEditing
                ? Padding(
                    padding:
                        EdgeInsets.only(right: fit.corner + LandscapeFit.gap),
                    child: _editBar(app, widgets, compact: true),
                  )
                : Padding(
                    padding: EdgeInsets.symmetric(horizontal: fit.corner),
                    child: widget.isActive
                        ? WidgetPageSpeed(speedDriver: landscape.speedDriver)
                        : const SizedBox.shrink(),
                  ),
          ),
          const SizedBox(
              height: LandscapeFit.pageTwoTop - LandscapeFit.cornerHeight),
          if (message != null)
            Padding(
              padding: const EdgeInsets.only(bottom: LandscapeFit.gap),
              child: message,
            ),
        ],
      ),
    );
  }

  Widget _editBar(AppController app, List<DashboardWidget> widgets,
      {required bool compact}) {
    final seconds = app.widgetRoundSeconds;
    return WidgetEditBar(
      count: widgets.length,
      roundSeconds: seconds != null && seconds > 1 ? seconds : null,
      onAdd: _add,
      onDone: () => widget.onEditingChanged(false),
      onStarterSet: _useStarterSet,
      onMainPage: widget.onMainPage,
      onOffRoad: () => unawaited(_openOffRoad()),
      onRemovePage: () => unawaited(_askRemovePage()),
      compact: compact,
    );
  }

  // Editing

  WidgetCardActions _actions(DashboardWidget item) => WidgetCardActions(
        select: widget.onSelect,
        beginEditing: _beginEditing,
        edit: () => _edit(item, startsWithData: false),
        changeData: () => _edit(item, startsWithData: true),
        remove: () => _remove(item),
        toggleSize: () => _change((page) => page.copyWith(widgets: [
              for (final other in page.widgets)
                other.id == item.id
                    ? other.copyWith(
                        size: other.size == WidgetSize.full
                            ? WidgetSize.half
                            : WidgetSize.full)
                    : other,
            ])),
        move: (step) => _change((page) {
          final i = page.widgets.indexWhere((other) => other.id == item.id);
          final j = i + step;
          if (i < 0 || j < 0 || j >= page.widgets.length) return page;
          final order = [...page.widgets];
          order[i] = page.widgets[j];
          order[j] = page.widgets[i];
          return page.copyWith(widgets: order);
        }),
      );

  void _add() =>
      unawaited(hudSheet(context, WidgetEditorSheet.add(onSave: _save)));

  void _edit(DashboardWidget item, {required bool startsWithData}) =>
      unawaited(hudSheet(
          context,
          WidgetEditorSheet.edit(item,
              startsWithData: startsWithData, onSave: _save)));

  void _beginEditing() {
    if (widget.isEditing) return;
    unawaited(HapticFeedback.lightImpact());
    widget.onEditingChanged(true);
  }

  void _editPage(DashboardPage Function(DashboardPage page) edit) =>
      AppScope.read(context).editExtraPage(edit);

  /// Any new change ends the previous Undo.
  void _change(DashboardPage Function(DashboardPage page) edit) {
    if (!mounted) return;
    setState(_clearUndo);
    _editPage(edit);
    if (!widget.isEditing) AppScope.read(context).endEditingExtraPage();
  }

  void _save(DashboardWidget saved) => _change((page) {
        final known = page.widgets.any((other) => other.id == saved.id);
        return page.copyWith(widgets: [
          for (final other in page.widgets)
            other.id == saved.id ? saved : other,
          if (!known) saved,
        ]);
      });

  void _remove(DashboardWidget item) {
    final before = _widgets;
    final name =
        SourceInfo.of(item.source, AppScope.read(context).settings).label;
    _editPage((page) => page.copyWith(widgets: [
          for (final other in page.widgets)
            if (other.id != item.id) other,
        ]));
    _offerUndo('$name removed', before);
  }

  void _useStarterSet() {
    if (_widgets.isEmpty) {
      _applyStarterSet();
    } else {
      unawaited(_askStarterSet());
    }
  }

  Future<void> _askStarterSet() async {
    final yes = await hudConfirm(context,
        title: 'Use starter set?',
        action: 'Replace widgets',
        message: 'It replaces the widgets on this page.');
    if (yes && mounted) _applyStarterSet();
  }

  void _applyStarterSet() {
    final app = AppScope.read(context);
    final before = _widgets;
    final set = WidgetCatalogue.starterSet(
        isAvailable: (source) =>
            app.availability(source) != SourceAvailability.unavailable);
    _editPage((page) => page.copyWith(widgets: set));
    if (before.isEmpty) {
      setState(_clearUndo);
    } else {
      _offerUndo('Starter set added', before);
    }
  }

  Future<void> _askRemovePage() async {
    final count = _widgets.length;
    final yes = await hudConfirm(context,
        title: 'Remove My page?',
        action: 'Remove page',
        message: 'Its $count ${count == 1 ? 'widget' : 'widgets'} will be '
            'deleted. Main page stays.');
    if (!yes || !mounted) return;
    setState(_clearUndo);
    widget.onRemovePage();
  }

  Future<void> _openOffRoad() async {
    setState(() => _showsOffRoad = true);
    await Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
            fullscreenDialog: true, builder: (_) => const OffRoadView()));
    if (!mounted) return;
    setState(() => _showsOffRoad = false);
    widget.onOffRoadClosed?.call();
  }

  void _offerUndo(String text, List<DashboardWidget> widgets) {
    _undoTimer?.cancel();
    setState(() => _undo = (text: text, widgets: widgets));
    unawaited(SemanticsService.sendAnnouncement(
        View.of(context), text, TextDirection.ltr));
    if (widget.isEditing) return;
    // Outside edit mode (TalkBack actions) there is no Done, so Undo ends by
    // itself.
    _undoTimer = Timer(const Duration(seconds: 15), () {
      if (!mounted || widget.isEditing) return;
      setState(_clearUndo);
      AppScope.read(context).endEditingExtraPage();
    });
  }

  void _clearUndo() {
    _undoTimer?.cancel();
    _undoTimer = null;
    _undo = null;
  }

  // Phone sensors

  static Set<PhoneSensorNeed> _phoneNeeds(List<DashboardWidget> widgets) {
    final needs = <PhoneSensorNeed>{};
    for (final item in widgets) {
      final source = item.source;
      if (source is! PhoneSource) continue;
      switch (source.value) {
        case PhoneValue.speed:
        case PhoneValue.altitude:
          needs.add(PhoneSensorNeed.location);
        case PhoneValue.heading:
          needs.addAll([PhoneSensorNeed.compass, PhoneSensorNeed.location]);
        case PhoneValue.roll:
        case PhoneValue.pitch:
          needs.add(PhoneSensorNeed.motion);
      }
    }
    return needs;
  }

  void _schedulePhoneSensors(Set<PhoneSensorNeed> needs) {
    if (setEquals(needs, _runningNeeds)) return;
    _runningNeeds = needs;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(needs, _runningNeeds)) return;
      final phone = _phone;
      if (phone == null) return;
      if (needs.isEmpty) {
        phone.stop(PhoneSensorConsumer.widgets);
      } else {
        phone.start(PhoneSensorConsumer.widgets, needs);
      }
    });
  }
}

/// Holding the space between cards starts editing.
class _HoldBackground extends StatelessWidget {
  const _HoldBackground({required this.onHold, required this.child});

  final VoidCallback onHold;
  final Widget child;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        gestures: {
          LongPressGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
            () => LongPressGestureRecognizer(
                duration: const Duration(milliseconds: 600)),
            (recognizer) => recognizer.onLongPress = onHold,
          ),
        },
        child: child,
      );
}

typedef _SpeedFrame = ({String text, Color color});

/// Speed of the sideways page: same digits, colour and over-limit rule as the
/// dial. Built only while the page is visible.
class WidgetPageSpeed extends StatefulWidget {
  const WidgetPageSpeed({super.key, required this.speedDriver});

  final SpeedReadoutDriver speedDriver;

  @override
  State<WidgetPageSpeed> createState() => _WidgetPageSpeedState();
}

class _WidgetPageSpeedState extends GaugeTickerState<WidgetPageSpeed> {
  static const MetricKey _speedKey = StandardMetric(MetricID.speed);

  final ValueNotifier<_SpeedFrame> _frame = ValueNotifier<_SpeedFrame>((
    text: ReadingFormatter.placeholder,
    color: HUDPalette.standard.stale,
  ));
  HUDPalette _palette = HUDPalette.standard;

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
    final app = AppScope.read(context);
    final speed = snapshot.reading(_speedKey);
    _frame.value = (
      text: widget.speedDriver.text(speed,
          snapshot: snapshot, gps: app.speedLimit.gpsFix, now: now),
      color: widget.speedDriver.color(speed,
          isOver: app.speedLimit.isOver, now: now, palette: _palette),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = HUDThemeScope.of(context);
    final speed = app.snapshot.reading(_speedKey);
    final over = app.speedLimit.isOver ? ', over the limit' : '';
    final warning = HUDIcon(HUDIcons.warningFill, size: 14, color: p.crit);
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: 'Speed',
      value: '${ReadingFormatter.string(speed, decimals: 0)} km/h$over',
      child: ValueListenableBuilder<_SpeedFrame>(
        valueListenable: _frame,
        builder: (context, frame, _) => FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Both sides are always laid out, so the digits stay centred and
              // going over moves nothing.
              Opacity(opacity: 0, child: warning),
              const SizedBox(width: 6),
              Text.rich(
                TextSpan(children: [
                  TextSpan(
                      text: frame.text,
                      style: HUDTheme.numeral(size: 40)
                          .copyWith(color: frame.color)),
                  TextSpan(
                      text: ' km/h',
                      style: HUDFonts.text(15, FontWeight.w500)
                          .copyWith(color: p.textSecondary)),
                ]),
                maxLines: 1,
                softWrap: false,
                textScaler: TextScaler.noScaling,
              ),
              const SizedBox(width: 6),
              Opacity(opacity: frame.color == p.crit ? 1 : 0, child: warning),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cuts scrolled cards below the page header and nowhere else.
class _TopClipper extends CustomClipper<Rect> {
  const _TopClipper();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-500, 0, size.width + 500, size.height + 500);

  @override
  bool shouldReclip(_TopClipper oldClipper) => false;
}
