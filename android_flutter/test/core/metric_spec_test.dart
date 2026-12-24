import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/dtc.dart';
import 'package:app/core/pid/metric_spec.dart';
import 'package:app/core/pid/supported_pids.dart';

void main() {
  group('MetricSpecTests', () {
    double? decode(MetricID id, List<int> bytes) =>
      StandardPIDs.spec(id).decode(bytes);

    test('rpm', () {
      expect(decode(MetricID.rpm, [0x00, 0x00]), 0);
      expect(decode(MetricID.rpm, [0x1A, 0xF8]), 1726);      // (256*26+248)/4
      expect(decode(MetricID.rpm, [0x0B, 0xB8]), 750);
      expect(decode(MetricID.rpm, [0xFF, 0xFF]), 16383.75);
      expect(decode(MetricID.rpm, [0x00, 0x01]), 0.25);
    });

    test('coolant', () {
      expect(decode(MetricID.coolant, [0x00]), -40);
      expect(decode(MetricID.coolant, [0x28]), 0);
      expect(decode(MetricID.coolant, [0x69]), 65);
      expect(decode(MetricID.coolant, [0xFF]), 215);
    });

    test('speed', () {
      expect(decode(MetricID.speed, [0x00]), 0);
      expect(decode(MetricID.speed, [0x50]), 80);
      expect(decode(MetricID.speed, [0xFF]), 255);
    });

    test('voltage', () {
      expect(decode(MetricID.voltage, [0x00, 0x00]), 0);
      expect(decode(MetricID.voltage, [0x38, 0x40]), 14.4);   // 14400 mV
      expect(decode(MetricID.voltage, [0x31, 0x38]), 12.6);
      expect(decode(MetricID.voltage, [0xFF, 0xFF]), 65.535);
    });

    test('loadAndThrottle', () {
      for (final id in [MetricID.load, MetricID.throttle]) {
        expect(decode(id, [0x00]), 0);
        expect(decode(id, [0xFF]), 100);
        final half = decode(id, [0x80]);
        expect(half, closeTo(50.196, 0.001));
      }
    });

    test('intakeTemp', () {
      expect(decode(MetricID.intakeTemp, [0x00]), -40);
      expect(decode(MetricID.intakeTemp, [0x3C]), 20);
    });

    test('maf', () {
      expect(decode(MetricID.maf, [0x00, 0x00]), 0);
      expect(decode(MetricID.maf, [0x01, 0xF4]), 5);          // 500/100
      expect(decode(MetricID.maf, [0xFF, 0xFF]), 655.35);
    });

    test('timing', () {
      expect(decode(MetricID.timing, [0x00]), -64);
      expect(decode(MetricID.timing, [0x80]), 0);
      expect(decode(MetricID.timing, [0xA0]), 16);
      expect(decode(MetricID.timing, [0xFF]), 63.5);
    });

    test('fuelTrims', () {
      for (final id in [MetricID.stft1, MetricID.ltft1]) {
        expect(decode(id, [0x80]), 0);
        expect(decode(id, [0x00]), -100);
        expect(decode(id, [0xFF]), 99.21875);
        expect(decode(id, [0x90]), 12.5);
      }
    });

    test('tooFewBytesIsNil', () {
      expect(decode(MetricID.rpm, []), isNull);
      expect(decode(MetricID.rpm, [0x1A]), isNull);
      expect(decode(MetricID.voltage, [0x38]), isNull);
      expect(decode(MetricID.maf, [0x01]), isNull);
      expect(decode(MetricID.speed, []), isNull);
    });

    test('extraTrailingBytesIgnored', () {
      expect(decode(MetricID.speed, [0x50, 0xAA, 0xBB]), 80);
      expect(decode(MetricID.rpm, [0x1A, 0xF8, 0x00, 0x00]), 1726);
    });

    test('catalogueIsComplete', () {
      expect(StandardPIDs.all.length, MetricID.values.length);
      for (final id in MetricID.values) {
        expect(StandardPIDs.all.where((s) => s.id == id).length, 1);
      }
      // PID codes are unique and match the spec.
      final codes = StandardPIDs.all.map((s) => s.pid.code).toList();
      expect(codes.toSet().length, codes.length);
      expect(StandardPIDs.spec(MetricID.rpm).pid.command, '010C');
      expect(StandardPIDs.spec(MetricID.coolant).pid.command, '0105');
      expect(StandardPIDs.spec(MetricID.speed).pid.command, '010D');
      expect(StandardPIDs.spec(MetricID.voltage).pid.command, '0142');
      expect(StandardPIDs.spec(MetricID.load).pid.command, '0104');
      expect(StandardPIDs.spec(MetricID.intakeTemp).pid.command, '010F');
      expect(StandardPIDs.spec(MetricID.throttle).pid.command, '0111');
      expect(StandardPIDs.spec(MetricID.maf).pid.command, '0110');
      expect(StandardPIDs.spec(MetricID.timing).pid.command, '010E');
      expect(StandardPIDs.spec(MetricID.stft1).pid.command, '0106');
      expect(StandardPIDs.spec(MetricID.ltft1).pid.command, '0107');
    });

    test('lookupByCode', () {
      expect(StandardPIDs.specForCode(0x0C)?.id, MetricID.rpm);
      expect(StandardPIDs.specForCode(0x42)?.id, MetricID.voltage);
      expect(StandardPIDs.specForCode(0x99), isNull);
    });

    test('pollClasses', () {
      expect(StandardPIDs.spec(MetricID.rpm).pollClass, PollClass.fast);
      expect(StandardPIDs.spec(MetricID.speed).pollClass, PollClass.medium);
      expect(StandardPIDs.spec(MetricID.coolant).pollClass, PollClass.slow);
      expect(StandardPIDs.spec(MetricID.voltage).pollClass, PollClass.slow);
    });
  });

  group('SupportedPIDsTests', () {
    test('mergeBase00', () {
      final s = SupportedPIDs();
      expect(s.isEmpty, isTrue);
      // BE 1F A8 13 -> PIDs 01,03,04,05,06,07,0C,0D,0E,0F,10,11,13,15,1C,1F... plus 0x20 flag
      s.merge(base: 0x00, bitmap: <int>[0xBE, 0x1F, 0xA8, 0x13]);
      expect(s.supports(0x01), isTrue);
      expect(s.supports(0x02), isFalse);
      expect(s.supports(0x04), isTrue);
      expect(s.supports(0x05), isTrue);
      expect(s.supports(0x0C), isTrue);
      expect(s.supports(0x0D), isTrue);
      expect(s.supports(0x11), isTrue);
      expect(s.supports(0x12), isFalse);
      expect(s.supports(0x13), isTrue);
      expect(s.supports(0x20), isTrue);   // last bit = next bitmap supported
      expect(s.isEmpty, isFalse);
    });

    test('mergeBase20And40', () {
      final s = SupportedPIDs();
      s.merge(base: 0x20, bitmap: <int>[0x80, 0x00, 0x00, 0x01]);
      expect(s.supports(0x21), isTrue);
      expect(s.supports(0x40), isTrue);
      expect(s.supports(0x22), isFalse);
      s.merge(base: 0x40, bitmap: <int>[0x00, 0x00, 0x00, 0x00]);
      expect(s.supports(0x41), isFalse);
    });

    test('shouldQuery', () {
      final s = SupportedPIDs();
      s.merge(base: 0x00, bitmap: <int>[0x00, 0x00, 0x00, 0x01]);
      expect(s.shouldQuery(nextBase: 0x20), isTrue);
      expect(s.shouldQuery(nextBase: 0x40), isFalse);
    });

    test('shortBitmapIgnored', () {
      final s = SupportedPIDs();
      s.merge(base: 0x00, bitmap: <int>[0xFF, 0xFF]);
      expect(s.isEmpty, isTrue);
    });

    test('badBaseIgnored', () {
      final s = SupportedPIDs();
      s.merge(base: 0x05, bitmap: <int>[0xFF, 0xFF, 0xFF, 0xFF]);
      expect(s.isEmpty, isTrue);
    });

    test('allCodesSorted', () {
      final s = SupportedPIDs();
      s.merge(base: 0x00, bitmap: <int>[0x08, 0x00, 0x00, 0x00])  // PID 05 only;
      s.merge(base: 0x20, bitmap: <int>[0x40, 0x00, 0x00, 0x00])  // PID 22;
      expect(s.allCodes, [0x05, 0x22]);
    });

    test('codableRoundTrip', () {
      final s = SupportedPIDs();
      s.merge(base: 0x00, bitmap: <int>[0xBE, 0x1F, 0xA8, 0x13]);
      final back = SupportedPIDs.fromJson(jsonDecode(jsonEncode(s.toJson())));
      expect(back, s);
    });
  });

  group('DTCTests', () {
    test('letters', () {
      expect(DTCDecoder.decode(0x01, 0x33, kind: DTCKind.stored)?.code, 'P0133');
      expect(DTCDecoder.decode(0x41, 0x23, kind: DTCKind.stored)?.code, 'C0123');
      expect(DTCDecoder.decode(0x81, 0x23, kind: DTCKind.stored)?.code, 'B0123');
      expect(DTCDecoder.decode(0xC1, 0x23, kind: DTCKind.stored)?.code, 'U0123');
      expect(DTCDecoder.decode(0x34, 0x56, kind: DTCKind.pending)?.code, 'P3456');
      expect(DTCDecoder.decode(0x0A, 0xBC, kind: DTCKind.stored)?.code, 'P0ABC');
      expect(DTCDecoder.decode(0x01, 0x05, kind: DTCKind.stored)?.code, 'P0105');
    });

    test('zeroPairIsNil', () {
      expect(DTCDecoder.decode(0, 0, kind: DTCKind.stored), isNull);
    });

    test('kindPreserved', () {
      expect(DTCDecoder.decode(0x01, 0x33, kind: DTCKind.pending)?.kind, DTCKind.pending);
    });

    test('canResponseWithCount', () {
      final dtcs = DTCDecoder.decodeResponse([0x43, 0x02, 0x01, 0x33, 0x04, 0x20], kind: DTCKind.stored);
      expect(dtcs.map((d) => d.code).toList(), ['P0133', 'P0420']);
    });

    test('nonCANResponsePadded', () {
      final dtcs = DTCDecoder.decodeResponse([0x43, 0x01, 0x33, 0x04, 0x20, 0x00, 0x00], kind: DTCKind.stored);
      expect(dtcs.map((d) => d.code).toList(), ['P0133', 'P0420']);
    });

    test('noCodesCAN', () {
      expect(DTCDecoder.decodeResponse([0x43, 0x00], kind: DTCKind.stored).isEmpty, isTrue);
    });

    test('noCodesNonCAN', () {
      expect(DTCDecoder.decodeResponse([0x43, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00], kind: DTCKind.stored).isEmpty, isTrue);
    });

    test('tooShort', () {
      expect(DTCDecoder.decodeResponse(<int>[], kind: DTCKind.stored).isEmpty, isTrue);
      expect(DTCDecoder.decodeResponse([0x43], kind: DTCKind.stored).isEmpty, isTrue);
    });

    test('duplicatesRemoved', () {
      final dtcs = DTCDecoder.decodeResponse([0x47, 0x02, 0x01, 0x33, 0x01, 0x33], kind: DTCKind.pending);
      expect(dtcs.map((d) => d.code).toList(), ['P0133']);
    });

    test('multipleEcusDeduped', () {
      final a = [0x43, 0x01, 0x01, 0x33];
      final b = [0x43, 0x02, 0x01, 0x33, 0xC1, 0x00];
      final dtcs = DTCDecoder.decodeResponses([a, b], kind: DTCKind.stored);
      expect(dtcs.map((d) => d.code).toList(), ['P0133', 'U0100']);
    });
  });

  group('ExtraStandardPIDTests', () {
    test('oilBoostBaro', () {
      expect(StandardPIDs.spec(MetricID.oilTemp).decode([0x82]), 90);
      expect(StandardPIDs.spec(MetricID.boost).decode([150]), 150);
      expect(StandardPIDs.spec(MetricID.baro).decode([101]), 101);
      expect(StandardPIDs.spec(MetricID.oilTemp).pid.code, 0x5C);
      expect(StandardPIDs.spec(MetricID.boost).pid.code, 0x0B);
      expect(StandardPIDs.spec(MetricID.baro).pid.code, 0x33);
    });
  });
}
