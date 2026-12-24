// Port of BundledSpeedLimitTests.swift. The fixture is copied by
// tool/prepare.sh.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app/core/interfaces.dart';
import 'package:app/core/speedlimit/bundled_speed_limit_data.dart';
import 'package:app/core/speedlimit/overpass_client.dart';
import 'package:app/core/speedlimit/road_lookup.dart';
import 'package:app/core/speedlimit/road_tile_cache.dart';
import 'package:app/core/speedlimit/speed_limit.dart';
import 'package:app/core/speedlimit/speed_limit_status.dart';
import 'package:flutter_test/flutter_test.dart';

const GeoPoint _jumeirah = GeoPoint(lat: 25.2048, lon: 55.24);
const GeoPoint _abuDhabi = GeoPoint(lat: 24.4539, lon: 54.3773);

DateTime _at(int seconds) =>
    DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);

Uint8List _fixtureBytes() =>
    File('test/fixtures/jumeirah-fixture.bin').readAsBytesSync();

BundledSpeedLimitData _fixture() {
  final BundledSpeedLimitData? data =
      BundledSpeedLimitData.parse(_fixtureBytes());
  if (data == null) {
    throw StateError('unreadable fixture');
  }
  return data;
}

SpeedLimitWay _knownWay(BundledSpeedLimitData data) => data
    .waysInTiles(
      RoadTileCache.tiles(
        OverpassCodec.bbox(around: _jumeirah, radiusMeters: 1500),
      ),
    )
    .firstWhere((SpeedLimitWay way) => way.id == 12856981);

class _CountingServer {
  int calls = 0;

  Future<({int status, Uint8List body})> post(Uri url, String body) async {
    calls += 1;
    return (status: 200, body: utf8.encode('{"elements":[]}'));
  }

  RoadLookup lookup(BundledSpeedLimitData data) => RoadLookup(
        client: OverpassClient(
          servers: <Uri>[Uri.parse('https://a.example/api')],
          minInterval: 0,
          clock: () => _at(1000000),
          fetch: post,
        ),
        bundled: data,
      );
}

void main() {
  test('headerAndCounts', () {
    final BundledSpeedLimitData data = _fixture();
    expect(data.wayCount, 58);
    expect(data.tileCount, 7);
    expect(data.dataDate.isAfter(_at(1500000000)), isTrue);
  });

  test('tileDecodeGeometryAndSpeeds', () {
    final BundledSpeedLimitData data = _fixture();
    final RoadTileKey key = RoadTileKey(
      x: (_jumeirah.lon / 0.01).floor(),
      y: (_jumeirah.lat / 0.01).floor(),
    );
    expect(data.hasTile(key), isTrue);
    final List<SpeedLimitWay> ways = data.waysInTile(key);
    expect(ways, isNotEmpty);
    for (final SpeedLimitWay way in ways) {
      expect(way.geometry.length, greaterThanOrEqualTo(2));
    }
    final SpeedLimitWay known = _knownWay(data);
    expect(known.maxspeedKmh, 40);
    expect(known.geometry, hasLength(2));
    for (final GeoPoint point in known.geometry) {
      final double lat = point.lat * 1e5;
      final double lon = point.lon * 1e5;
      expect(lat, closeTo(lat.roundToDouble(), 1e-3));
      expect(lon, closeTo(lon.roundToDouble(), 1e-3));
    }
  });

  test('aroundDedupsAndAbsentAreaIsEmpty', () {
    final BundledSpeedLimitData data = _fixture();
    final List<int> ids = data
        .waysAround(_jumeirah, radiusMeters: 1500)
        .map((SpeedLimitWay way) => way.id)
        .toList();
    expect(ids, isNotEmpty);
    expect(ids.toSet(), hasLength(ids.length));
    expect(data.waysAround(_abuDhabi, radiusMeters: 1500), isEmpty);
  });

  test('malformedDataRejected', () {
    expect(BundledSpeedLimitData.parse(Uint8List(0)), isNull);
    expect(
      BundledSpeedLimitData.parse(
        Uint8List.fromList(<int>[
          ...utf8.encode('XXXX'),
          ...List<int>.filled(40, 0),
        ]),
      ),
      isNull,
    );
    // Cut off data gives null or something that can be read without a crash.
    final BundledSpeedLimitData? cut = BundledSpeedLimitData.parse(
      Uint8List.fromList(_fixtureBytes().take(100).toList()),
    );
    cut?.waysAround(_jumeirah, radiusMeters: 1500);
  });

  test('bundledMatchSkipsNetwork', () async {
    final BundledSpeedLimitData data = _fixture();
    final _CountingServer server = _CountingServer();
    final RoadLookupResult result = await server.lookup(data).load(
          around: _knownWay(data).geometry.first,
          radiusMeters: 1000,
        );
    expect(server.calls, 0);
    final RoadLookupKind kind = result.kind;
    expect(kind, isA<RoadLookupRoads>());
    if (kind is RoadLookupRoads) {
      expect(
        kind.source,
        SpeedLimitDataSource(SpeedLimitDataKind.bundled, date: data.dataDate),
      );
    }
  });

  test('outsideAreaFallsThroughToNetwork', () async {
    final _CountingServer server = _CountingServer();
    final RoadLookupResult result = await server
        .lookup(_fixture())
        .load(around: _abuDhabi, radiusMeters: 1000);
    expect(server.calls, 1);
    final RoadLookupKind kind = result.kind;
    expect(kind, isA<RoadLookupRoads>());
    if (kind is RoadLookupRoads) {
      expect(kind.source.kind, SpeedLimitDataKind.network);
    }
  });

  test('statusLineForBundledSource', () {
    final DateTime date = _at(1700000000);
    expect(SpeedLimitStatusFormatter.isoDate(date), '2023-11-14');
    final String text = SpeedLimitStatusFormatter.copyText(
      SpeedLimitStatus(
        dataSource: SpeedLimitDataSource(
          SpeedLimitDataKind.bundled,
          date: date,
        ),
      ),
      _at(1700000100),
    );
    expect(
      text,
      contains('Road data source: built-in UAE data (OSM, 2023-11-14)'),
    );
    expect(text, contains('Overpass request: not needed (built-in data)'));
  });
}
