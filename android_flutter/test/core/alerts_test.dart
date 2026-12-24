// Port of AlertTests.swift. Editable thresholds, debounce, hysteresis.
import 'dart:convert';

import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:app/core/vehicle/alerts.dart';
import 'package:app/core/vehicle/app_settings.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/vehicle_support_b.dart';

AlertEngine engine({int n = 3}) => AlertEngine(
      settings: AlertSettings(
        rules: AlertDefaults.settings.rules,
        consecutiveSamples: n,
      ),
    );

/// The defaults with other coolant thresholds.
AlertSettings coolantEdited({
  required double warnAbove,
  required double critAbove,
  bool isGenericDefault = true,
}) =>
    AlertSettings(
      rules: <ThresholdRule>[
        ThresholdRule(
          id: AlertDefaults.coolantRuleID,
          metric: coolantKey,
          warnAbove: warnAbove,
          critAbove: critAbove,
          hysteresis: 2,
          isGenericDefault: isGenericDefault,
        ),
        AlertDefaults.settings.rules[1],
      ],
    );

ActiveAlert alertFor(String id) => ActiveAlert(
      id: id,
      metric: coolantKey,
      level: AlertLevel.warning,
      value: 106,
      since: at(0),
    );

void main() {
  group('AlertDefaultsTests', () {
    test('genericDefaultsMatchTheBrief', () {
      const d = AlertDefaults.settings;
      expect(d.consecutiveSamples, 3);
      expect(d.renotifyAfter, const Duration(seconds: 300));
      final cool = d.rules.firstWhere((r) => r.metric == coolantKey);
      expect(cool.warnAbove, 105);
      expect(cool.critAbove, 112);
      expect(cool.warnBelow, isNull);
      expect(cool.requiresEngineRunning, isFalse);
      expect(cool.isGenericDefault, isTrue);
      expect(cool.id, AlertDefaults.coolantRuleID);
      final volt = d.rules.firstWhere((r) => r.metric == voltageKey);
      expect(volt.warnBelow, 13.0);
      expect(volt.warnAbove, 15.0);
      expect(volt.requiresEngineRunning, isTrue);
      expect(volt.isGenericDefault, isTrue);
      expect(volt.id, AlertDefaults.voltageRuleID);
    });

    test('settingsAreCodable', () {
      final text =
          jsonEncode(AlertSettingsCodec.toJson(AlertDefaults.settings));
      expect(
        AlertSettingsCodec.fromJson(jsonDecode(text)),
        AlertDefaults.settings,
      );
    });
  });

  group('AlertEngineTests', () {
    test('needsConsecutiveSamplesToRaise', () {
      final e = engine();
      expect(e.feed(coolantKey, [106, 106]), isEmpty);
      expect(e.active, isEmpty);
      final out =
          e.evaluate(sample(coolantKey, 106, 2), engine: EngineStatus.running);
      expect(out.length, 1);
      expect(isRaised(out[0]), isTrue);
      expect(e.active.first.level, AlertLevel.warning);
      expect(e.active.first.id, AlertDefaults.coolantRuleID);
      expect(e.maxLevel, AlertLevel.warning);
    });

    test('aBreakInTheRunResetsTheCounter', () {
      final e = engine();
      expect(e.feed(coolantKey, [106, 106, 100, 106, 106]), isEmpty);
      expect(e.active, isEmpty);
      expect(e.feed(coolantKey, [106], from: 10).length, 1);
    });

    test('thresholdsAreStrict', () {
      final e = engine(n: 1);
      expect(e.feed(coolantKey, [105]), isEmpty);
      expect(e.feed(coolantKey, [105.1], from: 5).length, 1);
    });

    test('criticalRaisedDirectly', () {
      final e = engine();
      final out = e.feed(coolantKey, [113, 113, 113]);
      expect(out.length, 1);
      expect(isRaised(out[0]), isTrue);
      expect(e.active.first.level, AlertLevel.critical);
      expect(e.maxLevel, AlertLevel.critical);
    });

    test('warningEscalatesToCriticalAfterNSamples', () {
      final e = engine();
      e.feed(coolantKey, [106, 106, 106]);
      expect(e.active.first.level, AlertLevel.warning);
      final out = e.feed(coolantKey, [113, 113, 113], from: 10);
      expect(out.length, 1);
      expect(isEscalated(out[0]), isTrue);
      expect(e.active.first.level, AlertLevel.critical);
      expect(e.active.length, 1);
    });

    test('clearsOnlyInsideHysteresisBandForNSamples', () {
      final e = engine();
      e.feed(coolantKey, [106, 106, 106]);
      // 104 is below the threshold but not 2 degrees below: stays active.
      expect(e.feed(coolantKey, [104, 104, 104, 104], from: 10), isEmpty);
      expect(e.active.length, 1);
      // 103 or lower: clears after 3 in a row.
      expect(e.feed(coolantKey, [103, 103], from: 20), isEmpty);
      final out =
          e.evaluate(sample(coolantKey, 103, 22), engine: EngineStatus.running);
      expect(out.length, 1);
      expect(isCleared(out[0]), isTrue);
      expect(e.active, isEmpty);
      expect(e.maxLevel, AlertLevel.none);
    });

    test('clearCounterResetsWhenValueBouncesBack', () {
      final e = engine();
      e.feed(coolantKey, [106, 106, 106]);
      expect(e.feed(coolantKey, [100, 100, 104, 100, 100], from: 10), isEmpty);
      expect(e.active.length, 1);
    });

    test('criticalAlertKeepsHighestLevelUntilCleared', () {
      final e = engine();
      e.feed(coolantKey, [113, 113, 113]);
      e.feed(coolantKey, [107, 107, 107], from: 10);
      expect(e.active.first.level, AlertLevel.critical);
    });

    test('activeAlertTracksLatestValue', () {
      final e = engine();
      e.feed(coolantKey, [106, 106, 106]);
      e.feed(coolantKey, [108], from: 10);
      expect(e.active.first.value, 108);
    });

    test('reRaisesAfterClear', () {
      final e = engine();
      e.feed(coolantKey, [106, 106, 106]);
      e.feed(coolantKey, [90, 90, 90], from: 10);
      expect(e.active, isEmpty);
      final out = e.feed(coolantKey, [106, 106, 106], from: 20);
      expect(out.length, 1);
      expect(isRaised(out[0]), isTrue);
    });

    test('lowVoltageOnlyWhileEngineRunning', () {
      final e = engine();
      expect(
        e.feed(voltageKey, [12, 12, 12, 12], engine: EngineStatus.off),
        isEmpty,
      );
      expect(
        e.feed(
          voltageKey,
          [12, 12, 12, 12],
          engine: EngineStatus.unknown,
          from: 10,
        ),
        isEmpty,
      );
      final out = e.feed(voltageKey, [12.4, 12.4, 12.4], from: 20);
      expect(out.length, 1);
      expect(isRaised(out[0]), isTrue);
      expect(e.active.first.id, AlertDefaults.voltageRuleID);
    });

    test('highVoltageRaises', () {
      final e = engine();
      final out = e.feed(voltageKey, [15.2, 15.2, 15.2]);
      expect(out.length, 1);
      expect(isRaised(out[0]), isTrue);
      expect(e.active.first.level, AlertLevel.warning);
    });

    test('voltageBoundariesAreStrict', () {
      expect(engine(n: 1).feed(voltageKey, [13, 15, 14]), isEmpty);
    });

    test('voltageHysteresis', () {
      final e = engine();
      e.feed(voltageKey, [12.5, 12.5, 12.5]);
      expect(e.feed(voltageKey, [13.1, 13.1, 13.1, 13.1], from: 10), isEmpty);
      expect(e.active.length, 1);
      final out = e.feed(voltageKey, [13.3, 13.3, 13.3], from: 20);
      expect(out.length, 1);
      expect(isCleared(out[0]), isTrue);
    });

    test('engineStopClearsRunningOnlyAlertWithoutSample', () {
      final e = engine();
      e.feed(voltageKey, [12.5, 12.5, 12.5]);
      expect(e.engineChanged(EngineStatus.running), isEmpty);
      final out = e.engineChanged(EngineStatus.off);
      expect(out.length, 1);
      expect(isCleared(out[0]), isTrue);
      expect(e.active, isEmpty);
      expect(e.engineChanged(EngineStatus.off), isEmpty);
    });

    test('engineStopDoesNotClearCoolantAlert', () {
      final e = engine();
      e.feed(coolantKey, [113, 113, 113]);
      expect(e.engineChanged(EngineStatus.off), isEmpty);
      expect(e.active.length, 1);
    });

    test('sampleWithEngineOffClearsRunningOnlyAlert', () {
      final e = engine();
      e.feed(voltageKey, [12.5, 12.5, 12.5]);
      final out =
          e.evaluate(sample(voltageKey, 12.5, 10), engine: EngineStatus.off);
      expect(out.length, 1);
      expect(isCleared(out[0]), isTrue);
    });

    test('otherMetricsAreIgnoredAndNonFiniteIsIgnored', () {
      final e = engine(n: 1);
      expect(e.feed(rpmKey, [9000]), isEmpty);
      expect(e.feed(coolantKey, [double.nan, double.infinity]), isEmpty);
      expect(e.active, isEmpty);
    });

    test('consecutiveSamplesOfZeroOrNegativeBehavesAsOne', () {
      expect(engine(n: 0).feed(coolantKey, [106]).length, 1);
    });

    test('userEditedThresholds', () {
      final e = engine();
      final edited = coolantEdited(
        warnAbove: 95,
        critAbove: 100,
        isGenericDefault: false,
      );
      expect(e.update(settings: edited), isEmpty);
      expect(e.feed(coolantKey, [96, 96, 96]).length, 1);
      expect(e.active.first.level, AlertLevel.warning);
      expect(e.currentSettings.rules[0].warnAbove, 95);
    });

    test('editingThresholdsRestartsDebounce', () {
      final e = engine();
      e.feed(coolantKey, [106, 106]);
      e.update(settings: coolantEdited(warnAbove: 104, critAbove: 112));
      // The counter restarted, so this is sample 1.
      expect(e.feed(coolantKey, [106], from: 10), isEmpty);
    });

    test('removingARuleClearsItsAlert', () {
      final e = engine();
      e.feed(coolantKey, [113, 113, 113]);
      final out = e.update(
        settings: AlertSettings(
          rules: <ThresholdRule>[AlertDefaults.settings.rules[1]],
        ),
      );
      expect(out.length, 1);
      expect(isCleared(out[0]), isTrue);
      expect(e.active, isEmpty);
    });

    test('customMetricRule', () {
      final key = CustomMetric(newUuid());
      final e = AlertEngine(
        settings: AlertSettings(
          rules: <ThresholdRule>[
            ThresholdRule(
              id: newUuid(),
              metric: key,
              warnAbove: 50,
              critAbove: 80,
              hysteresis: 5,
            ),
          ],
          consecutiveSamples: 2,
        ),
      );
      expect(e.feed(key, [60]), isEmpty);
      expect(e.feed(key, [60], from: 5).length, 1);
      expect(e.active.first.metric, key);
      // 45 is the clear edge.
      expect(e.feed(key, [46, 46], from: 10), isEmpty);
      expect(e.feed(key, [45, 45], from: 20).length, 1);
    });

    test('levelAndBandHelpers', () {
      final r = AlertDefaults.settings.rules[0];
      expect(AlertEngine.level(100, rule: r), AlertLevel.none);
      expect(AlertEngine.level(106, rule: r), AlertLevel.warning);
      expect(AlertEngine.level(113, rule: r), AlertLevel.critical);
      expect(AlertEngine.isInsideClearBand(103, rule: r), isTrue);
      expect(AlertEngine.isInsideClearBand(103.5, rule: r), isFalse);
      final v = AlertDefaults.settings.rules[1];
      expect(AlertEngine.isInsideClearBand(14, rule: v), isTrue);
      expect(AlertEngine.isInsideClearBand(13.1, rule: v), isFalse);
      expect(AlertEngine.isInsideClearBand(14.9, rule: v), isFalse);
    });

    test('alertLevelOrdering', () {
      expect(AlertLevel.none.index, lessThan(AlertLevel.warning.index));
      expect(AlertLevel.warning.index, lessThan(AlertLevel.critical.index));
    });
  });

  group('RenotifyGateTests', () {
    final coolant = AlertRaised(alertFor(AlertDefaults.coolantRuleID));
    const cooldown = Duration(seconds: 300);

    test('firstRaiseNotifiesFlappingWithinCooldownDoesNot', () {
      final g = RenotifyGate(cooldown: cooldown);
      expect(g.shouldNotify(coolant, now: at(0)), isTrue);
      expect(g.shouldNotify(coolant, now: at(60)), isFalse);
      expect(g.shouldNotify(coolant, now: at(299)), isFalse);
      expect(g.shouldNotify(coolant, now: at(300)), isTrue);
    });

    test('escalationAlwaysNotifies', () {
      final g = RenotifyGate(cooldown: cooldown);
      expect(g.shouldNotify(coolant, now: at(0)), isTrue);
      expect(
        g.shouldNotify(AlertEscalated(coolant.alert), now: at(10)),
        isTrue,
      );
      // The escalation restarted the cooldown.
      expect(g.shouldNotify(coolant, now: at(20)), isFalse);
    });

    test('clearedNeverNotifiesAndRulesAreIndependent', () {
      final g = RenotifyGate(cooldown: cooldown);
      expect(
        g.shouldNotify(
          const AlertCleared(AlertDefaults.coolantRuleID),
          now: at(0),
        ),
        isFalse,
      );
      expect(g.shouldNotify(coolant, now: at(1)), isTrue);
      expect(
        g.shouldNotify(
          AlertRaised(alertFor(AlertDefaults.voltageRuleID)),
          now: at(2),
        ),
        isTrue,
      );
    });
  });
}
