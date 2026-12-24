// speed_limit_service.dart. Port of SpeedLimitService.swift: phone GPS -> road data -> the limit
// of the road the car is on, and whether the car is over it.

import 'dart:async';
import 'dart:io' show Directory;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../core/interfaces.dart';
import '../../core/speedlimit/bundled_speed_limit_data.dart';
import '../../core/speedlimit/overpass_client.dart';
import '../../core/speedlimit/road_lookup.dart';
import '../../core/speedlimit/road_tile_cache.dart';
import '../../core/speedlimit/speed_limit.dart';

/// Uses the GPS only while the warning is on, a session runs and the dashboard or the
/// Diagnostics screen is visible.
class SpeedLimitService extends ChangeNotifier implements SpeedLimitController {
  SpeedLimitService({
    required LocationSource location,
    required TimeSource time,
    required HttpPost httpPost,
    required Directory cacheDirectory,
    Future<Uint8List> Function()? bundledSpeedLimits,
  })  : _location = location,
        _time = time,
        _httpPost = httpPost,
        _cacheDirectory = cacheDirectory,
        _loadBundled = bundledSpeedLimits;

  static const double _areaRadiusMeters = 500;

  /// Fixes closer than this to the last used one are skipped.
  static const double _distanceFilterMeters = 10;
  static const double _metersPerDegree = 111320;

  final LocationSource _location;
  final TimeSource _time;
  final HttpPost _httpPost;
  final Directory _cacheDirectory;
  final Future<Uint8List> Function()? _loadBundled;

  final SpeedLimitAreaCache _cache = SpeedLimitAreaCache();
  final SpeedLimitAlert _alert = SpeedLimitAlert(requiredConsecutive: 3);
  Future<RoadLookup>? _lookup;

  // What the app asks for.
  bool _sessionRunning = false;
  bool _dashboardVisible = false;
  bool _diagnosticsVisible = false;
  bool _enabled = true;
  bool _isDemo = false;
  int _toleranceKmh = 5;
  double? _vehicleSpeed;

  // Location.
  LocationPermission _permission = LocationPermission.notAsked;
  StreamSubscription<PhoneLocation>? _fixes;
  bool _running = false;
  bool _starting = false;
  bool _readingPermission = false;
  bool _disposed = false;
  GeoPoint? _here;
  double? _accuracyMeters;
  DateTime? _fixDate;
  double? _gpsSpeedKmh;
  double? _courseDegrees;
  GPSSpeedFix? _gpsFix;

  // Road data.
  CancelToken? _fetch;
  DateTime? _retryAfter;
  DateTime? _requestDate;
  OverpassOutcome? _requestOutcome;
  double? _cachedAreaMeters;
  SpeedLimitDataSource? _dataSource;
  List<OverpassServerError> _serverErrors = const <OverpassServerError>[];

  // The answer.
  SpeedLimitNearestRoad? _nearest;
  SpeedLimitResult? _result;
  SpeedLimitIgnoredRoad? _ignored;
  SpeedLimitStatus _status = const SpeedLimitStatus();

  @override
  double? get limitKmh => _result?.limitKmh;

  @override
  bool get limitIsApproximate => _result?.isApproximate ?? false;

  @override
  double? get gpsSpeedKmh => _gpsSpeedKmh;

  @override
  double? get courseDegrees => _courseDegrees;

  @override
  bool get isOver => _alert.isOver;

  @override
  GPSSpeedFix? get gpsFix => _gpsFix;

  @override
  SpeedLimitStatus get status => _status;

  bool get _wanted =>
      !_disposed && _enabled && _sessionRunning && (_dashboardVisible || _diagnosticsVisible);

  @override
  void setContext({
    required bool sessionRunning,
    required bool dashboardVisible,
    required bool enabled,
    required int toleranceKmh,
    required bool isDemo,
  }) {
    _dashboardVisible = dashboardVisible;
    _applyContext(
      sessionRunning: sessionRunning,
      enabled: enabled,
      toleranceKmh: toleranceKmh,
      isDemo: isDemo,
    );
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
    _applyContext(
      sessionRunning: sessionRunning,
      enabled: enabled,
      toleranceKmh: toleranceKmh,
      isDemo: isDemo,
    );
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
    _evaluate();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopListening();
    _fetch?.cancel();
    _fetch = null;
    super.dispose();
  }

