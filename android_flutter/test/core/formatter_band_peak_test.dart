// Port of FormatterBandPeakTests.swift.
import 'package:app/core/interfaces.dart';
import 'package:app/core/vehicle/engine_profile.dart';
import 'package:app/core/vehicle/peak_hold.dart';
import 'package:app/core/vehicle/reading_formatter.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/vehicle_support_b.dart';

Reading fresh(double v) =>
    Reading(value: v, date: at(0), status: ReadingStatus.fresh);

void main() {
  group('FormatterTests', () {
    test('freshValueFormatting', () {
      expect(ReadingFormatter.string(fresh(750.4), decimals: 0), '750');
      expect(ReadingFormatter.string(fresh(14.123), decimals: 1), '14.1');
      expect(ReadingFormatter.string(fresh(14.15), decimals: 2), '14.15');
      expect(ReadingFormatter.string(fresh(-40), decimals: 0), '-40');
    });

    test('nonFreshIsDashes', () {
      for (final ReadingStatus status in <ReadingStatus>[
        ReadingStatus.stale,
        ReadingStatus.unsupported,
        ReadingStatus.missing,
      ]) {
        final r = Reading(value: 123, date: at(0), status: status);
        expect(ReadingFormatter.string(r, decimals: 0), '--');
      }
      expect(ReadingFormatter.string(Reading.missing, decimals: 1), '--');
      expect(
        ReadingFormatter.string(
          const Reading(value: null, date: null, status: ReadingStatus.fresh),
          decimals: 0,
        ),
        '--',
      );
    });

    test('nonFiniteIsDashes', () {
      expect(ReadingFormatter.string(fresh(double.nan), decimals: 0), '--');
      expect(
        ReadingFormatter.string(fresh(double.infinity), decimals: 0),
        '--',
      );
    });

    test('negativeZeroNeverShown', () {
      expect(ReadingFormatter.string(fresh(-0.0), decimals: 0), '0');
      expect(ReadingFormatter.string(fresh(-0.04), decimals: 1), '0.0');
    });

    test('decimalsAreClamped', () {
      expect(ReadingFormatter.string(fresh(1.5), decimals: -3), '2');
      expect(ReadingFormatter.number(1, decimals: 99), '1.000000');
    });
  });

  group('RPMBandTests', () {
    const p = EngineProfiles.petrol48; // idleMax 1000, highMin 4000

    test('classification', () {
      expect(RPMBands.classify(0, p), RPMBand.idle);
      expect(RPMBands.classify(750, p), RPMBand.idle);
      expect(RPMBands.classify(1000, p), RPMBand.idle);
      expect(RPMBands.classify(1000.5, p), RPMBand.cruise);
      expect(RPMBands.classify(2500, p), RPMBand.cruise);
      expect(RPMBands.classify(3999, p), RPMBand.cruise);
      expect(RPMBands.classify(4000, p), RPMBand.high);
      expect(RPMBands.classify(6500, p), RPMBand.high);
    });

    test('nilAndInvalidAreNil', () {
      expect(RPMBands.classify(null, p), isNull);
      expect(RPMBands.classify(double.nan, p), isNull);
      expect(RPMBands.classify(-5, p), isNull);
    });

    test('dieselProfileUsesItsOwnLimits', () {
      const d = EngineProfiles.diesel30;
      expect(RPMBands.classify(950, d), RPMBand.cruise);
      expect(RPMBands.classify(3000, d), RPMBand.high);
    });

    test('profilesAreSane', () {
      for (final EngineProfile e in EngineProfiles.presets) {
        expect(e.idleMaxRPM, lessThan(e.highMinRPM));
        expect(e.highMinRPM, lessThan(e.redlineRPM));
        expect(e.redlineRPM, lessThan(e.gaugeMaxRPM));
      }
    });
  });

  group('PeakHoldTests', () {
    test('holdsPeakThenFollows', () {
      final h = PeakHold(hold: const Duration(seconds: 3));
      expect(h.update(3000, at: at(0)), 3000);
      expect(h.update(2000, at: at(1)), 3000);
      expect(h.update(2500, at: at(2.9)), 3000);
      expect(h.update(2400, at: at(3)), 2400);
      expect(h.update(2300, at: at(3.5)), 2400);
    });

    test('higherValueReplacesPeakAndRestartsHold', () {
      final h = PeakHold(hold: const Duration(seconds: 3));
      h.update(3000, at: at(0));
      expect(h.update(3500, at: at(2)), 3500);
      expect(h.update(3000, at: at(4.9)), 3500);
      expect(h.update(3000, at: at(5.1)), 3000);
    });

    test('nilDropsThePeak', () {
      final h = PeakHold();
      h.update(5000, at: at(0));
      expect(h.update(null, at: at(0.5)), isNull);
      expect(h.update(1000, at: at(1)), 1000); // the old peak is gone
    });

    test('nonFiniteIsNil', () {
      expect(PeakHold().update(double.nan, at: at(0)), isNull);
    });
  });
}
