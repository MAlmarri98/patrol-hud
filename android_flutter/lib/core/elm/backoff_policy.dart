// backoff_policy.dart. Growing retry delay with jitter (Swift: ELM327/BackoffPolicy.swift).

import 'dart:math' as math;

import '../pid/core_types.dart';

class BackoffPolicy {
  BackoffPolicy({
    this.base = const Duration(seconds: 1),
    this.max = const Duration(seconds: 60),
    this.jitter = 0.2,
  });

  final Duration base;
  final Duration max;

  /// Fraction, 0.2 = plus or minus 20 %.
  final double jitter;

  int _attempt = 0;
  final math.Random _random = math.Random();

  Duration nextDelay() {
    final exponent = math.min(_attempt, 30);
    _attempt += 1;
    final limit = max.timeInterval;
    final capped = math.min(base.timeInterval * math.pow(2, exponent).toDouble(), limit);
    final factor = 1 - jitter + _random.nextDouble() * 2 * jitter;
    final seconds = math.min(math.max(capped * factor, 0.0), limit);
    return durationFromSeconds(seconds);
  }

  void reset() => _attempt = 0;
}