  void _applyContext({
    required bool sessionRunning,
    required bool enabled,
    required int toleranceKmh,
    required bool isDemo,
  }) {
    if (_disposed) return;
    _sessionRunning = sessionRunning;
    _enabled = enabled;
    _toleranceKmh = toleranceKmh;
    _isDemo = isDemo;
    if (_wanted) {
      unawaited(_start());
    } else {
      _stop();
      unawaited(_readPermission());
    }
    _evaluate();
  }

  // Location

  Future<void> _start() async {
    if (_running || _starting) return;
    _starting = true;
    try {
      LocationPermission answer = await _location.permission();
      if (_disposed) return;
      _permission = answer;
      if (answer == LocationPermission.notAsked && _wanted) {
        _running = true;
        _evaluate();
        answer = await _location.request();
        if (_disposed) return;
        _permission = answer;
      }
      if (_wanted && answer == LocationPermission.granted) {
        _running = true;
        _listen();
      } else {
        _stop();
      }
      _evaluate();
    } on Object {
      // The status keeps showing what is known; the next context change tries again.
      if (!_disposed) {
        _stop();
        _evaluate();
      }
    } finally {
      _starting = false;
    }
  }

  Future<void> _readPermission() async {
    if (_readingPermission) return;
    _readingPermission = true;
    try {
      final LocationPermission answer = await _location.permission();
      if (_disposed) return;
      _permission = answer;
      _refreshStatus();
    } on Object {
      // Stays as it was: the status only shows what is known.
    } finally {
      _readingPermission = false;
    }
  }

  void _listen() {
    _stopListening();
    _fixes = _location.fixes.listen(_received, onError: (Object _) {});
  }

  void _stopListening() {
    final StreamSubscription<PhoneLocation>? old = _fixes;
    _fixes = null;
    if (old != null) unawaited(old.cancel());
  }

  void _stop() {
    _stopListening();
    _running = false;
    _fetch?.cancel();
    _fetch = null;
    _here = null;
    _accuracyMeters = null;
    _fixDate = null;
    _gpsSpeedKmh = null;
    _courseDegrees = null;
    _gpsFix = null;
    _nearest = null;
    _setResult(null);
  }

  void _received(PhoneLocation fix) {
    if (!_running || fix.horizontalAccuracy < 0) return;
    final GeoPoint point = GeoPoint(lat: fix.lat, lon: fix.lon);
    final GeoPoint? before = _here;
    if (before != null && _meters(before, point) < _distanceFilterMeters) return;

    _here = point;
    _accuracyMeters = fix.horizontalAccuracy;
    _fixDate = fix.date;
    final double? speed = fix.speedMps >= 0 ? fix.speedMps * 3.6 : null;
    _gpsSpeedKmh = speed;
    _gpsFix = speed == null || _isDemo ? null : GPSSpeedFix(speed, fix.speedAccuracy, fix.date);
    _courseDegrees = fix.courseDegrees >= 0 ? fix.courseDegrees : null;
    if (_cache.covers(point)) {
      _recompute();
    } else {
      _fetchIfAllowed(point);
    }
    _evaluate();
  }

  static double _meters(GeoPoint a, GeoPoint b) {
    final double north = (b.lat - a.lat) * _metersPerDegree;
    final double east = (b.lon - a.lon) * _metersPerDegree * math.cos(a.lat * math.pi / 180);
    return math.sqrt(north * north + east * east);
  }

  // Road data

  void _fetchIfAllowed(GeoPoint point) {
    if (_fetch != null) return;
    final DateTime? retryAfter = _retryAfter;
    if (retryAfter != null && _time.now().isBefore(retryAfter)) return;
    final CancelToken token = CancelToken();
    _fetch = token;
    unawaited(_load(point, token));
  }

  Future<void> _load(GeoPoint point, CancelToken token) async {
    RoadLookupResult result;
    try {
      final RoadLookup lookup = await (_lookup ??= _makeLookup());
      result = await lookup.load(
        around: point,
        radiusMeters: _areaRadiusMeters,
        cancel: token,
      );
    } on Object catch (error) {
      result = RoadLookupResult(
        RoadLookupFailed(OverpassOutcome(OverpassOutcomeKind.failed, message: '$error')),
      );
    }
    if (_disposed || !identical(token, _fetch)) return;
    _fetch = null;
    _fetchFinished(result);
  }

