// Port of OverpassFailoverTests.swift.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app/core/interfaces.dart';
import 'package:app/core/speedlimit/overpass_client.dart';
import 'package:app/core/speedlimit/road_lookup.dart';
import 'package:app/core/speedlimit/road_tile_cache.dart';
import 'package:app/core/speedlimit/speed_limit.dart';
import 'package:app/core/speedlimit/speed_limit_status.dart';
import 'package:flutter_test/flutter_test.dart';

const String _valid = '{"elements":[{"type":"way","id":7,'
    '"tags":{"highway":"primary","maxspeed":"70"},'
    '"geometry":[{"lat":25.0,"lon":55.0},{"lat":25.001,"lon":55.0}]}]}';
const String _xhtml = '<?xml version="1.0"?><html><body>Busy</body></html>';
const String _runtimeError =
    '{"elements":[],"remark":"runtime error: Query timed out"}';

DateTime _at(num seconds) => DateTime.fromMillisecondsSinceEpoch(
      (seconds * 1000).round(),
      isUtc: true,
    );

/// Answers by host; a host without a reply times out.
class _Script {
  _Script(this.now);

  DateTime now;
  Map<String, (int, String)> replies = <String, (int, String)>{};
  List<String> calls = <String>[];

  Future<({int status, Uint8List body})> post(Uri url, String body) async {
    calls.add(url.host);
    final (int, String)? reply = replies[url.host];
    if (reply == null) {
      throw TimeoutException('scripted');
    }
    return (status: reply.$1, body: utf8.encode(reply.$2));
  }

  List<String> takeCalls() {
    final List<String> result = calls;
    calls = <String>[];
    return result;
  }

  late final OverpassClient client = OverpassClient(
    servers: <Uri>[
      Uri.parse('https://a.example/api'),
      Uri.parse('https://b.example/api'),
      Uri.parse('https://c.example/api'),
    ],
    clock: () => now,
    fetch: post,
  );
}

String? _host(OverpassClientResult result) => switch (result.kind) {
      OverpassData(:final String serverHost) => serverHost,
      OverpassFailed() || OverpassThrottled() => null,
    };

const String _a = 'a.example';
const String _b = 'b.example';
const String _c = 'c.example';

SpeedLimitWay _way(
  int id, {
  double lat = 25.005,
  double lon = 55.005,
  String? name,
}) =>
    SpeedLimitWay(
      id: id,
      maxspeedKmh: 70,
      geometry: <GeoPoint>[
        GeoPoint(lat: lat, lon: lon),
        GeoPoint(lat: lat + 0.0005, lon: lon),
      ],
      name: name,
    );

Directory _tempDir() {
  final Directory dir = Directory.systemTemp.createTempSync('roads');
  addTearDown(() {
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  });
  return dir;
}

