// Port of Alerts.swift. Threshold rules, debounce and hysteresis. The data
// types live in interfaces.dart.
import '../interfaces.dart';
import '../pid/core_types.dart';

/// Default rules. Generic defaults, not Nissan specifications.
abstract final class AlertDefaults {
  /// Stable rule ids so saved settings and active alerts stay matched.
  static const String coolantRuleID = '00000000-0000-0000-0000-0000000000C1';
  static const String voltageRuleID = '00000000-0000-0000-0000-0000000000B1';

  static const AlertSettings settings = AlertSettings(
    rules: <ThresholdRule>[
      ThresholdRule(
        id: coolantRuleID,
        metric: StandardMetric(MetricID.coolant),
        warnAbove: 105,
        critAbove: 112,
        hysteresis: 2,
        isGenericDefault: true,
      ),
      ThresholdRule(
        id: voltageRuleID,
        metric: StandardMetric(MetricID.voltage),
        warnAbove: 15,
        warnBelow: 13,
        requiresEngineRunning: true,
        hysteresis: 0.2,
        isGenericDefault: true,
      ),
    ],
  );
}

class _Counters {
  /// Samples in a row at warning level or worse.
  int beyondWarn = 0;

  /// Samples in a row at critical level.
  int beyondCrit = 0;

  /// Samples in a row inside the clear band.
  int inside = 0;
}

class AlertEngine {
  AlertEngine({required AlertSettings settings}) : _settings = settings;

  AlertSettings _settings;
  final Map<String, ActiveAlert> _active = <String, ActiveAlert>{};
  final Map<String, _Counters> _counters = <String, _Counters>{};

  AlertSettings get currentSettings => _settings;

  /// Applies edited thresholds. Alerts of removed rules clear; counters of
  /// changed rules restart. Alerts of changed rules stay active until the new
  /// thresholds clear them.
  List<AlertTransition> update({required AlertSettings settings}) {
    final Map<String, ThresholdRule> oldByID = _byID(_settings.rules);
    final Map<String, ThresholdRule> newByID = _byID(settings.rules);
    _settings = settings;
    final List<AlertTransition> out = <AlertTransition>[];
    for (final ActiveAlert alert in active) {
      if (newByID.containsKey(alert.id)) continue;
      _active.remove(alert.id);
      out.add(AlertCleared(alert.id));
    }
    _counters.removeWhere((String id, _Counters _) {
      final ThresholdRule? rule = newByID[id];
      return rule == null || rule != oldByID[id];
    });
    return out;
  }

  /// Engine status changed without a sample: clears running-only alerts once
  /// the engine is not running.
  List<AlertTransition> engineChanged(EngineStatus engine) {
    final List<AlertTransition> out = <AlertTransition>[];
    if (engine == EngineStatus.running) return out;
    for (final ThresholdRule rule in _settings.rules) {
      if (rule.requiresEngineRunning) _dropRule(rule.id, out);
    }
    return out;
  }

