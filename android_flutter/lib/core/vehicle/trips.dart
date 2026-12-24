// trips.dart. Port of Trips.swift. Automatic trip recording: starts after the engine has run for 10 s,
// ends 60 s after it stops. One row per second with the last value of each metric. The trip types are in
// interfaces.dart.

import 'dart:collection';
import 'dart:math' as math;

import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:app/core/vehicle/fuel_economy.dart';

sealed class TripEvent {
  const TripEvent();
}

class TripStarted extends TripEvent {
  const TripStarted(this.id);

  final String id;
}

class TripEnded extends TripEvent {
  const TripEnded(this.trip);

  final Trip trip;
}

class TripRecorder {
  TripRecorder();

  static const Duration startAfter = Duration(seconds: 10);
  static const Duration endAfter = Duration(seconds: 60);

  /// Seconds. Speed samples further apart are not integrated to a distance.
  static const double maxSpeedGap = 5;

  String? _id;
  DateTime? _start;
  List<TripRow> _rows = <TripRow>[];
  DateTime? _runningSince;
  DateTime? _notRunningSince;

  /// Samples received before the trip starts or while the engine is not running.
  List<Sample> _held = <Sample>[];
  int? _pendingSecond;
  Map<MetricKey, double> _pendingValues = <MetricKey, double>{};
  double? _maxRPM;
  double? _maxCoolant;
  double? _minVoltage;
  double? _distanceKm;
  Sample? _lastSpeed;
  double? _fuelLiters;
  double _fuelKm = 0;

  /// The trip being recorded (rows finished so far, a live view), or null.
  Trip? get currentTrip {
    final String? id = _id;
    final DateTime? start = _start;
    if (id == null || start == null) return null;
    return Trip(id: id, start: start, rows: UnmodifiableListView<TripRow>(_rows));
  }

  /// Feeds one sample. Non-finite values are ignored but still count as a tick.
  TripEvent? apply(Sample s, {required EngineStatus engine, required DateTime now}) {
    final TripEvent? event = tick(engine: engine, now: now);
    if (!s.value.isFinite) return event;
    if (event is TripEnded) return event; // The sample belongs to no trip.
    final bool running = engine == EngineStatus.running;
    if (_id != null && running) {
      _commitHeld();
      _record(s);
    } else if (_id != null || running) {
      _held.add(s);
    }
    return event;
  }

  /// Call about once a second, also while no samples arrive.
  TripEvent? tick({required EngineStatus engine, required DateTime now}) {
    if (engine == EngineStatus.running) {
      _notRunningSince = null;
      final DateTime since = _runningSince ??= now;
      if (_id == null) {
        if (now.difference(since) < startAfter) return null;
        final String id = newUuid();
        _id = id;
        _start = since;
        _commitHeld();
        return TripStarted(id);
      }
      _commitHeld();
      return null;
    }
    _runningSince = null;
    if (_id == null) {
      _held.clear();
      _fuelLiters = null;
      _fuelKm = 0;
      return null;
    }
    final DateTime since = _notRunningSince ??= now;
    if (now.difference(since) < endAfter) return null;
    _held.clear();
    final Trip? trip = _finish(since);
    return trip == null ? null : TripEnded(trip);
  }

  /// Fuel and distance from the fuel tracker; counted only while the engine runs.
  void addFuel({required double liters, required double km}) {
    if (_runningSince == null || !liters.isFinite || !km.isFinite) return;
    _fuelLiters = (_fuelLiters ?? 0) + math.max(0.0, liters);
    _fuelKm += math.max(0.0, km);
  }

  /// Ends the trip now. Null when none is being recorded.
  Trip? forceEnd({required DateTime now}) {
    if (_id == null) {
      _resetAll();
      return null;
    }
    _commitHeld();
    return _finish(now);
  }

  void _commitHeld() {
    if (_held.isEmpty) return;
    final List<Sample> samples = _held;
    _held = <Sample>[];
    // List.sort is not stable: the arrival order decides between equal dates.
    final List<int> order = List<int>.generate(samples.length, (int i) => i)
      ..sort((int a, int b) {
        final int byDate = samples[a].date.compareTo(samples[b].date);
        return byDate != 0 ? byDate : a.compareTo(b);
      });
    for (final int i in order) {
      _record(samples[i]);
    }
  }

  void _record(Sample s) {
    final int second = (s.date.microsecondsSinceEpoch / 1000000).floor();
    final int? pending = _pendingSecond;
    if (pending != null && pending != second) {
      // Out of order across a row boundary: dropped, so the rows stay ordered.
      if (second < pending) return;
      _flushPending();
    }
    _pendingSecond = second;
    _pendingValues[s.key] = s.value;

    final MetricKey key = s.key;
    if (key is! StandardMetric) return;
    switch (key.id) {
      case MetricID.rpm:
        _maxRPM = math.max(_maxRPM ?? s.value, s.value);
      case MetricID.coolant:
        _maxCoolant = math.max(_maxCoolant ?? s.value, s.value);
      case MetricID.voltage:
        _minVoltage = math.min(_minVoltage ?? s.value, s.value);
      case MetricID.speed:
        _addSpeed(s);
      default:
        break;
    }
  }

  /// Trapezoid rule.
  void _addSpeed(Sample s) {
    final Sample? last = _lastSpeed;
    if (last != null) {
      final double dt = s.date.timeIntervalSince(last.date);
      if (dt > 0 && dt <= maxSpeedGap) {
        _distanceKm = (_distanceKm ?? 0) + (last.value + s.value) / 2 * dt / 3600;
      }
    }
    if (last == null || !s.date.isBefore(last.date)) _lastSpeed = s;
  }

  void _flushPending() {
    final int? second = _pendingSecond;
    if (second == null || _pendingValues.isEmpty) return;
    _rows.add(TripRow(DateTime.fromMillisecondsSinceEpoch(second * 1000, isUtc: true), _pendingValues));
    _pendingSecond = null;
    _pendingValues = <MetricKey, double>{};
  }

  Trip? _finish(DateTime end) {
    _flushPending();
    final String? id = _id;
    final DateTime? start = _start;
    if (id == null || start == null) {
      _resetAll();
      return null;
    }
    final DateTime endDate = end.isBefore(start) ? start : end;
    final double? liters = _fuelLiters;
    final Trip trip = Trip(
      id: id,
      start: start,
      end: endDate,
      rows: _rows,
      summary: TripSummary(
        duration: endDate.difference(start),
        distanceKm: _distanceKm,
        maxRPM: _maxRPM,
        maxCoolant: _maxCoolant,
        minVoltage: _minVoltage,
        fuelLiters: liters,
        avgLitersPer100:
            liters != null && _fuelKm >= FuelTracker.minTripKm ? liters / _fuelKm * 100 : null,
      ),
    );
    _resetAll();
    return trip;
  }

  void _resetAll() {
    _id = null;
    _start = null;
    _rows = <TripRow>[];
    _runningSince = null;
    _notRunningSince = null;
    _held = <Sample>[];
    _pendingSecond = null;
    _pendingValues = <MetricKey, double>{};
    _maxRPM = null;
    _maxCoolant = null;
    _minVoltage = null;
    _distanceKm = null;
    _lastSpeed = null;
    _fuelLiters = null;
    _fuelKm = 0;
  }
}
