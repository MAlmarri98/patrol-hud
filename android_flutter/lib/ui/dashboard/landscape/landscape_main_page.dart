import 'dart:async';

import 'package:flutter/semantics.dart' show OrdinalSortKey;

import '../../../core/interfaces.dart';
import '../../../core/vehicle/landscape_fit.dart';
import '../../components/hud_list.dart';
import '../../kit/hud_theme.dart';
import '../../kit/material.dart';
import 'compact_gauge.dart';
import 'landscape_message_slot.dart';

/// Page 1 sideways: the rpm arc in the middle, a side gauge and up to three tiles on each side.
class LandscapeMainPage extends StatelessWidget {
  const LandscapeMainPage({
    super.key,
    required this.fit,
    required this.layout,
    required this.message,
    required this.onMute,
    required this.onSelect,
    required this.onLongPress,
    required this.hero,
  });

  final LandscapeFit fit;

  /// The strip holds only the tiles to show.
  final GaugeLayout layout;
  final LandscapeMessage? message;
  final ValueChanged<ActiveAlert> onMute;
  final ValueChanged<MetricKey> onSelect;
  final VoidCallback onLongPress;
  final Widget hero;

  @override
  Widget build(BuildContext context) {
    final tiles = fit.tiles(layout.strip);
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.only(
          top: fit.topMargin,
          left: fit.leadingMargin,
          right: fit.trailingMargin,
        ),
        child: SizedBox(
          width: fit.usableWidth,
          height: fit.usableHeight,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Semantics(
                sortKey: const OrdinalSortKey(1),
                child: _column(
                  metric: layout.left,
                  gauge: fit.leadingGauge(hasMessage: message != null),
                  tiles: tiles.leading,
                  column: fit.leading,
                  message: message,
                ),
              ),
              const SizedBox(width: LandscapeFit.heroGap),
              Semantics(
                sortKey: const OrdinalSortKey(0),
                child: SizedBox(
                  width: fit.hero,
                  height: fit.usableHeight,
                  child: Center(
                    child: SizedBox.square(dimension: fit.hero, child: hero),
                  ),
                ),
              ),
              const SizedBox(width: LandscapeFit.heroGap),
              Semantics(
                sortKey: const OrdinalSortKey(2),
                child: _column(
                  metric: layout.right,
                  gauge: LandscapeGauge(
                      height: fit.trailingGaugeHeight, showsArc: true),
                  tiles: tiles.trailing,
                  column: fit.trailing,
                  message: null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _column({
    required MetricKey metric,
    required LandscapeGauge gauge,
    required List<MetricKey> tiles,
    required LandscapeColumn column,
    required LandscapeMessage? message,
  }) =>
      Padding(
        padding: const EdgeInsets.only(
            top: LandscapeFit.cornerHeight + LandscapeFit.gap),
        child: SizedBox(
          width: fit.column,
          height: fit.usableHeight - LandscapeFit.cornerHeight - LandscapeFit.gap,
          child: hudTextCap(
            maxScale: 1.24,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CompactGauge(
                  key: ValueKey('side-$metric'),
                  metric: metric,
                  fit: fit,
                  height: gauge.height,
                  showsArc: gauge.showsArc,
                  sweepDelay: 0.15,
                  onSelect: onSelect,
                  onLongPress: onLongPress,
                ),
                if (message != null) ...[
                  const SizedBox(height: LandscapeFit.gap),
                  _FadeIn(
                    key: ValueKey(message.id),
                    child: SizedBox(
                      height: LandscapeFit.messageHeight,
                      child: LandscapeMessageSlot(
                        message: message,
                        onMute: onMute,
                        compact: true,
                      ),
                    ),
                  ),
                ],
                if (tiles.isNotEmpty) ...[
                  const SizedBox(height: LandscapeFit.gap),
                  if (column.scrolls())
                    Expanded(child: _ScrollingTiles(child: _tiles(tiles, column)))
                  else
                    _tiles(tiles, column),
                ],
              ],
            ),
          ),
        ),
      );

  Widget _tiles(List<MetricKey> tiles, LandscapeColumn column) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, metric) in tiles.indexed) ...[
            if (index > 0) const SizedBox(height: LandscapeFit.gap),
            CompactGauge(
              key: ValueKey('tile-$metric'),
              metric: metric,
              fit: fit,
              height: column.tileHeight,
              showsArc: false,
              sweepDelay: 0.3,
              onSelect: onSelect,
              onLongPress: onLongPress,
            ),
          ],
        ],
      );
}

/// Fades a new message in; the gauge above gives up its height at once.
class _FadeIn extends StatelessWidget {
  const _FadeIn({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: 1),
        duration: HUDMotion.banner.duration(context),
        curve: HUDMotion.banner.curve,
        builder: (context, value, child) => Opacity(
          opacity: value.clamp(0.0, 1.0),
          child: child,
        ),
        child: child,
      );
}

/// Tiles that do not fit, with a fade at the bottom while there are more.
class _ScrollingTiles extends StatefulWidget {
  const _ScrollingTiles({required this.child});

  final Widget child;

  @override
  State<_ScrollingTiles> createState() => _ScrollingTilesState();
}

class _ScrollingTilesState extends State<_ScrollingTiles> {
  bool _hasMore = true;

  void _update(ScrollMetrics metrics) {
    final hasMore = metrics.extentAfter > 1;
    if (hasMore == _hasMore) return;
    scheduleMicrotask(() {
      if (mounted) setState(() => _hasMore = hasMore);
    });
  }

  @override
  Widget build(BuildContext context) {
    final bg = HUDThemeScope.of(context).bg;
    return Stack(
      fit: StackFit.expand,
      children: [
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (note) {
            _update(note.metrics);
            return false;
          },
          child: NotificationListener<ScrollUpdateNotification>(
            onNotification: (note) {
              _update(note.metrics);
              return false;
            },
            child: ScrollConfiguration(
              behavior:
                  ScrollConfiguration.of(context).copyWith(scrollbars: false),
              child: SingleChildScrollView(child: widget.child),
            ),
          ),
        ),
        if (_hasMore)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 16,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [bg.withValues(alpha: 0), bg],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
