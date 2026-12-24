// bundled_speed_limit_data.dart. Reads the built-in UAE speed limit file
// (made by scripts/build-speed-limits.py). Tiles are decoded when asked for.
import 'dart:convert';
import 'dart:typed_data';

import 'road_tile_cache.dart';
import 'speed_limit.dart';

class BundledSpeedLimitData {
  BundledSpeedLimitData._(
    this._bytes,
    this._index, {
    required this.dataDate,
    required this.wayCount,
  });

  static const int _headerSize = 24;
  static const int _entrySize = 16;

  static const List<String> highwayClasses = <String>[
    '',
    'motorway',
    'trunk',
    'primary',
    'secondary',
    'tertiary',
    'unclassified',
    'residential',
    'service',
    'living_street',
    'motorway_link',
    'trunk_link',
    'primary_link',
    'secondary_link',
    'tertiary_link',
    'road',
  ];

  final Uint8List _bytes;
  final Map<RoadTileKey, ({int start, int end})> _index;

  /// Date of the OpenStreetMap data, UTC.
  final DateTime dataDate;
  final int wayCount;

  int get tileCount => _index.length;

  /// Null when the file is not valid.
  static BundledSpeedLimitData? parse(Uint8List data) {
    if (data.length < _headerSize) return null;
    const magic = <int>[0x50, 0x53, 0x4C, 0x42, 1];
    for (var i = 0; i < magic.length; i++) {
      if (data[i] != magic[i]) return null;
    }
    final view = ByteData.sublistView(data);
    // Two halves: getUint64 does not exist on every Dart platform.
    final seconds = view.getUint32(8, Endian.little) +
        view.getUint32(12, Endian.little) * 0x100000000;
    if (seconds < 0 || seconds > 8640000000000) return null;
    final wayCount = view.getUint32(16, Endian.little);
    final tiles = view.getUint32(20, Endian.little);
    if (tiles >= 10000000) return null;
    final bodyStart = _headerSize + tiles * _entrySize;
    if (data.length < bodyStart) return null;
    final index = <RoadTileKey, ({int start, int end})>{};
    for (var i = 0; i < tiles; i++) {
      final at = _headerSize + i * _entrySize;
      final start = bodyStart + view.getUint32(at + 8, Endian.little);
      final end = start + view.getUint32(at + 12, Endian.little);
      if (end > data.length) return null;
      final key = RoadTileKey(
        x: view.getInt32(at, Endian.little),
        y: view.getInt32(at + 4, Endian.little),
      );
      index[key] = (start: start, end: end);
    }
    return BundledSpeedLimitData._(
      data,
      index,
      dataDate:
          DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true),
      wayCount: wayCount,
    );
  }

  bool hasTile(RoadTileKey key) => _index.containsKey(key);

  List<SpeedLimitWay> waysInTile(RoadTileKey key) {
    final span = _index[key];
    if (span == null) return const <SpeedLimitWay>[];
    return _decode(Uint8List.sublistView(_bytes, span.start, span.end));
  }

  /// Ways of several tiles, each way once.
  List<SpeedLimitWay> waysInTiles(Iterable<RoadTileKey> tiles) {
    final seen = <int>{};
    return <SpeedLimitWay>[
      for (final key in tiles)
        for (final way in waysInTile(key))
          if (seen.add(way.id)) way,
    ];
  }

  List<SpeedLimitWay> waysAround(
    GeoPoint around, {
    required double radiusMeters,
  }) =>
      waysInTiles(
        RoadTileCache.tiles(
          OverpassCodec.bbox(around: around, radiusMeters: radiusMeters),
        ),
      );

  /// Damaged data gives the ways read so far.
  static List<SpeedLimitWay> _decode(Uint8List bytes) {
    final ways = <SpeedLimitWay>[];
    final reader = _Reader(bytes);
    final count = reader.varint();
    if (count == null || count > bytes.length) return ways;
    for (var i = 0; i < count; i++) {
      final way = _decodeWay(reader);
      if (way == null) return ways;
      ways.add(way);
    }
    return ways;
  }

  static SpeedLimitWay? _decodeWay(_Reader reader) {
    final id = reader.varint();
    final speed = reader.byte();
    final roadClass = reader.byte();
    final nameLength = reader.varint();
    if (id == null ||
        speed == null ||
        roadClass == null ||
        nameLength == null) {
      return null;
    }
    final nameBytes = reader.take(nameLength);
    final points = reader.varint();
    if (nameBytes == null ||
        points == null ||
        points < 2 ||
        points > reader.remaining) {
      return null;
    }
    var lat = 0;
    var lon = 0;
    final geometry = <GeoPoint>[];
    for (var i = 0; i < points; i++) {
      final dLat = reader.zigzag();
      final dLon = reader.zigzag();
      if (dLat == null || dLon == null) return null;
      lat += dLat;
      lon += dLon;
      geometry.add(GeoPoint(lat: lat / 1e5, lon: lon / 1e5));
    }
    final name = utf8.decode(nameBytes, allowMalformed: true);
    return SpeedLimitWay(
      id: id,
      maxspeedKmh: speed.toDouble(),
      geometry: geometry,
      name: name.isEmpty ? null : name,
      highway: roadClass == 0 || roadClass >= highwayClasses.length
          ? null
          : highwayClasses[roadClass],
      rawMaxspeed: '$speed',
    );
  }
}

/// Reads bytes in order. Null means the end or a value that is not valid.
class _Reader {
  _Reader(this._bytes);

  final Uint8List _bytes;
  int _position = 0;

  int get remaining => _bytes.length - _position;

  int? byte() => remaining > 0 ? _bytes[_position++] : null;

  Uint8List? take(int count) {
    if (count < 0 || count > remaining) return null;
    final start = _position;
    _position += count;
    return Uint8List.sublistView(_bytes, start, _position);
  }

  int? varint() {
    var value = 0;
    for (var shift = 0; shift < 63; shift += 7) {
      final next = byte();
      if (next == null) return null;
      value |= (next & 0x7F) << shift;
      if (next & 0x80 == 0) return value;
    }
    return null;
  }

  int? zigzag() {
    final value = varint();
    return value == null ? null : (value >> 1) ^ -(value & 1);
  }
}
