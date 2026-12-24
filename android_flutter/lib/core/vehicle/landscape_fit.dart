// landscape_fit.dart. Port of LandscapeFit.swift: sizes of the sideways Dashboard. Pure arithmetic, no UI.

import 'dart:math' as math;

import 'package:app/core/interfaces.dart';

/// One side column of tiles.
class LandscapeColumn extends Value {
  const LandscapeColumn({required this.tileCount, required this.tileHeight, required this.tileArea});

  final int tileCount;

  /// 0 without tiles.
  final double tileHeight;

  /// Visible height below the gauge. A message never takes any of it.
  final double tileArea;

  /// False = the tiles are shown in full, without a scroll view.
  bool scrolls() {
    if (tileCount <= 0) return false;
    return tileCount * tileHeight + LandscapeFit.gap * (tileCount - 1) > tileArea;
  }

  @override
  List<Object?> get props => <Object?>[tileCount, tileHeight, tileArea];
}

/// The leading side gauge. It gives up height to a message, so the tiles below never move.
class LandscapeGauge extends Value {
  const LandscapeGauge({required this.height, required this.showsArc});

  final double height;

  /// False = too low for the arc: drawn like a tile (label, value, scale).
  final bool showsArc;

  @override
  List<Object?> get props => <Object?>[height, showsArc];
}

class TrailingCorner extends Value {
  const TrailingCorner({required this.stopHasText, required this.showsCustomise});

  final bool stopHasText;
  final bool showsCustomise;

  @override
  List<Object?> get props => <Object?>[stopHasText, showsCustomise];
}

class LandscapeFit extends Value {
  const LandscapeFit._({
    required this.leadingMargin,
    required this.trailingMargin,
    required this.topMargin,
    required this.bottomMargin,
    required this.usableWidth,
    required this.usableHeight,
    required this.hero,
    required this.column,
    required this.corner,
    required this.gaugeArc,
    required this.leadingGaugeHeight,
    required this.trailingGaugeHeight,
    required this.leading,
    required this.trailing,
    required this.speedSize,
    required this.speedUnitSize,
    required this.rpmSize,
    required this.numeralSize,
    required this.sideValueSize,
    required this.sideUnitSize,
    required this.sideLabelSize,
    required this.tileValueSize,
    required this.tileUnitSize,
    required this.tileLabelSize,
    required this.tileIsOneRow,
    required this.pageTwoColumns,
    required this.pageTwoCardWidth,
    required this.pageTwoCardHeight,
    required this.pageTwoValueSize,
  });

