// landscape_fit_test.dart. Port of LandscapeFitTests.swift: the sizes of the sideways Dashboard.

import 'package:app/core/vehicle/landscape_fit.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Screen = ({double width, double height, double lead, double trail, double bottom});

_Screen _screen(double width, double height, double lead, double trail, double bottom) =>
    (width: width, height: height, lead: lead, trail: trail, bottom: bottom);

class _Row {
  const _Row(this.screen, this.sizes, this.columns, {this.scrolls = false});

  final _Screen screen;

  /// Usable width and height, hero, column, corner, gauge, arc, tile, speed, side value, tile value,
  /// page 2 card height and value.
  final List<double> sizes;
  final int columns;
  final bool scrolls;
}

final List<_Row> _rows = <_Row>[
  _Row(_screen(568, 320, 0, 0, 0), <double>[552, 312, 296, 120, 162, 94, 89, 50, 79, 26, 26, 127, 40], 2),
  _Row(_screen(667, 375, 0, 0, 0), <double>[651, 367, 367, 134, 198, 120, 117, 59, 99, 35, 32, 154, 49], 2),
  _Row(
    _screen(693, 320, 47, 34, 21),
    <double>[604, 295, 295, 146, 188, 94, 89, 50, 79, 26, 26, 118, 37],
    2,
    scrolls: true,
  ),
  _Row(_screen(844, 390, 47, 34, 21), <double>[755, 365, 365, 187, 250, 142, 141, 51, 98, 42, 30, 153, 48], 3),
  _Row(_screen(844, 390, 47, 47, 21), <double>[742, 365, 365, 180, 243, 142, 141, 51, 98, 42, 30, 153, 48], 3),
  _Row(_screen(852, 393, 59, 59, 21), <double>[726, 368, 368, 171, 235, 143, 142, 52, 99, 42, 31, 155, 49], 3),
  _Row(_screen(956, 440, 62, 62, 21), <double>[824, 415, 415, 196, 275, 165, 166, 60, 112, 49, 36, 178, 56], 3),
];

final List<_Screen> _phones = <_Screen>[
  _screen(568, 320, 0, 0, 0),
  _screen(667, 375, 0, 0, 0),
  _screen(812, 375, 50, 50, 21),
  _screen(844, 390, 47, 47, 21),
  _screen(852, 393, 59, 59, 21),
  _screen(874, 402, 62, 62, 21),
  _screen(896, 414, 48, 48, 21),
  _screen(912, 420, 62, 62, 21),
  _screen(926, 428, 47, 47, 21),
  _screen(932, 430, 59, 59, 21),
  _screen(956, 440, 62, 62, 21),
];

final _Screen _phone844 = _screen(844, 390, 47, 34, 21);

LandscapeFit _fit(_Screen s, {int tiles = 6, bool largeText = false}) => LandscapeFit(
      safeWidth: s.width - s.lead - s.trail,
      safeHeight: s.height - s.bottom,
      leadingInset: s.lead,
      trailingInset: s.trail,
      bottomInset: s.bottom,
      tileCount: tiles,
      largeText: largeText,
    );

void _checkInvariants(LandscapeFit f) {
  final double used = 2 * f.column + f.hero + 16;
  expect(used <= f.usableWidth && f.usableWidth - used <= 1, isTrue);
  expect(f.hero, lessThanOrEqualTo(f.usableHeight));
  expect(f.column, greaterThanOrEqualTo(120.0));
  expect(f.leadingGaugeHeight, greaterThanOrEqualTo(94.0));
  expect(f.trailingGaugeHeight, greaterThanOrEqualTo(94.0));
  expect(f.gaugeArc, lessThanOrEqualTo(f.column - 16));
  for (final (LandscapeColumn column, double gauge) in <(LandscapeColumn, double)>[
    (f.leading, f.leadingGaugeHeight),
    (f.trailing, f.trailingGaugeHeight),
  ]) {
    if (column.tileCount == 0) continue;
    expect(column.tileHeight, greaterThanOrEqualTo(50.0));
    final double tiles = column.tileCount * column.tileHeight + 6.0 * (column.tileCount - 1);
    expect(50 + gauge + 6 + tiles <= f.usableHeight, !column.scrolls());
  }
}