  /// N samples in a row beyond a threshold raise; N samples inside clear. A
  /// warning escalates after N critical samples. An active alert keeps its
  /// highest level until it clears.
  List<AlertTransition> evaluate(Sample s, {required EngineStatus engine}) {
    final List<AlertTransition> out = <AlertTransition>[];
    if (!s.value.isFinite) return out;
    final int n =
        _settings.consecutiveSamples < 1 ? 1 : _settings.consecutiveSamples;
    for (final ThresholdRule rule in _settings.rules) {
      if (rule.metric != s.key) continue;
      if (rule.requiresEngineRunning && engine != EngineStatus.running) {
        _dropRule(rule.id, out);
        continue;
      }
      final _Counters c = _counters.putIfAbsent(rule.id, _Counters.new);
      final AlertLevel now = level(s.value, rule: rule);
      c.beyondWarn =
          now.index >= AlertLevel.warning.index ? c.beyondWarn + 1 : 0;
      c.beyondCrit = now == AlertLevel.critical ? c.beyondCrit + 1 : 0;
      c.inside = isInsideClearBand(s.value, rule: rule) ? c.inside + 1 : 0;

      final ActiveAlert? current = _active[rule.id];
      if (current != null) {
        if (c.inside >= n) {
          _active.remove(rule.id);
          _counters[rule.id] = _Counters();
          out.add(AlertCleared(rule.id));
          continue;
        }
        final bool escalates =
            current.level != AlertLevel.critical && c.beyondCrit >= n;
        final ActiveAlert changed = ActiveAlert(
          id: current.id,
          metric: current.metric,
          level: escalates ? AlertLevel.critical : current.level,
          value: s.value,
          since: current.since,
        );
        _active[rule.id] = changed;
        if (escalates) out.add(AlertEscalated(changed));
      } else if (c.beyondWarn >= n) {
        final ActiveAlert alert = ActiveAlert(
          id: rule.id,
          metric: rule.metric,
          level: c.beyondCrit >= n ? AlertLevel.critical : AlertLevel.warning,
          value: s.value,
          since: s.date,
        );
        _active[rule.id] = alert;
        c.inside = 0;
        out.add(AlertRaised(alert));
      }
    }
    return out;
  }

  /// Oldest first.
  List<ActiveAlert> get active => _active.values.toList()
    ..sort((ActiveAlert a, ActiveAlert b) => a.since.compareTo(b.since));

  AlertLevel get maxLevel {
    var out = AlertLevel.none;
    for (final ActiveAlert a in _active.values) {
      if (a.level.index > out.index) out = a.level;
    }
    return out;
  }

  /// Level of one value against a rule, without debounce.
  static AlertLevel level(double v, {required ThresholdRule rule}) {
    final double? critAbove = rule.critAbove;
    final double? critBelow = rule.critBelow;
    final double? warnAbove = rule.warnAbove;
    final double? warnBelow = rule.warnBelow;
    if (critAbove != null && v > critAbove) return AlertLevel.critical;
    if (critBelow != null && v < critBelow) return AlertLevel.critical;
    if (warnAbove != null && v > warnAbove) return AlertLevel.warning;
    if (warnBelow != null && v < warnBelow) return AlertLevel.warning;
    return AlertLevel.none;
  }

  /// True when [v] is at least the hysteresis inside every threshold.
  static bool isInsideClearBand(double v, {required ThresholdRule rule}) {
    final double h = rule.hysteresis > 0 ? rule.hysteresis : 0;
    for (final double? above in <double?>[rule.warnAbove, rule.critAbove]) {
      if (above != null && v > above - h) return false;
    }
    for (final double? below in <double?>[rule.warnBelow, rule.critBelow]) {
      if (below != null && v < below + h) return false;
    }
    return true;
  }

  void _dropRule(String id, List<AlertTransition> out) {
    _counters.remove(id);
    if (_active.remove(id) != null) out.add(AlertCleared(id));
  }

  /// The first rule wins when an id appears twice.
  static Map<String, ThresholdRule> _byID(List<ThresholdRule> rules) {
    final Map<String, ThresholdRule> out = <String, ThresholdRule>{};
    for (final ThresholdRule rule in rules) {
      out.putIfAbsent(rule.id, () => rule);
    }
    return out;
  }
}

/// Cooldown for user notifications. A raised alert notifies unless the same
/// rule notified within the cooldown, an escalated one always, a cleared one
/// never.
class RenotifyGate {
  RenotifyGate({required this.cooldown});

  final Duration cooldown;
  final Map<String, DateTime> _lastNotified = <String, DateTime>{};

  bool shouldNotify(AlertTransition t, {required DateTime now}) {
    switch (t) {
      case AlertCleared():
        return false;
      case AlertEscalated(:final alert):
        _lastNotified[alert.id] = now;
        return true;
      case AlertRaised(:final alert):
        final DateTime? last = _lastNotified[alert.id];
        if (last != null) {
          final double elapsed = now.timeIntervalSince(last);
          if (elapsed >= 0 && elapsed < cooldown.timeInterval) return false;
        }
        _lastNotified[alert.id] = now;
        return true;
    }
  }
}
