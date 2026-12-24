// alert_notifier.dart. Alert sounds and notifications. Milestone 1: alerts show on screen only.

import '../../core/interfaces.dart';

class InactiveAlertNotifier implements AlertNotifications {
  const InactiveAlertNotifier();

  @override
  Future<void> requestPermission() async {}

  @override
  void configure({required Duration cooldown}) {}

  @override
  void publish(VehicleSnapshot snapshot, List<AlertTransition> transitions) {}
}
