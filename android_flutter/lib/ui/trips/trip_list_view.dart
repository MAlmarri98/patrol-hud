// Trip history with totals, fuel used and average per trip, and swipe to delete.
import 'dart:async';

import '../../app/app_scope.dart';
import '../../core/interfaces.dart';
import '../../core/vehicle/reading_formatter.dart';
import '../acceleration/acceleration_test_view.dart';
import '../components/hud_list.dart';
import '../components/hud_page.dart';
import '../kit/hud_components.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import '../offroad/off_road_view.dart';
import 'delete_row.dart';
import 'trip_detail_view.dart';
import 'trip_format.dart';

class TripListView extends StatefulWidget {
  const TripListView({super.key});

  @override
  State<TripListView> createState() => _TripListViewState();
}

class _TripListViewState extends State<TripListView> {
  List<TripSummaryRef> _refs = const <TripSummaryRef>[];
  String? _error;
  bool _isEditing = false;
  bool _wasActive = false;
  int _loadCount = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool active = HUDTabScope.isActiveOf(context);
    if (active && !_wasActive) unawaited(_reload());
    _wasActive = active;
  }

  Future<void> _reload() async {
    final int turn = ++_loadCount;
    try {
      final List<TripSummaryRef> found =
          List<TripSummaryRef>.of(await AppScope.read(context).trips.list())
            ..sort((TripSummaryRef a, TripSummaryRef b) =>
                b.start.compareTo(a.start));
      if (!mounted || turn != _loadCount) return;
      setState(() {
        _refs = found;
        _error = null;
        if (found.isEmpty) _isEditing = false;
      });
    } on Object catch (error) {
      if (!mounted || turn != _loadCount) return;
      setState(() {
        _refs = const <TripSummaryRef>[];
        _isEditing = false;
        _error = 'Could not read trips: ${errorText(error)}';
      });
    }
  }

  Future<void> _delete(String id) async {
    // A list still being read holds the deleted trip: drop it.
    _loadCount++;
    setState(() {
      _refs = _refs.where((TripSummaryRef r) => r.id != id).toList();
    });
    try {
      await AppScope.read(context).trips.delete(id);
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('Could not delete: ${errorText(error)}')));
    }
    if (mounted) await _reload();
  }

  Future<void> _open(Widget page) async {
    await hudPush(context, page);
    if (mounted) await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    final bool fitsBothTitles = MediaQuery.sizeOf(context).width >= 430 &&
        MediaQuery.textScalerOf(context).scale(100) <= 100;
    return HUDNavPage(
      title: 'Trips',
      large: true,
      trailing: Row(
        children: <Widget>[
          const SizedBox(width: 16),
          Flexible(
            child: _ToolbarLink(
              title: 'Acceleration test',
              symbol: HUDIcons.stopwatch,
              onTap: () => unawaited(_open(const AccelerationTestView())),
            ),
          ),
          const SizedBox(width: 16),
          _ToolbarLink(
            title: 'Off-road',
            symbol: HUDIcons.mountainFill,
            isIconOnly: !fitsBothTitles,
            onTap: () => unawaited(_open(const OffRoadView())),
          ),
          const Spacer(),
          if (_refs.isNotEmpty)
            HUDBarButton(
              _isEditing ? 'Done' : 'Edit',
              onPressed: () => setState(() => _isEditing = !_isEditing),
            ),
        ],
      ),
      body: _refs.isEmpty
          ? _emptyState(p)
          : RefreshIndicator(
              color: p.accent,
              backgroundColor: p.surfaceHi,
              onRefresh: _reload,
              child: hudList(
                children: <Widget>[
                  _largeTitle(p),
                  _totals(context),
                  const SizedBox(height: HUDTheme.sectionGap),
                  HUDListSection(
                    children: <Widget>[
                      for (final TripSummaryRef ref in _refs)
                        HUDDeleteRow(
                          key: ValueKey<String>(ref.id),
                          id: ref.id,
                          isEditing: _isEditing,
                          onDelete: () => unawaited(_delete(ref.id)),
                          child: HUDNavRow(
                            onTap: () =>
                                unawaited(_open(TripDetailView(ref: ref))),
                            child: _TripRow(ref: ref),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
    );
  }

  Widget _largeTitle(HUDPalette p) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Semantics(
          header: true,
          child: Text('Trips',
              style: HUDFonts.largeTitle.copyWith(color: p.textPrimary)),
        ),
      );

  Widget _emptyState(HUDPalette p) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: _largeTitle(p),
          ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(HUDTheme.sectionGap),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 20,
                  children: <Widget>[
                    ExcludeSemantics(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 240),
                        child:
                            const AspectRatio(aspectRatio: 3, child: HUDRidge()),
                      ),
                    ),
                    Text(
                      _error ?? 'No trips yet. Start driving or run Demo.',
                      textAlign: TextAlign.center,
                      style:
                          HUDFonts.bodyText.copyWith(color: p.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );

  Widget _totals(BuildContext context) {
    double km = 0;
    Duration time = Duration.zero;
    for (final TripSummaryRef r in _refs) {
      km += r.summary.distanceKm ?? 0;
      time += r.summary.duration;
    }
    final List<Widget> stats = <Widget>[
      HUDStat(label: 'Trips', value: '${_refs.length}'),
      HUDStat(label: 'Distance', value: km.toStringAsFixed(1), unit: 'km'),
      HUDStat(label: 'Time', value: tripDurationText(time)),
    ];
    return MergeSemantics(
      child: hudCard(
        child: isAccessibilitySize(context)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: stats,
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: <Widget>[
                  for (final Widget s in stats) Expanded(child: s),
                ],
              ),
      ),
    );
  }
}

class _ToolbarLink extends StatelessWidget {
  const _ToolbarLink({
    required this.title,
    required this.symbol,
    this.isIconOnly = false,
    required this.onTap,
  });

  final String title;
  final HUDIcons symbol;
  final bool isIconOnly;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    return Semantics(
      button: true,
      label: title,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  HUDIcon(symbol, size: 20, color: p.accent),
                  if (!isIconOnly) ...<Widget>[
                    const SizedBox(width: 6),
                    hudTextCap(
                      maxScale: 1.2,
                      child: Text(title,
                          maxLines: 1,
                          style: HUDFonts.bodyText.copyWith(color: p.accent)),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TripRow extends StatelessWidget {
  const _TripRow({required this.ref});

  final TripSummaryRef ref;

  static String _text(double? value, String unit) =>
      value == null || !value.isFinite
          ? ReadingFormatter.placeholder
          : '${value.toStringAsFixed(1)} $unit';

  static String _spoken(double? value, String unit) =>
      value == null || !value.isFinite
          ? 'no data'
          : '${value.toStringAsFixed(1)} $unit';

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    final TripSummary s = ref.summary;
    final bool isLarge = isAccessibilitySize(context);
    final TextStyle sub = HUDFonts.subheadline.copyWith(
        fontFeatures: const <FontFeature>[FontFeature.tabularFigures()]);
    final Widget left = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: <Widget>[
        Text(hudDateTime(ref.start),
            style: HUDFonts.headline.copyWith(color: p.textPrimary)),
        Text(
          '${tripDurationText(s.duration)} \u00B7 ${_text(s.distanceKm, 'km')}',
          style: sub.copyWith(color: p.textSecondary),
        ),
      ],
    );
    final Widget right = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          isLarge ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      spacing: 4,
      children: <Widget>[
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: <Widget>[
              const HUDTag('approx.', kind: HUDTagKind.reference),
              Text(
                'Fuel ${_text(s.fuelLiters, 'L')}',
                semanticsLabel: 'Fuel used ${_spoken(s.fuelLiters, 'liters')}',
                style: sub.copyWith(color: p.textPrimary),
              ),
            ],
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            'Avg ${_text(s.avgLitersPer100, 'L/100 km')}',
            semanticsLabel:
                'Average ${_spoken(s.avgLitersPer100, 'liters per 100 kilometers')}',
            style: sub.copyWith(color: p.textSecondary),
          ),
        ),
      ],
    );
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: isLarge
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: <Widget>[left, right],
              )
            : Row(
                spacing: 12,
                children: <Widget>[
                  Expanded(child: left),
                  Flexible(child: right),
                ],
              ),
      ),
    );
  }
}
