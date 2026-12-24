// Port of TestSupport.swift (vehicle part).
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:app/core/vehicle/alerts.dart';

final DateTime t0 =
    DateTime.fromMillisecondsSinceEpoch(1800000000000, isUtc: true);

DateTime at(double seconds) => t0.addingTimeInterval(seconds);

const MetricKey rpmKey = StandardMetric(MetricID.rpm);
const MetricKey speedKey = StandardMetric(MetricID.speed);
const MetricKey coolantKey = StandardMetric(MetricID.coolant);
const MetricKey voltageKey = StandardMetric(MetricID.voltage);

Sample sample(MetricKey key, double value, double seconds) =>
    Sample(key, value, at(seconds));

VehicleSnapshot snapshot({
  double? coolant,
  double? voltage,
  EngineStatus engine = EngineStatus.running,
  ConnectionStatus connection = ConnectionStatus.polling,
  List<ActiveAlert> alerts = const <ActiveAlert>[],
  double now = 0,
}) {
  var maxAlert = AlertLevel.none;
  for (final ActiveAlert a in alerts) {
    if (a.level.index > maxAlert.index) maxAlert = a.level;
  }
  return VehicleSnapshot(
    readings: <MetricKey, Reading>{
      if (coolant != null)
        coolantKey: Reading(
          value: coolant,
          date: at(now),
          status: ReadingStatus.fresh,
        ),
      if (voltage != null)
        voltageKey: Reading(
          value: voltage,
          date: at(now),
          status: ReadingStatus.fresh,
        ),
    },
    engine: engine,
    connection: connection,
    alerts: alerts,
    maxAlert: maxAlert,
    updated: at(now),
  );
}

bool isRaised(AlertTransition t) => t is AlertRaised;
bool isEscalated(AlertTransition t) => t is AlertEscalated;
bool isCleared(AlertTransition t) => t is AlertCleared;

extension AlertFeeding on AlertEngine {
  /// Feeds [values] as one-second samples; returns every transition.
  List<AlertTransition> feed(
    MetricKey key,
    List<double> values, {
    EngineStatus engine = EngineStatus.running,
    double from = 0,
  }) {
    final List<AlertTransition> out = <AlertTransition>[];
    for (var i = 0; i < values.length; i++) {
      out.addAll(evaluate(sample(key, values[i], from + i), engine: engine));
    }
    return out;
  }
}