void main() {
  test('validation', () {
    bool ok(String text) => OverpassCodec.validate(utf8.encode(text));
    expect(ok(_valid), isTrue);
    expect(ok('{"elements":[]}'), isTrue);
    expect(ok(_xhtml), isFalse);
    expect(ok(_runtimeError), isFalse);
    expect(ok('{"version":0.6}'), isFalse);
    expect(ok(''), isFalse);
  });

  test('wayCodableRoundTripAndBackwardsCompatible', () {
    final SpeedLimitWay way =
        OverpassCodec.parseWays(utf8.encode(_valid)).single;
    expect(SpeedLimitWay.fromJson(jsonDecode(jsonEncode(way.toJson()))), way);
    final SpeedLimitWay old = SpeedLimitWay.fromJson(
      jsonDecode('{"id":1,"geometry":[{"lat":1,"lon":2}]}'),
    );
    expect(old.id, 1);
    expect(old.maxspeedKmh, isNull);
    expect(old.name, isNull);
  });

  group('client', () {
    const int t0 = 1000000;

    test('failoverOrderAndInvalidBodiesAreFailures', () async {
      final _Script script = _Script(_at(t0))
        ..replies = <String, (int, String)>{
          _a: (502, ''),
          _b: (200, _xhtml),
          _c: (200, _valid),
        };
      final OverpassClientResult result = await script.client.request('q');
      expect(script.calls, <String>[_a, _b, _c]);
      expect(_host(result), _c);
      expect(
        result.errors.map((OverpassServerError e) => e.host),
        <String>[_a, _b],
      );
      expect(result.errors[0].message, 'HTTP 502');
      expect(result.errors[1].message, startsWith('invalid response'));
    });

    test('runtimeErrorRemarkIsFailure', () async {
      final _Script script = _Script(_at(t0))
        ..replies = <String, (int, String)>{
          _a: (200, _runtimeError),
          _b: (200, _valid),
        };
      final OverpassClientResult result = await script.client.request('q');
      expect(script.calls, <String>[_a, _b]);
      expect(_host(result), _b);
    });

    test('stickyAndPerServerBackoff', () async {
      final _Script script = _Script(_at(t0))
        ..replies = <String, (int, String)>{_b: (200, _valid)};
      await script.client.request('q');
      expect(script.takeCalls(), <String>[_a, _b]);
      expect(script.client.preferredHost, _b);

      script.now = _at(t0 + 11);
      await script.client.request('q');
      expect(script.takeCalls(), <String>[_b]);

      script
        ..now = _at(t0 + 25)
        ..replies = <String, (int, String)>{
          _a: (200, _valid),
          _b: (503, ''),
        };
      final OverpassClientResult result = await script.client.request('q');
      expect(script.takeCalls(), <String>[_b, _a]);
      expect(_host(result), _a);
      expect(script.client.preferredHost, _a);
    });

    test('failedServerIsSkippedDuringItsBackoff', () async {
      final _Script script = _Script(_at(t0))
        ..replies = <String, (int, String)>{_b: (200, _valid)};
      await script.client.request('q');
      expect(script.takeCalls(), <String>[_a, _b]);

      script
        ..now = _at(t0 + 10.5)
        ..replies = <String, (int, String)>{
          _a: (200, _valid),
          _b: (500, ''),
        };
      await script.client.request('q');
      expect(script.takeCalls(), <String>[_b, _a]);

      script
        ..now = _at(t0 + 30)
        ..replies = <String, (int, String)>{};
      final OverpassClientResult failed = await script.client.request('q');
      expect(script.takeCalls(), hasLength(3));
      final OverpassResultKind kind = failed.kind;
      expect(kind, isA<OverpassFailed>());
      if (kind is OverpassFailed) {
        expect(kind.outcome.kind, OverpassOutcomeKind.timeout);
      }

      final OverpassClientResult blocked = await script.client.request('q');
      expect(script.takeCalls(), isEmpty);
      expect(blocked.kind, isA<OverpassThrottled>());
      expect(blocked.nextRetry, isNotNull);

      script.now = _at(t0 + 41);
      await script.client.request('q');
      expect(script.takeCalls(), isNotEmpty);
    });

    test('globalIntervalAfterSuccess', () async {
      final _Script script = _Script(_at(t0))
        ..replies = <String, (int, String)>{_a: (200, _valid)};
      await script.client.request('q');
      script
        ..takeCalls()
        ..now = _at(t0 + 5);
      final OverpassClientResult result = await script.client.request('q');
      expect(result.kind, isA<OverpassThrottled>());
      expect(script.calls, isEmpty);
      expect(result.nextRetry, _at(t0 + 10));
    });
  });

  group('tile cache', () {
    const int t0 = 2000000;
    const int day = Duration.secondsPerDay;

    test('hitExpiryAndDedup', () {
      DateTime now = _at(t0);
      final RoadTileCache cache =
          RoadTileCache(directory: _tempDir(), clock: () => now);
      final List<RoadTileKey> tiles = RoadTileCache.tiles(
        OverpassCodec.bbox(
          around: const GeoPoint(lat: 25.0095, lon: 55.0095),
          radiusMeters: 500,
        ),
      );
      expect(tiles, hasLength(4));
      expect(cache.load(tiles), isNull);
      const SpeedLimitWay span = SpeedLimitWay(
        id: 9,
        maxspeedKmh: 80,
        geometry: <GeoPoint>[
          GeoPoint(lat: 25.005, lon: 55.005),
          GeoPoint(lat: 25.005, lon: 55.015),
        ],
      );
      cache.store(ways: <SpeedLimitWay>[span, _way(1)], tiles: tiles);
      now = _at(t0 + 29 * day);
      final RoadTileLoad? hit = cache.load(tiles);
      final List<int> ids = <int>[
        for (final SpeedLimitWay way in hit?.ways ?? <SpeedLimitWay>[]) way.id,
      ]..sort();
      expect(ids, <int>[1, 9]);
      expect(hit?.oldestFetch, _at(t0));
      now = _at(t0 + 31 * day);
      expect(cache.load(tiles), isNull);
      expect(cache.totalBytes(), 0);
    });

    test('partialCoverageIsAMiss', () {
      final RoadTileCache cache =
          RoadTileCache(directory: _tempDir(), clock: () => _at(t0));
      const RoadTileKey one = RoadTileKey(x: 5500, y: 2500);
      const RoadTileKey two = RoadTileKey(x: 5501, y: 2500);
      cache.store(
        ways: <SpeedLimitWay>[_way(1)],
        tiles: const <RoadTileKey>[one],
      );
      expect(cache.load(const <RoadTileKey>[one]), isNotNull);
      expect(cache.load(const <RoadTileKey>[one, two]), isNull);
    });

    test('lruEvictionAndSizeCap', () {
      final Directory dir = _tempDir();
      DateTime now = _at(t0);
      final String name = 'x' * 2000;
      List<RoadTileKey> key(int x) => <RoadTileKey>[RoadTileKey(x: x, y: 2500)];
      List<SpeedLimitWay> ways(int x) =>
          <SpeedLimitWay>[_way(x, lon: x / 100 + 0.005, name: name)];

      final RoadTileCache probe =
          RoadTileCache(directory: dir, clock: () => now)
            ..store(ways: ways(5500), tiles: key(5500));
      final int size = probe.totalBytes();
      expect(size, greaterThan(2000));
      dir.deleteSync(recursive: true);

      final int cap = size * 2 + size ~/ 2;
      final RoadTileCache cache =
          RoadTileCache(directory: dir, maxBytes: cap, clock: () => now)
            ..store(ways: ways(5500), tiles: key(5500));
      now = _at(t0 + 10);
      cache.store(ways: ways(5600), tiles: key(5600));
      now = _at(t0 + 20);
      expect(cache.load(key(5500)), isNotNull);
      now = _at(t0 + 30);
      cache.store(ways: ways(5700), tiles: key(5700));
      expect(cache.totalBytes(), lessThanOrEqualTo(cap));
      expect(cache.load(key(5500)), isNotNull);
      expect(cache.load(key(5700)), isNotNull);
      expect(cache.load(key(5600)), isNull);
    });
  });

  test('diskBeforeNetworkThenNetworkOnMiss', () async {
    const int t0 = 3000000;
    final _Script script = _Script(_at(t0))
      ..replies = <String, (int, String)>{_a: (200, _valid)};
    final RoadLookup lookup = RoadLookup(
      client: script.client,
      cache: RoadTileCache(directory: _tempDir(), clock: () => script.now),
    );
    Future<RoadLookupRoads> load() async {
      final RoadLookupResult result = await lookup.load(
        around: const GeoPoint(lat: 25.0005, lon: 55),
        radiusMeters: 500,
      );
      final RoadLookupKind kind = result.kind;
      if (kind is! RoadLookupRoads) {
        throw StateError('no roads');
      }
      return kind;
    }

    final RoadLookupRoads first = await load();
    expect(
      first.source,
      const SpeedLimitDataSource(SpeedLimitDataKind.network, host: _a),
    );
    expect(first.ways, hasLength(1));
    script
      ..takeCalls()
      ..now = _at(t0 + 3 * Duration.secondsPerDay)
      ..replies = <String, (int, String)>{};
    final RoadLookupRoads second = await load();
    expect(
      second.source,
      SpeedLimitDataSource(SpeedLimitDataKind.disk, date: _at(t0)),
    );
    expect(second.ways, hasLength(1));
    expect(script.calls, isEmpty);
  });

  test('sourceAndServerErrorLines', () {
    const int now = 10000000;
    String text(SpeedLimitDataSource source) =>
        SpeedLimitStatusFormatter.copyText(
          SpeedLimitStatus(
            requestDate: _at(now - 4),
            requestOutcome:
                const OverpassOutcome(OverpassOutcomeKind.invalidResponse),
            dataSource: source,
            serverErrors: const <OverpassServerError>[
              OverpassServerError('overpass-api.de', 'HTTP 502'),
            ],
          ),
          _at(now),
        );
    final String network = text(
      const SpeedLimitDataSource(
        SpeedLimitDataKind.network,
        host: 'overpass.private.coffee',
      ),
    );
    expect(
      network,
      contains('Road data source: Overpass server overpass.private.coffee'),
    );
    expect(network, contains('Server overpass-api.de: HTTP 502'));
    expect(
      network,
      contains('Overpass request: invalid response, 4 s ago'),
    );
    const int day = Duration.secondsPerDay;
    expect(
      text(
        SpeedLimitDataSource(
          SpeedLimitDataKind.disk,
          date: _at(now - 3 * day - 100),
        ),
      ),
      contains('Road data source: disk cache, 3 days old'),
    );
    expect(
      text(
        SpeedLimitDataSource(
          SpeedLimitDataKind.disk,
          date: _at(now - day - 5),
        ),
      ),
      contains('disk cache, 1 day old'),
    );
  });
}
