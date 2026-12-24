import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/interfaces.dart';

/// Milestone 1: tells the screens what the vehicle speed is and why there is no limit yet.
/// The map lookups arrive in milestone 2; until then no limit is ever shown and no GPS is used.
class SpeedLimitService extends ChangeNotifier implements SpeedLimitController {
  SpeedLimitService({required LocationSource location}) : _location = location;

  final LocationSource _location;

  bool _sessionRunning = false;
  bool _dashboardVisible = false;
  bool _diagnosticsVisible = false;
  bool _enabled = true;
  bool _isDemo = false;
  int _toleranceKmh = 5;
  double? _vehicleSpeed;
  LocationPermission _permission = LocationPermission.notAsked;
  SpeedLimitStatus _status = const SpeedLimitStatus();
  bool _disposed = false;

  @override
  double? get limitKmh => null;

  @override
  bool get limitIsApproximate => false;

  @override
  double? get gpsSpeedKmh => null;

  @override
  double? get courseDegrees => null;

  @override
  bool get isOver => false;

  @override
  GPSSpeedFix? get gpsFix => null;

  @override
  SpeedLimitStatus get status => _status;

  @override
  void setContext({
    required bool sessionRunning,
    required bool dashboardVisible,
    required bool enabled,
    required int toleranceKmh,
    required bool isDemo,
  }) {
    _sessionRunning = sessionRunning;
    _dashboardVisible = dashboardVisible;
    _enabled = enabled;
    _toleranceKmh = toleranceKmh;
    _isDemo = isDemo;
    _update();
  }

  @override
  void setDiagnosticsVisible(
    bool visible, {
    required bool sessionRunning,
    required bool enabled,
    required int toleranceKmh,
    required bool isDemo,
  }) {
    _diagnosticsVisible = visible;
    _sessionRunning = sessionRunning;
    _enabled = enabled;
    _toleranceKmh = toleranceKmh;
    _isDemo = isDemo;
    if (visible) unawaited(_readPermission());
    _update();
  }

  @override
  void updateVehicleSpeed(
    double? kmh, {
    required bool enabled,
    required int toleranceKmh,
  }) {
    _vehicleSpeed = kmh;
    _enabled = enabled;
    _toleranceKmh = toleranceKmh;
    _update();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _readPermission() async {
    try {
      final LocationPermission permission = await _location.permission();
      if (_disposed) return;
      _permission = permission;
      _update();
    } on Object {
      // Stays "not asked": the status screen only shows what is known.
    }
  }

  SpeedLimitInactiveReason? get _inactiveReason {
    if (!_enabled) return SpeedLimitInactiveReason.settingOff;
    if (!_sessionRunning) return SpeedLimitInactiveReason.noSession;
    if (!_dashboardVisible && !_diagnosticsVisible) return SpeedLimitInactiveReason.notVisible;
    if (_permission == LocationPermission.denied) return SpeedLimitInactiveReason.locationDenied;
    return null;
  }

  void _update() {
    final double? speed = _vehicleSpeed;
    final SpeedLimitStatus next = SpeedLimitStatus(
      enabled: _enabled,
      toleranceKmh: _toleranceKmh,
      inactiveReason: _inactiveReason,
      isDemo: _isDemo,
      permission: _permission,
      speedKmh: speed,
      speedSource: speed == null ? null : 'vehicle',
    );
    if (next == _status) return;
    _status = next;
    notifyListeners();
  }
}
