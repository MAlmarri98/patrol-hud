// speed_limit.dart. Speed limits from OpenStreetMap ways: parsing, matching,
// alert debounce, area cache and request backoff.
import 'dart:convert';
import 'dart:math' as math;

import '../interfaces.dart';

const double _metersPerDegree = 111320;

/// Geographic point in degrees.
class GeoPoint extends Value {
  const GeoPoint({required this.lat, required this.lon});

  final double lat;
  final double lon;

  @override
  List<Object?> get props => <Object?>[lat, lon];
}

/// Area in degrees.
class GeoBox extends Value {
  const GeoBox({
    required this.minLat,
    required this.minLon,
    required this.maxLat,
    required this.maxLon,
  });

  final double minLat;
  final double minLon;
  final double maxLat;
  final double maxLon;

  @override
  List<Object?> get props => <Object?>[minLat, minLon, maxLat, maxLon];
}

/// One road with its speed limit.
class SpeedLimitWay extends Value {
  const SpeedLimitWay({
    required this.id,
    this.maxspeedKmh,
    required this.geometry,
    this.name,
    this.highway,
    this.rawMaxspeed,
  });

  final int id;
  final double? maxspeedKmh;
  final List<GeoPoint> geometry;
  final String? name;
  final String? highway;
  final String? rawMaxspeed;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        if (maxspeedKmh != null) 'maxspeedKmh': maxspeedKmh,
        'geometry': <Map<String, Object?>>[
          for (final p in geometry)
            <String, Object?>{'lat': p.lat, 'lon': p.lon},
        ],
        if (name != null) 'name': name,
        if (highway != null) 'highway': highway,
        if (rawMaxspeed != null) 'rawMaxspeed': rawMaxspeed,
      };

  /// Throws [FormatException] when a required field is missing or wrong.
  static SpeedLimitWay fromJson(Object? json) {
    if (json is! Map<String, Object?>) {
      throw const FormatException('way is not an object');
    }
    final id = json['id'];
    final points = json['geometry'];
    if (id is! int || points is! List<Object?>) {
      throw const FormatException('way without id or geometry');
    }
    final geometry = <GeoPoint>[];
    for (final p in points) {
      final point = _pointFromJson(p);
      if (point == null) throw const FormatException('bad point');
      geometry.add(point);
    }
    final limit = json['maxspeedKmh'];
    final name = json['name'];
    final highway = json['highway'];
    final raw = json['rawMaxspeed'];
    return SpeedLimitWay(
      id: id,
      maxspeedKmh: limit is num ? limit.toDouble() : null,
      geometry: geometry,
      name: name is String ? name : null,
      highway: highway is String ? highway : null,
      rawMaxspeed: raw is String ? raw : null,
    );
  }

  @override
  List<Object?> get props =>
      <Object?>[id, maxspeedKmh, geometry, name, highway, rawMaxspeed];
}

GeoPoint? _pointFromJson(Object? json) {
  if (json is! Map<String, Object?>) return null;
  final lat = json['lat'];
  final lon = json['lon'];
  if (lat is! num || lon is! num) return null;
  return GeoPoint(lat: lat.toDouble(), lon: lon.toDouble());
}

abstract final class SpeedLimitParser {
  static final RegExp _number = RegExp('^[0-9]+');

  /// "100", "100 km/h", "60 mph". Anything else gives null.
  static double? parseMaxspeed(String raw) {
    final text = raw.trim().toLowerCase();
    final digits = _number.stringMatch(text);
    if (digits == null) return null;
    final value = double.tryParse(digits);
    if (value == null || !value.isFinite || value <= 0) return null;
    return switch (text.substring(digits.length).trim()) {
      '' || 'km/h' || 'kmh' || 'kph' => value,
      'mph' => (value * 1.609344).roundToDouble(),
      _ => null,
    };
  }
}

/// Overpass request and answer format.
abstract final class OverpassCodec {
  static const String _unreserved =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';

  static String queryBody({
    required double minLat,
    required double minLon,
    required double maxLat,
    required double maxLon,
  }) {
    final query = '[out:json][timeout:15];way["highway"]["maxspeed"]'
        '($minLat,$minLon,$maxLat,$maxLon);out tags geom;';
    final out = StringBuffer('data=');
    for (final byte in utf8.encode(query)) {
      final char = String.fromCharCode(byte);
      if (_unreserved.contains(char)) {
        out.write(char);
      } else {
        out.write('%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}');
      }
    }
    return out.toString();
  }

