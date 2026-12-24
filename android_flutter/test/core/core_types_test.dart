import 'dart:convert';

import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:app/core/pid/metric_spec.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime epoch(int seconds) =>
    DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);

void main() {
  group('CoreTypesTests', () {
    test('pidCommandIsUppercaseHex', () {
      expect(const PID(0x01, 0x0C).command, '010C');
      expect(const PID(0x01, 0xA6).command, '01A6');
    });

    test('missingReading', () {
      expect(Reading.missing.status, ReadingStatus.missing);
      expect(Reading.missing.value, isNull);
    });

    test('durationTimeInterval', () {
      expect(const Duration(milliseconds: 1500).timeInterval, 1.5);
      expect(epoch(0).adding(const Duration(seconds: 2)), epoch(2));
    });

    test('metricKeyCodableRoundTrip', () {
      final keys = <MetricKey>[
        const StandardMetric(MetricID.rpm),
        CustomMetric(newUuid()),
      ];
      final data = jsonEncode(keys.map(metricKeyToJson).toList());
      final back = (jsonDecode(data) as List<Object?>)
          .map(metricKeyFromJson)
          .toList();
      expect(back, keys);
    });

    test('manualTimeAdvancesWithoutSleepers', () async {
      final clock = ManualTimeSource(start: epoch(1000));
      await clock.advance(by: const Duration(seconds: 5));
      expect(clock.now(), epoch(1005));
    });

    test('manualTimeResumesSleeperOnlyWhenDue', () async {
      final clock = ManualTimeSource(start: epoch(1000));
      DateTime? woke;
      final task = clock
          .sleep(const Duration(seconds: 3))
          .then((_) => woke = clock.now());
      expect(clock.pendingSleepers, 1);
      await clock.advance(by: const Duration(seconds: 2));
      expect(clock.pendingSleepers, 1);
      expect(woke, isNull);
      await clock.advance(by: const Duration(seconds: 2));
      await task;
      expect(woke, epoch(1003));
      expect(clock.now(), epoch(1004));
    });

    test('manualTimeCancellationThrows', () async {
      final clock = ManualTimeSource(start: epoch(0));
      final cancel = CancelToken();
      final task = expectLater(
        clock.sleep(const Duration(seconds: 60), cancel: cancel),
        throwsA(isA<CancelledException>()),
      );
      expect(clock.pendingSleepers, 1);
      cancel.cancel();
      await task;
      expect(clock.pendingSleepers, 0);
    });

    test('standardPIDsCoverEveryMetric', () {
      for (final id in MetricID.values) {
        expect(StandardPIDs.spec(id).id, id);
      }
    });
  });
}
