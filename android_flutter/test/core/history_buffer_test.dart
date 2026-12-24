// `history_buffer_test.dart`. Port of HistoryBufferTests.swift.
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:app/core/vehicle/history_buffer.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/vehicle_support_b.dart';

final DateTime _start = DateTime.utc(2000);

List<double> _values(List<HistoryPoint> points) => <double>[for (final HistoryPoint p in points) p.value];

List<int> _segments(List<HistoryPoint> points) => <int>[for (final HistoryPoint p in points) p.segment];

void main() {
  test('boundedByAgeAndCount', () {
    final HistoryBuffer slow = HistoryBuffer();
    for (int i = 0; i < 2000; i++) {
      slow.add(1, at: at(i.toDouble()), maxGap: 5);
    }
    expect(slow.count, 901);
    final HistoryBuffer quick = HistoryBuffer();
    for (int i = 0; i < 20000; i++) {
      quick.add(1, at: at(i * 0.1), maxGap: 5);
    }
    expect(quick.count, lessThanOrEqualTo(HistoryBuffer.maxPoints));
    final List<HistoryPoint> p = quick.points(since: _start);
    for (int i = 1; i < p.length; i++) {
      expect(p[i].date.timeIntervalSince(p[i - 1].date), greaterThanOrEqualTo(0.39));
    }
    expect(p.last.date.timeIntervalSince(p.first.date), lessThanOrEqualTo(HistoryBuffer.maxAge));
  });

  test('gapsSurviveAndAreNeverJoined', () {
    final HistoryBuffer b = HistoryBuffer()
      ..add(1, at: at(0), maxGap: 30)
      ..add(2, at: at(24), maxGap: 30)
      ..add(3, at: at(60), maxGap: 30)
      ..markGap()
      ..add(4, at: at(60.1), maxGap: 30) // Too close: the gap stays pending.
      ..add(5, at: at(61), maxGap: 30);
    final List<HistoryPoint> p = b.points(since: at(0));
    expect(_values(p), <double>[1, 2, 3, 5]);
    expect(_segments(p), <int>[0, 0, 1, 2]);
    expect(_values(b.points(since: at(30))), <double>[3, 5]);
  });

  test('badValuesIgnored', () {
    final HistoryBuffer b = HistoryBuffer()
      ..add(1, at: at(0), maxGap: 5)
      ..add(double.nan, at: at(1), maxGap: 5)
      ..add(9, at: at(-1), maxGap: 5);
    expect(_values(b.points(since: _start)), <double>[1]);
  });

  test('storeTracksAndPrunes', () {
    final HistoryStore store = HistoryStore();
    final WidgetSource a = MetricSource(coolantKey);
    const WidgetSource b = PhoneSource(PhoneValue.altitude);
    store.add(a, 1, at: at(0));
    expect(store.points(a, since: at(0)), isEmpty);
    store
      ..track(<WidgetSource>{a, b})
      ..add(a, 1, at: at(0))
      ..add(b, 1, at: at(0))
      ..track(<WidgetSource>{b})
      ..add(a, 2, at: at(1));
    expect(store.points(a, since: at(0)), hasLength(1));
    store
      ..track(<WidgetSource>{a, b}) // Undo.
      ..add(a, 3, at: at(2));
    expect(_segments(store.points(a, since: at(0))), <int>[0, 1]);
    store.prune(keeping: <WidgetSource>{b});
    expect(store.points(a, since: at(0)), isEmpty);
    expect(store.points(b, since: at(0)), hasLength(1));
  });
}
