// orientation_controller.dart. Port of OrientationController.swift: applies the Dashboard screen direction.
// The rules are in core/vehicle/dashboard_orientation.dart.
//
// Android differences:
//  - There is no one-time request: the requested directions are allowed alone, and once the screen shows one of
//    them (or after the 1 s check) the full set is allowed.
//  - The direction of the device itself is not known, so it counts as upright.
//  - `sidewaysEnabled` is false until the sideways Dashboard exists on Android: choices are saved, the screen
//    stays upright and no notice is shown.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/interfaces.dart';
import '../../core/vehicle/dashboard_orientation.dart';

/// Why the plan is applied: decides what a success or a refusal shows.
enum _Cause { choice, turnRound, system }

class OrientationController extends ChangeNotifier implements OrientationControl {
  OrientationController({
    required ScreenRotation rotation,
    required TimeSource time,
    required DashboardOrientation Function() read,
    required void Function(DashboardOrientation value) write,
    this.sidewaysEnabled = false,
  })  : _rotation = rotation,
        _time = time,
        _read = read,
        _write = write,
        _lastWorking = read() {
    _changes = _rotation.changes.listen(_onTurned);
  }

  static const Duration _checkAfter = Duration(seconds: 1);
  static const Duration _offerTime = Duration(seconds: 6);
  static const Duration _refusedTime = Duration(seconds: 4);

  final bool sidewaysEnabled;
  final ScreenRotation _rotation;
  final TimeSource _time;
  final DashboardOrientation Function() _read;
  final void Function(DashboardOrientation value) _write;
  late final StreamSubscription<ScreenOrientation> _changes;

  /// Put back when the system refuses a choice.
  DashboardOrientation _lastWorking;
  OrientationNotice? _notice;
  bool _isDashboardActive = true;
  bool _appliedOnce = false;

  /// Narrow directions were applied and the screen has not yet been handed back to the phone's own direction.
  bool _releasing = false;

  /// The request that waits for the screen to turn.
  ({OrientationPlan plan, _Cause cause})? _pending;
  CancelToken? _check;
  CancelToken? _noticeTimer;

  @override
  OrientationNotice? get notice => _notice;

  @override
  ScreenOrientation get actual => _rotation.actual;

  @override
  void choose(DashboardOrientationMode mode) {
    _save(_read().choosing(mode));
    if (!_isDashboardActive) return;
    _setNotice(null);
    _apply(_Cause.choice);
  }

  @override
  void turnRound() {
    // Off the Dashboard the screen may show another side, so the saved one is turned.
    _save(_read().turnedRound(from: _isDashboardActive ? _rotation.actual : null));
    if (!_isDashboardActive) return;
    _setNotice(null);
    _apply(_Cause.turnRound);
  }

  /// The first call also applies the saved direction.
  @override
  void setDashboardActive(bool active) {
    if (active == _isDashboardActive && _appliedOnce) return;
    _isDashboardActive = active;
    if (!active) _setNotice(null);
    _apply(_Cause.system);
  }

  @override
  void dismissNotice() => _setNotice(null);

  @override
  void dispose() {
    _cancelCheck();
    _noticeTimer?.cancel();
    _noticeTimer = null;
    unawaited(_changes.cancel());
    super.dispose();
  }

  /// [requesting] false: only the allowed directions, used to put a setting back without a second refusal.
  void _apply(_Cause cause, {bool requesting = true}) {
    _cancelCheck();
    _appliedOnce = true;
    if (!sidewaysEnabled) return;
    final OrientationPlan plan = OrientationPlan.make(
      _read(),
      dashboardActive: _isDashboardActive,
      actual: _rotation.actual,
      deviceIsSideways: false,
      releasing: _releasing,
    );
    final Set<ScreenOrientation>? request = plan.request;
    if (!_allowsAll(plan)) {
      _releasing = true;
    } else if (request == null) {
      _releasing = false;
    }
    if (!requesting || request == null) {
      _allow(plan.allowed);
      if (requesting) _succeeded(cause);
      return;
    }
    _pending = (plan: plan, cause: cause);
    _allow(request);
    unawaited(_verifyLater());
  }

  Future<void> _verifyLater() async {
    final CancelToken token = CancelToken();
    _check = token;
    try {
      await _time.sleep(_checkAfter, cancel: token);
    } on CancelledException {
      return;
    }
    if (identical(_check, token)) _verify();
  }

  void _onTurned(ScreenOrientation now) {
    if (_pending?.plan.request?.contains(now) ?? false) _verify();
    notifyListeners();
  }

  void _verify() {
    final ({OrientationPlan plan, _Cause cause})? pending = _pending;
    _cancelCheck();
    if (pending == null) return;
    final OrientationPlan plan = pending.plan;
    final ScreenOrientation actual = _rotation.actual;
    final bool isNarrow = !_allowsAll(plan);
    if ((plan.request?.contains(actual) ?? false) || (isNarrow && plan.allowed.contains(actual))) {
      if (!isNarrow) _releasing = false;
      _allow(plan.allowed);
      _succeeded(pending.cause);
    } else if (pending.cause != _Cause.system && _isDashboardActive) {
      _save(_lastWorking);
      _apply(_Cause.system, requesting: false);
      _setNotice(OrientationNotice.refused);
    } else {
      _allow(plan.allowed);
    }
  }

  void _succeeded(_Cause cause) {
    if (!_isDashboardActive) return;
    _lastWorking = _read();
    if (cause == _Cause.choice && _lastWorking.mode == DashboardOrientationMode.sideways) {
      _setNotice(OrientationNotice.offerTurnRound);
    }
  }

  void _cancelCheck() {
    _check?.cancel();
    _check = null;
    _pending = null;
  }

  void _save(DashboardOrientation value) {
    if (value != _read()) _write(value);
  }

  void _allow(Set<ScreenOrientation> allowed) => unawaited(_send(allowed));

  Future<void> _send(Set<ScreenOrientation> allowed) async {
    try {
      await _rotation.setAllowed(allowed);
    } on Exception {
      // The check after 1 s decides.
    }
  }

  void _setNotice(OrientationNotice? next) {
    _noticeTimer?.cancel();
    _noticeTimer = null;
    if (_notice != next) {
      _notice = next;
      notifyListeners();
    }
    if (next == null) return;
    final CancelToken token = CancelToken();
    _noticeTimer = token;
    unawaited(_clearNotice(after: next == OrientationNotice.refused ? _refusedTime : _offerTime, token: token));
  }

  Future<void> _clearNotice({required Duration after, required CancelToken token}) async {
    try {
      await _time.sleep(after, cancel: token);
    } on CancelledException {
      return;
    }
    if (identical(_noticeTimer, token)) _setNotice(null);
  }

  static bool _allowsAll(OrientationPlan plan) =>
      plan.allowed.contains(ScreenOrientation.portrait) &&
      plan.allowed.any((ScreenOrientation o) => o.isLandscape);
}
