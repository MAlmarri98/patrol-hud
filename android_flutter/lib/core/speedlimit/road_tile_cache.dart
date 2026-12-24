import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../interfaces.dart';
import 'speed_limit.dart';

/// Index of one cache tile of 0.01 degree: [x] counts longitude, [y] latitude.
class RoadTileKey extends Value {
  const RoadTileKey({required this.x, required this.y});

  final int x;
  final int y;

  @override
  List<Object?> get props => <Object?>[x, y];
}

/// The roads of a set of tiles and the time the oldest one was fetched.
class RoadTileLoad {
  const RoadTileLoad({required this.ways, required this.oldestFetch});

  final List<SpeedLimitWay> ways;
  final DateTime oldestFetch;
}

/// Disk cache of road data in tiles of 0.01 degree. Tiles expire after
/// 30 days; the least recently used files go first when the cache is full.
/// File errors are never fatal: they count as a cache miss.
class RoadTileCache {
  RoadTileCache({
    required this.directory,
    this.maxBytes = defaultMaxBytes,
    this.clock = _systemNow,
  });

  static const double tileSize = 0.01;
  static const Duration maxAge = Duration(days: 30);
  static const int defaultMaxBytes = 20 * 1024 * 1024;
  static const double _sampleStep = 0.002;

  final Directory directory;
  final int maxBytes;
  final DateTime Function() clock;

  static DateTime _systemNow() => DateTime.now().toUtc();

  static int _index(double degrees) => (degrees / tileSize).floor();

  /// All tiles that a box touches.
  static List<RoadTileKey> tiles(GeoBox box) {
    final List<RoadTileKey> result = <RoadTileKey>[];
    for (int y = _index(box.minLat); y <= _index(box.maxLat); y++) {
      for (int x = _index(box.minLon); x <= _index(box.maxLon); x++) {
        result.add(RoadTileKey(x: x, y: y));
      }
    }
    return result;
  }

  /// The box that covers all [tiles]; an empty list gives an empty box.
  static GeoBox box(Iterable<RoadTileKey> tiles) {
    final List<RoadTileKey> keys = tiles.toList();
    if (keys.isEmpty) {
      return const GeoBox(minLat: 0, minLon: 0, maxLat: 0, maxLon: 0);
    }
    int minX = keys.first.x;
    int maxX = keys.first.x;
    int minY = keys.first.y;
    int maxY = keys.first.y;
    for (final RoadTileKey key in keys) {
      minX = math.min(minX, key.x);
      maxX = math.max(maxX, key.x);
      minY = math.min(minY, key.y);
      maxY = math.max(maxY, key.y);
    }
    return GeoBox(
      minLat: minY * tileSize,
      minLon: minX * tileSize,
      maxLat: (maxY + 1) * tileSize,
      maxLon: (maxX + 1) * tileSize,
    );
  }

  /// Tiles that a way touches, sampled along each segment.
  static Set<RoadTileKey> _tilesOfWay(SpeedLimitWay way) {
    final Set<RoadTileKey> keys = <RoadTileKey>{};
    GeoPoint? previous;
    for (final GeoPoint point in way.geometry) {
      final GeoPoint? from = previous;
      if (from != null) {
        final double dLat = point.lat - from.lat;
        final double dLon = point.lon - from.lon;
        final int steps =
            (math.max(dLat.abs(), dLon.abs()) / _sampleStep).ceil();
        for (int k = 1; k < steps; k++) {
          final double t = k / steps;
          keys.add(
            RoadTileKey(
              x: _index(from.lon + dLon * t),
              y: _index(from.lat + dLat * t),
            ),
          );
        }
      }
      keys.add(RoadTileKey(x: _index(point.lon), y: _index(point.lat)));
      previous = point;
    }
    return keys;
  }

  File _file(RoadTileKey key) =>
      File('${directory.path}/t_${key.x}_${key.y}.json');