  /// - [safeWidth]: width without the insets; the insets only choose the margins.
  /// - [largeText]: accessibility text sizes.
  factory LandscapeFit({
    required double safeWidth,
    required double safeHeight,
    required double leadingInset,
    required double trailingInset,
    required double bottomInset,
    required int tileCount,
    bool largeText = false,
  }) {
    final double leadingMargin = leadingInset >= 16 ? 4.0 : 8.0;
    final double trailingMargin = trailingInset >= 16 ? 4.0 : 8.0;
    const double topMargin = 4.0;
    final double bottomMargin = bottomInset >= 16 ? 0.0 : 4.0;
    final double w = safeWidth.isFinite ? math.max(0.0, safeWidth - leadingMargin - trailingMargin) : 0.0;
    final double h = safeHeight.isFinite ? math.max(0.0, safeHeight - topMargin - bottomMargin) : 0.0;

    final double d = _whole(math.min(h, w - 2 * heroGap - 2 * _minimumColumn));
    final double c = _whole((w - 2 * heroGap - d) / 2);
    // The dial curves away from the corner: extra width is where its edge is 44 pt below its top.
    final double radius = d / 2;
    final double below = math.max(0.0, radius - cornerHeight);
    final double corner =
        _whole(below > 0 ? c + radius - math.sqrt(radius * radius - below * below) : c);

    // Column: corner, gap, gauge, then (gap, tile) per tile. The longer (leading) column sets the sizes.
    final int count = math.max(0, tileCount);
    final int leadingCount = (count + 1) ~/ 2;
    final int trailingCount = count ~/ 2;
    final int rows = math.min(leadingCount, _fittedRows);
    final double fullGauge = math.max(0.0, h - cornerHeight - gap);
    double gauge = _whole(fullGauge);
    double tile = 0.0;
    double tileArea = 0.0;
    if (rows > 0) {
      final double space = math.max(0.0, fullGauge - gap);
      final double gaps = gap * (rows - 1);
      final double share = const <double>[0.70, 0.55, 0.46][rows - 1];
      gauge = _whole(math.min(space * share, (c - 16) * 0.92 + 12));
      tile = _whole((space - gauge - gaps) / rows);
      if (tile < _minimumTile) {
        gauge = _whole(math.min(space, math.max(_minimumGauge, space - _minimumTile * rows - gaps)));
        tile = math.max(_minimumTile, _whole((space - gauge - gaps) / rows));
      }
      if (largeText) tile = math.max(_largeTextTile, tile);
      tileArea = space - gauge;
    }
    LandscapeColumn makeColumn(int n) {
      if (n <= 0) return const LandscapeColumn(tileCount: 0, tileHeight: 0.0, tileArea: 0.0);
      // Fewer tiles than the other column: stretch them to fill the same space.
      final double stretched = _whole((tileArea - gap * (n - 1)) / n);
      return LandscapeColumn(
        tileCount: n,
        tileHeight: n <= _fittedRows ? math.max(tile, stretched) : tile,
        tileArea: tileArea,
      );
    }

    final double s = arc(width: c, height: gauge);
    final bool wide = c >= _wideColumn;
    final bool oneRow = wide && !largeText;
    final int columns =
        largeText ? 1 : math.min(math.max(_whole((w + pageTwoGap) / 236), 2.0), 3.0).toInt();
    final double card = _whole((h - pageTwoTop - pageTwoGap) / 2);

    return LandscapeFit._(
      leadingMargin: leadingMargin,
      trailingMargin: trailingMargin,
      topMargin: topMargin,
      bottomMargin: bottomMargin,
      usableWidth: w,
      usableHeight: h,
      hero: d,
      column: c,
      corner: corner,
      gaugeArc: s,
      leadingGaugeHeight: gauge,
      trailingGaugeHeight: trailingCount > 0 ? gauge : _whole(fullGauge),
      leading: makeColumn(leadingCount),
      trailing: makeColumn(trailingCount),
      speedSize: _whole(0.27 * d),
      speedUnitSize: _whole(0.065 * d),
      rpmSize: _whole(0.085 * d),
      numeralSize: _whole(0.05 * d),
      sideValueSize: _whole(0.30 * s),
      sideUnitSize: _whole(math.max(0.13 * s, 13.0)),
      sideLabelSize: wide ? 14.0 : 12.0,
      tileValueSize: _tileValue(height: tile, oneRow: oneRow),
      tileUnitSize: wide ? 15.0 : 12.0,
      tileLabelSize: wide ? 14.0 : 12.0,
      tileIsOneRow: oneRow,
      pageTwoColumns: columns,
      pageTwoCardWidth: _whole((w - pageTwoGap * (columns - 1)) / columns),
      pageTwoCardHeight: card,
      pageTwoValueSize: _whole(math.min(0.32 * card, 56.0)),
    );
  }

  /// Height of the message under the leading side gauge.
  static const double messageHeight = 44.0;
  static const double cornerHeight = 44.0;
  static const double gap = 6.0;
  static const double heroGap = 8.0;
  static const double pageTwoTop = 50.0;
  static const double pageTwoGap = 8.0;

  static const double _minimumColumn = 120.0;
  static const double _minimumGauge = 94.0;
  static const double _minimumTile = 50.0;
  static const double _largeTextTile = 80.0;
  static const double _wideColumn = 160.0;

