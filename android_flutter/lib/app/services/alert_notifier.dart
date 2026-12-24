// alert_notifier.dart. Notification, sound and vibration when an alert is raised or gets worse
// (Swift: AlertNotifier.swift). The native side is AlertsChannel.kt.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/interfaces.dart';
import '../../core/vehicle/alerts.dart';
import 'permission_gate.dart';

class InactiveAlertNotifier implements AlertNotifications {
  const InactiveAlertNotifier();

  @override
  Future<void> requestPermission() async {}

  @override
  void configure({required Duration cooldown}) {}

  @override
  void publish(VehicleSnapshot snapshot, List<AlertTransition> transitions) {}
}

class AlertPost extends Value {
  const AlertPost({
    required this.id,
    required this.title,
    required this.body,
    required this.critical,
  });

  final String id;
  final String title;
  final String body;
  final bool critical;

  @override
  List<Object?> get props => [id, title, body, critical];
}

class AlertNotifier implements AlertNotifications {
  /// [post] replaces the native side in tests.
  AlertNotifier({required this.time, Future<void> Function(AlertPost)? post})
      : _post = post ?? _postNative;

  static const MethodChannel _methods = MethodChannel('patrolhud/alerts');

  final TimeSource time;
  final Future<void> Function(AlertPost) _post;
  RenotifyGate _gate = RenotifyGate(cooldown: const Duration(seconds: 300));

  /// Called on the first session start. Without permission the sound still plays.
  @override
  Future<void> requestPermission() async {
    try {
      await PermissionGate.run(() => Permission.notification.request());
    } on Exception {
      // Alerts stay on the screen.
    }
  }

  @override
  void configure({required Duration cooldown}) =>
      _gate = RenotifyGate(cooldown: cooldown);

  @override
  void publish(VehicleSnapshot snapshot, List<AlertTransition> transitions) {
    final now = time.now();
    for (final transition in transitions) {
      if (!_gate.shouldNotify(transition, now: now)) continue;
      switch (transition) {
        case AlertRaised(:final alert) || AlertEscalated(:final alert):
          unawaited(_post(contentOf(alert)));
        case AlertCleared():
          break;
      }
    }
  }

  static AlertPost contentOf(ActiveAlert alert) {
    final critical = alert.level == AlertLevel.critical;
    final name = label(alert.metric);
    return AlertPost(
      id: 'alert-${alert.id}',
      title: '${critical ? 'CRITICAL' : 'Warning'}: $name',
      body: '$name ${valueText(alert.metric, alert.value)}',
      critical: critical,
    );
  }

  static String label(MetricKey key) => switch (key) {
        CustomMetric() => 'Custom PID',
        StandardMetric(:final id) => switch (id) {
            MetricID.rpm => 'RPM',
            MetricID.coolant => 'Coolant',
            MetricID.speed => 'Speed',
            MetricID.voltage => 'Voltage',
            MetricID.load => 'Engine load',
            MetricID.intakeTemp => 'Intake air',
            MetricID.throttle => 'Throttle',
            MetricID.maf => 'MAF',
            MetricID.timing => 'Timing',
            MetricID.stft1 => 'Short fuel trim',
            MetricID.ltft1 => 'Long fuel trim',
            MetricID.oilTemp => 'Oil temperature',
            MetricID.boost => 'Boost',
            MetricID.baro => 'Barometric pressure',
          },
      };

  static String valueText(MetricKey key, double v) => switch (key) {
        CustomMetric() => v.toStringAsFixed(1),
        StandardMetric(:final id) => switch (id) {
            MetricID.rpm => '${v.toStringAsFixed(0)} rpm',
            MetricID.coolant ||
            MetricID.intakeTemp ||
            MetricID.oilTemp =>
              '${v.toStringAsFixed(0)} °C',
            MetricID.speed => '${v.toStringAsFixed(0)} km/h',
            MetricID.voltage => '${v.toStringAsFixed(1)} V',
            MetricID.load ||
            MetricID.throttle ||
            MetricID.stft1 ||
            MetricID.ltft1 =>
              '${v.toStringAsFixed(0)} %',
            MetricID.maf => '${v.toStringAsFixed(1)} g/s',
            MetricID.timing => '${v.toStringAsFixed(1)} °',
            MetricID.boost => '${v.toStringAsFixed(2)} bar',
            MetricID.baro => '${v.toStringAsFixed(0)} kPa',
          },
      };

  static Future<void> _postNative(AlertPost post) async {
    try {
      await _methods.invokeMethod<void>('post', <String, Object?>{
        'id': post.id,
        'title': post.title,
        'body': post.body,
        'critical': post.critical,
      });
    } on PlatformException {
      // The alert is on the screen.
    } on MissingPluginException {
      // The alert is on the screen.
    }
  }
}