  /// The roads of [tiles], or null when any tile is missing, unreadable or
  /// older than 30 days.
  RoadTileLoad? load(List<RoadTileKey> tiles) {
    if (tiles.isEmpty) {
      return null;
    }
    final DateTime now = clock();
    final Map<int, SpeedLimitWay> byId = <int, SpeedLimitWay>{};
    DateTime? oldest;
    bool complete = true;
    for (final RoadTileKey key in tiles) {
      final File file = _file(key);
      final RoadTileLoad? tile = _read(file);
      if (tile == null) {
        complete = false;
        continue;
      }
      if (now.difference(tile.oldestFetch) > maxAge) {
        _delete(file);
        complete = false;
        continue;
      }
      for (final SpeedLimitWay way in tile.ways) {
        byId.putIfAbsent(way.id, () => way);
      }
      final DateTime? before = oldest;
      if (before == null || tile.oldestFetch.isBefore(before)) {
        oldest = tile.oldestFetch;
      }
    }
    if (!complete) {
      return null;
    }
    for (final RoadTileKey key in tiles) {
      _touch(_file(key), now);
    }
    return RoadTileLoad(
      ways: byId.values.toList(),
      oldestFetch: oldest ?? now,
    );
  }

  /// Saves the roads of a finished download, one file per tile.
  void store({
    required List<SpeedLimitWay> ways,
    required List<RoadTileKey> tiles,
  }) {
    try {
      directory.createSync(recursive: true);
    } on FileSystemException {
      return;
    }
    final DateTime now = clock();
    final Map<RoadTileKey, List<SpeedLimitWay>> byTile =
        <RoadTileKey, List<SpeedLimitWay>>{
      for (final RoadTileKey key in tiles) key: <SpeedLimitWay>[],
    };
    for (final SpeedLimitWay way in ways) {
      for (final RoadTileKey key in _tilesOfWay(way)) {
        byTile[key]?.add(way);
      }
    }
    for (final MapEntry<RoadTileKey, List<SpeedLimitWay>> entry
        in byTile.entries) {
      final String text = jsonEncode(<String, Object?>{
        'fetchedAt': now.millisecondsSinceEpoch,
        'ways': <Object?>[
          for (final SpeedLimitWay way in entry.value) way.toJson(),
        ],
      });
      final File file = _file(entry.key);
      final File temp = File('${file.path}.tmp');
      try {
        temp.writeAsStringSync(text, flush: true);
        temp.renameSync(file.path);
        _touch(file, now);
      } on FileSystemException {
        _delete(temp);
      }
    }
    _evict();
  }

  /// Size of all files in the cache folder.
  int totalBytes() {
    int total = 0;
    for (final _CacheFile entry in _files()) {
      total += entry.bytes;
    }
    return total;
  }

  RoadTileLoad? _read(File file) {
    try {
      final Object? json = jsonDecode(file.readAsStringSync());
      if (json is! Map<String, Object?>) {
        return null;
      }
      final Object? fetchedAt = json['fetchedAt'];
      final Object? ways = json['ways'];
      if (fetchedAt is! int || ways is! List<Object?>) {
        return null;
      }
      return RoadTileLoad(
        ways: ways.map(SpeedLimitWay.fromJson).toList(),
        oldestFetch:
            DateTime.fromMillisecondsSinceEpoch(fetchedAt, isUtc: true),
      );
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  void _evict() {
    final List<_CacheFile> files = _files();
    int total = 0;
    for (final _CacheFile entry in files) {
      total += entry.bytes;
    }
    if (total <= maxBytes) {
      return;
    }
    files.sort((_CacheFile a, _CacheFile b) {
      final int byDate = a.used.compareTo(b.used);
      return byDate != 0 ? byDate : a.file.path.compareTo(b.file.path);
    });
    for (final _CacheFile entry in files) {
      if (total <= maxBytes) {
        return;
      }
      _delete(entry.file);
      total -= entry.bytes;
    }
  }

  List<_CacheFile> _files() {
    final List<_CacheFile> result = <_CacheFile>[];
    try {
      for (final FileSystemEntity entity in directory.listSync()) {
        if (entity is! File) {
          continue;
        }
        final FileStat stat = entity.statSync();
        result.add(_CacheFile(entity, stat.size, stat.modified));
      }
    } on FileSystemException {
      return result;
    }
    return result;
  }

  void _touch(File file, DateTime date) {
    try {
      file.setLastModifiedSync(date);
    } on FileSystemException {
      return;
    }
  }

  void _delete(File file) {
    try {
      file.deleteSync();
    } on FileSystemException {
      return;
    }
  }
}

class _CacheFile {
  const _CacheFile(this.file, this.bytes, this.used);

  final File file;
  final int bytes;
  final DateTime used;
}