  Future<RoadLookup> _makeLookup() async {
    BundledSpeedLimitData? bundled;
    final Future<Uint8List> Function()? load = _loadBundled;
    if (load != null) {
      try {
        bundled = BundledSpeedLimitData.parse(await load());
      } on Object {
        // Without the built-in data the disk cache and the servers still answer.
      }
    }
    return RoadLookup(
      client: OverpassClient(fetch: _httpPost, clock: _time.now),
      cache: RoadTileCache(directory: _cacheDirectory, clock: _time.now),
      bundled: bundled,
    );
  }

  void _fetchFinished(RoadLookupResult result) {
    _serverErrors = result.errors;
    _retryAfter = result.nextRetry;
    switch (result.kind) {
      case RoadLookupRoads(:final List<SpeedLimitWay> ways, :final GeoBox box, :final source):
        _dataSource = source;
        if (source.kind == SpeedLimitDataKind.network) {
          _requestDate = _time.now();
          _requestOutcome = OverpassOutcome(OverpassOutcomeKind.ok, number: ways.length);
        }
        _cachedAreaMeters = (box.maxLat - box.minLat) * _metersPerDegree;
        _cache.store(ways: ways, bbox: box);
        _recompute();
      case RoadLookupFailed(:final OverpassOutcome outcome):
        _requestDate = _time.now();
        _requestOutcome = outcome;
        _setResult(null);
      case RoadLookupThrottled():
        break;
    }
    _evaluate();
  }

  // The answer

  void _recompute() {
    final GeoPoint? here = _here;
    if (here == null) {
      _nearest = null;
      _setResult(null);
      return;
    }
    final ({SpeedLimitWay way, double distanceMeters})? found =
        SpeedLimitResolver.nearest(ways: _cache.ways, at: here);
    _nearest = found == null
        ? null
        : SpeedLimitNearestRoad(
            name: found.way.name,
            highway: found.way.highway,
            distanceMeters: found.distanceMeters,
            rawMaxspeed: found.way.rawMaxspeed,
            withinMatchDistance:
                found.distanceMeters <= SpeedLimitResolver.matchDistanceMeters,
          );
    final SpeedLimitResolution match = SpeedLimitResolver.resolution(
      ways: _cache.ways,
      at: here,
      courseDegrees: _courseDegrees,
    );
    _setResult(match.result);
    _ignored = match.ignored;
  }

  void _setResult(SpeedLimitResult? result) {
    _result = result;
    _ignored = null;
  }

  void _evaluate() {
    if (_disposed) return;
    final bool active = _enabled && _running;
    _alert.update(
      speedKmh: _vehicleSpeed ?? _gpsSpeedKmh,
      limitKmh: active ? _result?.limitKmh : null,
      toleranceKmh: _toleranceKmh,
      enabled: active,
    );
    _refreshStatus();
  }

  SpeedLimitInactiveReason? get _inactiveReason {
    if (!_enabled) return SpeedLimitInactiveReason.settingOff;
    if (!_sessionRunning) return SpeedLimitInactiveReason.noSession;
    if (!_dashboardVisible && !_diagnosticsVisible) return SpeedLimitInactiveReason.notVisible;
    if (_permission == LocationPermission.denied) return SpeedLimitInactiveReason.locationDenied;
    return null;
  }

  void _refreshStatus() {
    if (_disposed) return;
    final bool active = _enabled && _running;
    final double? vehicle = _vehicleSpeed;
    final double? gps = _gpsSpeedKmh;
    final SpeedLimitStatus next = SpeedLimitStatus(
      enabled: _enabled,
      toleranceKmh: _toleranceKmh,
      lookupActive: active,
      inactiveReason: active ? null : _inactiveReason,
      isDemo: _isDemo,
      permission: _permission,
      fixAccuracyMeters: _accuracyMeters,
      fixDate: _fixDate,
      courseDegrees: _courseDegrees,
      requestDate: _requestDate,
      requestOutcome: _requestOutcome,
      requestInFlight: _fetch != null,
      nextRetryDate: _retryAfter,
      cachedAreaMeters: _cachedAreaMeters,
      dataSource: _dataSource,
      serverErrors: _serverErrors,
      nearest: _nearest,
      limitKmh: _result?.limitKmh,
      limitIsApproximate: _result?.isApproximate ?? false,
      limitWayName: _result?.wayName,
      limitDistanceMeters: _result?.distanceMeters,
      ignoredRoad: _ignored,
      speedKmh: vehicle ?? gps,
      speedSource: vehicle != null ? 'vehicle' : (gps != null ? 'GPS' : null),
      isOver: _alert.isOver,
    );
    if (next == _status) return;
    _status = next;
    notifyListeners();
  }
}