  /// Why the answer cannot be used, or null when it is good.
  static String? validationFailure(List<int> data) {
    if (data.isEmpty) return 'empty body';
    final root = _decode(data);
    if (root == null) return 'not JSON';
    final remark = root['remark'];
    if (remark is String && remark.toLowerCase().contains('runtime error')) {
      return 'runtime error';
    }
    if (root['elements'] is! List<Object?>) return 'no elements';
    return null;
  }

  static bool validate(List<int> data) => validationFailure(data) == null;

  static List<SpeedLimitWay> parseWays(List<int> data) {
    final elements = _decode(data)?['elements'];
    if (elements is! List<Object?>) return const <SpeedLimitWay>[];
    final ways = <SpeedLimitWay>[];
    for (final element in elements) {
      if (element is! Map<String, Object?> || element['type'] != 'way') {
        continue;
      }
      final id = element['id'];
      final points = element['geometry'];
      if (id is! num || !id.isFinite || points is! List<Object?>) continue;
      final geometry = <GeoPoint>[];
      for (final p in points) {
        final point = _pointFromJson(p);
        if (point != null) geometry.add(point);
      }
      if (geometry.length < 2) continue;
      final tags = element['tags'];
      final raw = _tag(tags, 'maxspeed');
      ways.add(
        SpeedLimitWay(
          id: id.toInt(),
          maxspeedKmh: raw == null ? null : SpeedLimitParser.parseMaxspeed(raw),
          geometry: geometry,
          name: _tag(tags, 'name'),
          highway: _tag(tags, 'highway'),
          rawMaxspeed: raw,
        ),
      );
    }
    return ways;
  }

  static GeoBox bbox({
    required GeoPoint around,
    required double radiusMeters,
  }) {
    final dLat = radiusMeters / _metersPerDegree;
    final cosLat = math.max(math.cos(around.lat * math.pi / 180), 0.01);
    final dLon = radiusMeters / (_metersPerDegree * cosLat);
    return GeoBox(
      minLat: around.lat - dLat,
      minLon: around.lon - dLon,
      maxLat: around.lat + dLat,
      maxLon: around.lon + dLon,
    );
  }

  static Map<String, Object?>? _decode(List<int> data) {
    try {
      final root = jsonDecode(utf8.decode(data));
      return root is Map<String, Object?> ? root : null;
    } on FormatException {
      return null;
    }
  }

  static String? _tag(Object? tags, String key) {
    if (tags is! Map<String, Object?>) return null;
    final value = tags[key];
    return value is String ? value : null;
  }
}

/// The limit to show.
class SpeedLimitResult extends Value {
  const SpeedLimitResult({
    required this.limitKmh,
    required this.isApproximate,
    this.wayName,
    required this.distanceMeters,
  });

  final double limitKmh;

  /// True when it comes from a main road nearby, not from the road matched.
  final bool isApproximate;
  final String? wayName;
  final double distanceMeters;

  @override
  List<Object?> get props =>
      <Object?>[limitKmh, isApproximate, wayName, distanceMeters];
}

class SpeedLimitResolution extends Value {
  const SpeedLimitResolution({this.result, this.ignored});

  final SpeedLimitResult? result;

  /// The road matched whose limit is below 60 km/h.
  final SpeedLimitIgnoredRoad? ignored;

  @override
  List<Object?> get props => <Object?>[result, ignored];
}

typedef _Pick = ({SpeedLimitWay way, double limitKmh, double distanceMeters});

abstract final class SpeedLimitResolver {
  static const double matchDistanceMeters = 30;

  /// Limits below this are never shown.
  static const double minimumDisplayedKmh = 60;
  static const double fallbackRadiusMeters = 300;

  /// Larger than the fallback radius, so the fallback always has data.
  static const double areaCacheMarginMeters = 310;

  static const Set<String> mainRoadHighways = <String>{
    'motorway',
    'trunk',
    'primary',
    'secondary',
    'motorway_link',
    'trunk_link',
    'primary_link',
    'secondary_link',
  };

