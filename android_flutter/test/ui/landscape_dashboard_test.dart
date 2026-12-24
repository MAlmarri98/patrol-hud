import 'package:app/app/app_model.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/ui/kit/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_services.dart';
import 'dashboard_test_support.dart';

void main() {
  setUpAll(loadAppFonts);

  const List<Size> screens = <Size>[
    Size(844, 390),
    Size(640, 360),
    Size(780, 360),
    Size(915, 412),
    Size(800, 360),
  ];

  for (final Size size in screens) {
    testWidgets(
        'all six tiles fit at ${size.width.round()}x${size.height.round()}',
        (WidgetTester tester) async {
      setScreen(tester, size);
      await withDashboard(tester, check: (AppModel app) async {
        final List<MetricKey> strip = plainSettings.layout.strip;
        expect(strip, hasLength(6));

        final List<Rect> tiles = <Rect>[];
        for (final MetricKey metric in strip) {
          final Finder tile = find.byKey(ValueKey<String>('tile-$metric'));
          expect(tile, findsOneWidget, reason: '$metric');
          tiles.add(tester.getRect(tile));
        }

        for (int i = 0; i < tiles.length; i++) {
          final Rect r = tiles[i];
          expect(r.width, greaterThan(0));
          expect(r.height, greaterThan(0));
          expect(r.left, greaterThanOrEqualTo(0));
          expect(r.top, greaterThanOrEqualTo(0));
          expect(r.right, lessThanOrEqualTo(size.width));
          expect(r.bottom, lessThanOrEqualTo(size.height));
          for (int j = i + 1; j < tiles.length; j++) {
            expect(r.deflate(0.5).overlaps(tiles[j].deflate(0.5)), isFalse,
                reason: 'tiles $i and $j overlap');
          }
        }

        // Three on each side of the centre.
        final double centre = size.width / 2;
        expect(tiles.where((Rect r) => r.right <= centre), hasLength(3));
        expect(tiles.where((Rect r) => r.left >= centre), hasLength(3));

        // Nothing is hidden behind a vertical scroll.
        for (final ScrollableState s
            in tester.stateList<ScrollableState>(find.byType(Scrollable))) {
          if (s.position.axis == Axis.vertical) {
            expect(s.position.maxScrollExtent, 0);
          }
        }
        expect(tester.takeException(), isNull);
      });
    });
  }
}