  /// Tiles per column that are sized to fit; further ones scroll.
  static const int _fittedRows = 3;

  final double leadingMargin;
  final double trailingMargin;
  final double topMargin;
  final double bottomMargin;
  final double usableWidth;
  final double usableHeight;

  /// Side of the dial.
  final double hero;

  /// Width of a side column.
  final double column;

  /// The width a corner may use without touching the dial.
  final double corner;

  /// Side of the square gauge arc, the same in both columns.
  final double gaugeArc;
  final double leadingGaugeHeight;
  final double trailingGaugeHeight;
  final LandscapeColumn leading;
  final LandscapeColumn trailing;
  final double speedSize;
  final double speedUnitSize;
  final double rpmSize;
  final double numeralSize;
  final double sideValueSize;
  final double sideUnitSize;
  final double sideLabelSize;
  final double tileValueSize;
  final double tileUnitSize;
  final double tileLabelSize;

  /// Label beside the value; otherwise the label is above it.
  final bool tileIsOneRow;
  final int pageTwoColumns;

  /// The width of one grid column.
  final double pageTwoCardWidth;
  final double pageTwoCardHeight;
  final double pageTwoValueSize;

  /// What fits in the trailing corner: page (two pages only), Customise, rotate, Start/Stop.
  /// The Start/Stop text goes first, then Customise moves to the Menu.
  TrailingCorner trailingCorner({required int pages}) {
    const double item = cornerHeight;
    final double icons = pages > 1 ? 4.0 : 3.0;
    final double iconsOnly = icons * item + (icons - 1) * gap;
    return TrailingCorner(stopHasText: iconsOnly + item <= corner, showsCustomise: iconsOnly <= corner);
  }

  LandscapeGauge leadingGauge({required bool hasMessage}) {
    if (!hasMessage) return LandscapeGauge(height: leadingGaugeHeight, showsArc: true);
    final double height = math.max(0.0, leadingGaugeHeight - messageHeight - gap);
    return LandscapeGauge(height: height, showsArc: arc(width: column, height: height) >= gaugeArc);
  }

  /// Value size for one tile. Lower than [tileValueSize] only when the tile is lower than the others.
  /// (Swift overloads the name `tileValueSize`; Dart cannot.)
  double tileValueSizeFor({required double height}) =>
      math.min(tileValueSize, _tileValue(height: height, oneRow: tileIsOneRow));

  static double _tileValue({required double height, required bool oneRow}) =>
      _whole(oneRow ? math.min(0.60 * height, 48.0) : math.min(height - 24, 32.0));

  /// Side of the gauge arc inside a card of this size. Also used by the round gauges of page 2.
  static double arc({required double width, required double height}) =>
      _whole(math.min((height - 12) / 0.92, width - 16));

  /// Alternates: first tile leading, second trailing, and so on.
  ({List<T> leading, List<T> trailing}) tiles<T>(List<T> all) => (
        leading: <T>[for (int i = 0; i < all.length; i += 2) all[i]],
        trailing: <T>[for (int i = 1; i < all.length; i += 2) all[i]],
      );

  /// Rounds down to whole points, never negative. The tolerance absorbs binary error such as 0.3 x 10.
  static double _whole(double v) => math.max(0.0, (v + 1e-9).floorToDouble());

  @override
  List<Object?> get props => <Object?>[
        leadingMargin,
        trailingMargin,
        topMargin,
        bottomMargin,
        usableWidth,
        usableHeight,
        hero,
        column,
        corner,
        gaugeArc,
        leadingGaugeHeight,
        trailingGaugeHeight,
        leading,
        trailing,
        speedSize,
        speedUnitSize,
        rpmSize,
        numeralSize,
        sideValueSize,
        sideUnitSize,
        sideLabelSize,
        tileValueSize,
        tileUnitSize,
        tileLabelSize,
        tileIsOneRow,
        pageTwoColumns,
        pageTwoCardWidth,
        pageTwoCardHeight,
        pageTwoValueSize,
      ];
}