  /// Closest way, with or without a limit.
  static ({SpeedLimitWay way, double distanceMeters})? nearest({
    required List<SpeedLimitWay> ways,
    required GeoPoint at,
  }) {
    ({SpeedLimitWay way, double distanceMeters})? best;
    for (final way in ways) {
      for (final segment in _segments(way, at)) {
        final current = best;
        if (current == null || segment.distance < current.distanceMeters) {
          best = (way: way, distanceMeters: segment.distance);
        }
      }
    }
    return best;
  }

  /// Limit of the road matched, whatever its value.
  static double? limit({
    required List<SpeedLimitWay> ways,
    required GeoPoint at,
    required double? courseDegrees,
    double maxDistanceMeters = matchDistanceMeters,
  }) =>
      _pick(
        ways: ways,
        at: at,
        courseDegrees: courseDegrees,
        maxDistanceMeters: maxDistanceMeters,
      )?.limitKmh;

  static SpeedLimitResult? resolve({
    required List<SpeedLimitWay> ways,
    required GeoPoint at,
    required double? courseDegrees,
    double maxDistanceMeters = matchDistanceMeters,
    double fallbackDistanceMeters = fallbackRadiusMeters,
  }) =>
      resolution(
        ways: ways,
        at: at,
        courseDegrees: courseDegrees,
        maxDistanceMeters: maxDistanceMeters,
        fallbackDistanceMeters: fallbackDistanceMeters,
      ).result;

  /// The matched road when its limit is 60 or more, else the nearest main road.
  static SpeedLimitResolution resolution({
    required List<SpeedLimitWay> ways,
    required GeoPoint at,
    required double? courseDegrees,
    double maxDistanceMeters = matchDistanceMeters,
    double fallbackDistanceMeters = fallbackRadiusMeters,
  }) {
    final exact = _pick(
      ways: ways,
      at: at,
      courseDegrees: courseDegrees,
      maxDistanceMeters: maxDistanceMeters,
    );
    SpeedLimitIgnoredRoad? ignored;
    if (exact != null) {
      if (exact.limitKmh >= minimumDisplayedKmh) {
        return SpeedLimitResolution(result: _result(exact, false));
      }
      ignored = SpeedLimitIgnoredRoad(
        name: exact.way.name,
        limitKmh: exact.limitKmh,
        distanceMeters: exact.distanceMeters,
      );
    }
    final main = _pick(
      ways: ways,
      at: at,
      courseDegrees: courseDegrees,
      maxDistanceMeters: fallbackDistanceMeters,
      mainOnly: true,
      minKmh: minimumDisplayedKmh,
    );
    return SpeedLimitResolution(
      result: main == null ? null : _result(main, true),
      ignored: ignored,
    );
  }

  static SpeedLimitResult _result(_Pick pick, bool isApproximate) =>
      SpeedLimitResult(
        limitKmh: pick.limitKmh,
        isApproximate: isApproximate,
        wayName: pick.way.name,
        distanceMeters: pick.distanceMeters,
      );

  /// Nearest way with a limit. A way along the course wins over a closer one
  /// that crosses it.
  static _Pick? _pick({
    required List<SpeedLimitWay> ways,
    required GeoPoint at,
    required double? courseDegrees,
    required double maxDistanceMeters,
    bool mainOnly = false,
    double minKmh = 0,
  }) {
    final course = courseDegrees;
    _Pick? bestAny;
    _Pick? bestMatch;
    for (final way in ways) {
      final limit = way.maxspeedKmh;
      if (limit == null || limit < minKmh) continue;
      if (mainOnly && !mainRoadHighways.contains(way.highway)) continue;
      for (final segment in _segments(way, at)) {
        final d = segment.distance;
        if (d > maxDistanceMeters) continue;
        final candidate = (way: way, limitKmh: limit, distanceMeters: d);
        final any = bestAny;
        if (any == null || d < any.distanceMeters) bestAny = candidate;
        if (course == null || course < 0) continue;
        final bearing = segment.bearing;
        if (bearing == null || !_alongCourse(bearing, course)) continue;
        final match = bestMatch;
        if (match == null || d < match.distanceMeters) bestMatch = candidate;
      }
    }
    return bestMatch ?? bestAny;
  }

  /// Within 45 degrees, in either direction of the road.
  static bool _alongCourse(double bearing, double course) {
    var diff = (bearing - course).abs().remainder(360);
    if (diff > 180) diff = 360 - diff;
    return math.min(diff, 180 - diff) <= 45;
  }