void main() {
  test('exact values', () {
    for (final _Row r in _rows) {
      final LandscapeFit f = _fit(r.screen);
      expect(
        <double>[
          f.usableWidth,
          f.usableHeight,
          f.hero,
          f.column,
          f.corner,
          f.leadingGaugeHeight,
          f.gaugeArc,
          f.leading.tileHeight,
          f.speedSize,
          f.sideValueSize,
          f.tileValueSize,
          f.pageTwoCardHeight,
          f.pageTwoValueSize,
        ],
        r.sizes,
        reason: '${r.screen}',
      );
      expect(f.trailingGaugeHeight, f.leadingGaugeHeight);
      expect(f.trailing, f.leading);
      expect(f.leading.tileCount, 3);
      expect(f.pageTwoColumns, r.columns);
      expect(f.leading.scrolls(), r.scrolls);
      expect(f.trailing.scrolls(), r.scrolls);
      _checkInvariants(f);
    }
  });

  test('every phone shows six tiles', () {
    for (final _Screen s in _phones) {
      final LandscapeFit f = _fit(s);
      expect(f.leading.scrolls() || f.trailing.scrolls(), isFalse, reason: '$s');
      for (int n = 0; n <= 10; n++) {
        _checkInvariants(_fit(s, tiles: n));
      }
      // The trailing corner always holds what it promises.
      for (final int pages in <int>[1, 2]) {
        final TrailingCorner corner = f.trailingCorner(pages: pages);
        final int items = (pages == 2 ? 3 : 2) + (corner.showsCustomise ? 1 : 0);
        final double width = items * 44.0 + (items - 1) * 6.0 + (corner.stopHasText ? 44.0 : 0.0);
        expect(width, lessThanOrEqualTo(f.corner), reason: '$s');
      }
    }
  });

  test('other type sizes and margins', () {
    final LandscapeFit f = _fit(_phone844);
    expect(<double>[f.leadingMargin, f.trailingMargin, f.topMargin, f.bottomMargin], <double>[4, 4, 4, 0]);
    expect(<double>[f.speedUnitSize, f.rpmSize, f.numeralSize], <double>[23, 31, 18]);
    expect(
      <double>[f.sideUnitSize, f.sideLabelSize, f.tileUnitSize, f.tileLabelSize],
      <double>[18, 14, 15, 14],
    );
    expect(f.tileIsOneRow, isTrue);
    expect(f.pageTwoCardWidth, 246.0);
    final LandscapeFit small = _fit(_phones[0]);
    expect(
      <double>[small.leadingMargin, small.trailingMargin, small.topMargin, small.bottomMargin],
      <double>[8, 8, 4, 4],
    );
    expect(
      <double>[small.sideUnitSize, small.sideLabelSize, small.tileUnitSize, small.tileLabelSize],
      <double>[13, 12, 12, 12],
    );
    expect(small.tileIsOneRow, isFalse);
    expect(small.pageTwoCardWidth, 272.0);
  });

  test('four tiles fit at 693', () {
    final LandscapeFit f = _fit(_rows[2].screen, tiles: 4);
    expect(f.leading.tileHeight, 51.0);
    expect(f.trailing.tileHeight, 51.0);
    expect(f.leading.scrolls() || f.trailing.scrolls(), isFalse);
  });

  test('the side of the notch changes nothing', () {
    for (final _Screen s in <_Screen>[_phone844, _rows[2].screen]) {
      final _Screen swapped = _screen(s.width, s.height, s.trail, s.lead, s.bottom);
      for (int n = 0; n <= 9; n++) {
        expect(_fit(s, tiles: n), _fit(swapped, tiles: n));
      }
    }
  });

  test('each margin follows its own inset', () {
    final LandscapeFit f = _fit(_screen(844, 390, 47, 0, 21));
    final LandscapeFit m = _fit(_screen(844, 390, 0, 47, 21));
    expect(<double>[f.leadingMargin, f.trailingMargin], <double>[4, 8]);
    expect(<double>[m.leadingMargin, m.trailingMargin], <double>[8, 4]);
    expect(<Object>[f.hero, f.column, f.corner, f.leading], <Object>[m.hero, m.column, m.corner, m.leading]);
  });

  test('tile counts', () {
    LandscapeFit f(int n) => _fit(_phone844, tiles: n);
    final LandscapeFit none = f(0);
    expect(<double>[none.leadingGaugeHeight, none.trailingGaugeHeight, none.gaugeArc], <double>[315, 315, 171]);
    expect(<double>[none.leading.tileHeight, none.trailing.tileHeight], <double>[0, 0]);
    expect(none.leading.scrolls() || none.trailing.scrolls(), isFalse);

    final LandscapeFit one = f(1);
    expect(<double>[one.leadingGaugeHeight, one.trailingGaugeHeight], <double>[169, 315]);
    expect(one.leading.tileHeight, 140.0);
    expect(one.trailing.tileCount, 0);
    expect(one.gaugeArc, LandscapeFit.arc(width: one.column, height: 169));

    final LandscapeFit two = f(2);
    expect(<double>[two.leadingGaugeHeight, two.trailingGaugeHeight], <double>[169, 169]);
    expect(<double>[two.leading.tileHeight, two.trailing.tileHeight], <double>[140, 140]);

    expect(<double>[f(3).leading.tileHeight, f(3).trailing.tileHeight], <double>[67, 140]);
    expect(<double>[f(5).leading.tileHeight, f(5).trailing.tileHeight], <double>[51, 80]);
    expect(<int>[f(7).leading.tileCount, f(7).trailing.tileCount], <int>[4, 3]);
    expect(<bool>[f(7).leading.scrolls(), f(7).trailing.scrolls()], <bool>[true, false]);
    expect(<bool>[f(9).leading.scrolls(), f(9).trailing.scrolls()], <bool>[true, true]);
  });

  test('a message leaves the tiles alone', () {
    for (final _Screen s in <_Screen>[..._phones, for (final _Row r in _rows) r.screen]) {
      for (int n = 0; n <= 8; n++) {
        final LandscapeFit f = _fit(s, tiles: n);
        final LandscapeGauge plain = f.leadingGauge(hasMessage: false);
        final LandscapeGauge g = f.leadingGauge(hasMessage: true);
        expect(plain, LandscapeGauge(height: f.leadingGaugeHeight, showsArc: true));
        expect(g.height + LandscapeFit.gap + LandscapeFit.messageHeight, f.leadingGaugeHeight);
        expect(g.height, greaterThanOrEqualTo(44.0));
        if (g.showsArc) expect(g.height, greaterThanOrEqualTo(f.gaugeArc * 0.92 + 11));
        // The value stays readable, and real tiles keep their type size.
        expect(n == 0 || g.showsArc || f.tileValueSizeFor(height: g.height) >= 20, isTrue, reason: '$s $n');
        expect(f.tileValueSizeFor(height: f.leading.tileHeight), f.tileValueSize);
      }
    }
  });

  test('a message shrinks the gauge', () {
    expect(
      _fit(_phone844).leadingGauge(hasMessage: true),
      const LandscapeGauge(height: 92, showsArc: false),
    );
    expect(
      _fit(_phone844, tiles: 0).leadingGauge(hasMessage: true),
      const LandscapeGauge(height: 265, showsArc: true),
    );
  });

  test('trailing corner', () {
    List<bool> corner(double width, int pages) {
      final _Row row = _rows.firstWhere((_Row r) => r.screen.width == width);
      final TrailingCorner c = _fit(row.screen).trailingCorner(pages: pages);
      return <bool>[c.stopHasText, c.showsCustomise];
    }

    for (final double w in <double>[844, 956]) {
      expect(corner(w, 2), <bool>[true, true]);
    }
    for (final double w in <double>[667, 852]) {
      expect(corner(w, 2), <bool>[false, true]);
    }
    for (final double w in <double>[568, 693]) {
      expect(corner(w, 2), <bool>[false, false]);
    }
    for (final double w in <double>[844, 667, 693]) {
      expect(corner(w, 1), <bool>[true, true]);
    }
    expect(corner(568, 1), <bool>[false, true]);
  });

  test('large text', () {
    final LandscapeFit f = _fit(_phone844, largeText: true);
    expect(f.leadingGaugeHeight, 142.0);
    expect(<double>[f.leading.tileHeight, f.trailing.tileHeight], <double>[80, 80]);
    expect(f.leading.scrolls() && f.trailing.scrolls(), isTrue);
    expect(f.tileIsOneRow, isFalse);
    expect(f.pageTwoColumns, 1);
    expect(f.pageTwoCardWidth, 755.0);
  });

  test('tiles alternate', () {
    final ({List<int> leading, List<int> trailing}) split =
        _fit(_phone844, tiles: 5).tiles<int>(<int>[1, 2, 3, 4, 5]);
    expect(split.leading, <int>[1, 3, 5]);
    expect(split.trailing, <int>[2, 4]);
    final ({List<int> leading, List<int> trailing}) empty = _fit(_phone844, tiles: 0).tiles<int>(<int>[]);
    expect(empty.leading, isEmpty);
    expect(empty.trailing, isEmpty);
  });

  test('degenerate sizes are never negative', () {
    for (final (double w, double h) in <(double, double)>[
      (0, 0),
      (100, 50),
      (300, 100),
      (50, 900),
      (double.infinity, double.infinity),
      (double.nan, double.nan),
    ]) {
      for (final int n in <int>[-1, 0, 1, 6, 20]) {
        for (final bool large in <bool>[false, true]) {
          final LandscapeFit f = LandscapeFit(
            safeWidth: w,
            safeHeight: h,
            leadingInset: 0,
            trailingInset: 0,
            bottomInset: 0,
            tileCount: n,
            largeText: large,
          );
          final List<double> sizes = <double>[
            for (final Object? p in <Object?>[...f.props, ...f.leading.props, ...f.trailing.props])
              if (p is double) p,
          ];
          expect(sizes.every((double v) => v >= 0 && v.isFinite), isTrue, reason: '$w x $h, $n tiles');
        }
      }
    }
    expect(LandscapeFit.arc(width: 0, height: 0), 0.0);
  });
}
