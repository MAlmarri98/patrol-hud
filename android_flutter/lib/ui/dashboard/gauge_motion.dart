import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';

import '../../app/app_scope.dart';
import '../../core/interfaces.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import '../kit/needle_smoother.dart';

/// Moves a gauge towards its target on the frame clock.
class GaugeDriver {
  GaugeDriver({required double timeConstant})
      : _smoother = NeedleSmoother(timeConstant: timeConstant);

  final NeedleSmoother _smoother;
  DateTime? _last;

  /// The fraction to draw. Null when there is nothing to show.
  double? fraction({
    required double? target,
    required DateTime now,
    required bool reduceMotion,
    SweepFrame? sweep,
  }) {
    final last = _last;
    _last = now;
    final dt = last == null
        ? 0.0
        : (now.difference(last).inMicroseconds / 1e6).clamp(0.0, 0.1).toDouble();
    final v = _smoother.step(target, dt, reduceMotion);
    return sweep?.fraction ?? v;
  }
}

/// The highest value of the last seconds, then a slow fall back to the live value.
class PeakTracker {
  static const double holdSeconds = 5;
  static const double decayPerSecond = 400;

  double? get peak => _peak;
  double? _peak;
  DateTime? _stamp;
  DateTime? _last;

  void reset() {
    _peak = null;
    _stamp = null;
    _last = null;
  }

  void update({
    required double? live,
    required DateTime now,
    required bool reduceMotion,
  }) {
    if (live == null || !live.isFinite) {
      reset();
      return;
    }
    final last = _last;
    _last = now;
    final dt = last == null
        ? 0.0
        : (now.difference(last).inMicroseconds / 1e6).clamp(0.0, 0.1).toDouble();
    final p = _peak;
    final stamp = _stamp;
    if (p == null || stamp == null || live >= p) {
      _peak = live;
      _stamp = now;
      return;
    }
    if (now.difference(stamp).inMicroseconds / 1e6 <= holdSeconds) return;
    if (reduceMotion) {
      _peak = live;
      _stamp = now;
    } else {
      _peak = math.max(live, p - decayPerSecond * dt);
    }
  }
}

/// One moment of the startup sweep.
class SweepFrame {
  const SweepFrame({
    this.fraction,
    required this.tickOpacity,
    this.isRising = false,
  });

  /// Replaces the live fraction. Null keeps the live one.
  final double? fraction;
  final double tickOpacity;
  final bool isRising;
}

/// The gauges go up to the end and back once per app launch.
class SweepClock {
  const SweepClock(this.start);

  final DateTime start;

  static const double totalDuration = 2.2;

  static bool get hasPlayed => _hasPlayed;
  static bool _hasPlayed = false;
  static void markPlayed() => _hasPlayed = true;

  /// Null once the sweep is over.
  SweepFrame? frame({
    required DateTime at,
    required double delay,
    required bool reduceMotion,
  }) {
    final elapsed = at.difference(start).inMicroseconds / 1e6;
    if (reduceMotion) {
      return elapsed < 0.3
          ? SweepFrame(tickOpacity: math.max(0.0, elapsed / 0.3))
          : null;
    }
    final t = elapsed - delay;
    final ticks = (elapsed / 0.3).clamp(0.0, 1.0).toDouble();
    if (t < 0) {
      return SweepFrame(fraction: 0, tickOpacity: ticks, isRising: true);
    }
    if (t < 0.9) {
      return SweepFrame(
        fraction: 1 - math.pow(1 - t / 0.9, 3).toDouble(),
        tickOpacity: ticks,
        isRising: true,
      );
    }
    if (t < 1.0) return const SweepFrame(fraction: 1, tickOpacity: 1);
    if (t < 1.7) {
      final u = (t - 1.0) / 0.7;
      return SweepFrame(fraction: 1 - u * u * (3 - 2 * u), tickOpacity: 1);
    }
    return null;
  }
}

/// Hands the running sweep to the gauges. Null when there is none.
class SweepScope extends InheritedWidget {
  const SweepScope({super.key, required this.clock, required super.child});

  final SweepClock? clock;

  static SweepClock? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SweepScope>()?.clock;

  @override
  bool updateShouldNotify(SweepScope oldWidget) =>
      !identical(oldWidget.clock, clock);
}

/// A frozen snapshot that the gauges show instead of the live one, while the page is moving.
class HeldSnapshotScope extends InheritedWidget {
  const HeldSnapshotScope(
      {super.key, required this.snapshot, required super.child});

  final VehicleSnapshot? snapshot;

  static VehicleSnapshot? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<HeldSnapshotScope>()
      ?.snapshot;

  @override
  bool updateShouldNotify(HeldSnapshotScope oldWidget) =>
      !identical(oldWidget.snapshot, snapshot);
}

/// Base for gauges that move on the frame clock.
///
/// [onFrame] runs on every frame and writes to value notifiers, which repaint only when their value
/// changed. The ticker stops by itself in hidden tabs, and here while a held snapshot is shown.
abstract class GaugeTickerState<T extends StatefulWidget> extends State<T>
    with SingleTickerProviderStateMixin<T> {
  Ticker? _ticker;
  bool _isPrimed = false;

  bool reduceMotion = false;
  SweepClock? sweepClock;

  /// Must not call setState.
  void onFrame(DateTime now, VehicleSnapshot snapshot);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((_) => _tick());
  }

  /// Subclasses that read more inherited values do so before calling super.
  @override
  @mustCallSuper
  void didChangeDependencies() {
    super.didChangeDependencies();
    reduceMotion = HUDTheme.reduceMotion(context);
    sweepClock = SweepScope.of(context);
    final held = HeldSnapshotScope.of(context);
    if (!_isPrimed) {
      // First picture, before anything listens.
      _isPrimed = true;
      final app = AppScope.read(context);
      onFrame(app.services.time.now(), held ?? app.snapshot);
    }
    final ticker = _ticker;
    if (ticker == null) return;
    if (held != null && ticker.isActive) {
      ticker.stop();
    } else if (held == null && !ticker.isActive) {
      unawaited(ticker.start());
    }
  }

  void _tick() {
    if (!mounted) return;
    final app = AppScope.read(context);
    onFrame(app.services.time.now(), app.snapshot);
  }

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }
}