  /// Distance to each segment in meters, and its bearing in degrees (null for a
  /// segment without length).
  static Iterable<({double distance, double? bearing})> _segments(
    SpeedLimitWay way,
    GeoPoint at,
  ) sync* {
    final metersPerLon =
        _metersPerDegree * math.cos(at.lat * math.pi / 180);
    final points = way.geometry;
    for (var i = 1; i < points.length; i++) {
      final ax = (points[i - 1].lon - at.lon) * metersPerLon;
      final ay = (points[i - 1].lat - at.lat) * _metersPerDegree;
      final dx = (points[i].lon - at.lon) * metersPerLon - ax;
      final dy = (points[i].lat - at.lat) * _metersPerDegree - ay;
      final len2 = dx * dx + dy * dy;
      final t =
          len2 > 0 ? (-(ax * dx + ay * dy) / len2).clamp(0.0, 1.0) : 0.0;
      final px = ax + t * dx;
      final py = ay + t * dy;
      double? bearing;
      if (len2 > 0) {
        final degrees = math.atan2(dx, dy) * 180 / math.pi;
        bearing = degrees < 0 ? degrees + 360 : degrees;
      }
      yield (distance: math.sqrt(px * px + py * py), bearing: bearing);
    }
  }
}

/// Over-limit state with a debounce in both directions.
class SpeedLimitAlert {
  SpeedLimitAlert({this.requiredConsecutive = 2});

  final int requiredConsecutive;
  bool _isOver = false;
  int _streak = 0;

  bool get isOver => _isOver;

  bool update({
    required double? speedKmh,
    required double? limitKmh,
    required int toleranceKmh,
    required bool enabled,
  }) {
    if (!enabled || speedKmh == null || limitKmh == null) {
      _isOver = false;
      _streak = 0;
      return false;
    }
    final rawOver = speedKmh > limitKmh + toleranceKmh;
    if (rawOver == _isOver) {
      _streak = 0;
    } else {
      _streak += 1;
      if (_streak >= requiredConsecutive) {
        _isOver = rawOver;
        _streak = 0;
      }
    }
    return _isOver;
  }
}

/// The ways of the last area loaded.
class SpeedLimitAreaCache {
  List<SpeedLimitWay> _ways = const <SpeedLimitWay>[];
  GeoBox? _covered;

  List<SpeedLimitWay> get ways => _ways;
  GeoBox? get covered => _covered;

  /// True when [point] is inside the area and [marginMeters] from its edge.
  bool covers(
    GeoPoint point, {
    double marginMeters = SpeedLimitResolver.areaCacheMarginMeters,
  }) {
    final box = _covered;
    if (box == null) return false;
    final dLat = marginMeters / _metersPerDegree;
    final cosLat = math.max(math.cos(point.lat * math.pi / 180), 0.01);
    final dLon = marginMeters / (_metersPerDegree * cosLat);
    return point.lat >= box.minLat + dLat &&
        point.lat <= box.maxLat - dLat &&
        point.lon >= box.minLon + dLon &&
        point.lon <= box.maxLon - dLon;
  }

  void store({required List<SpeedLimitWay> ways, required GeoBox bbox}) {
    _ways = ways;
    _covered = bbox;
  }
}

/// Minimum time between requests, doubled after each failure up to 5 minutes.
class RequestThrottle {
  RequestThrottle({this.minInterval = 10});

  static const double maxBackoff = 300;

  /// Seconds.
  final double minInterval;
  int _failures = 0;
  DateTime? _nextAllowed;

  DateTime? get nextAllowed => _nextAllowed;

  bool canRequest(DateTime now) {
    final next = _nextAllowed;
    return next == null || !now.isBefore(next);
  }

  void recordSuccess(DateTime now) {
    _failures = 0;
    _nextAllowed = now.add(_duration(minInterval));
  }

  void recordFailure(DateTime now) {
    final delay =
        math.min(minInterval * math.pow(2.0, _failures), maxBackoff);
    _nextAllowed = now.add(_duration(delay.toDouble()));
    _failures += 1;
  }

  static Duration _duration(double seconds) =>
      Duration(microseconds: (seconds * 1e6).round());
}
