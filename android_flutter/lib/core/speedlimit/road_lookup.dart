import '../interfaces.dart';
import 'bundled_speed_limit_data.dart';
import 'overpass_client.dart';
import 'road_tile_cache.dart';
import 'speed_limit.dart';

sealed class RoadLookupKind {
  const RoadLookupKind();
}

class RoadLookupRoads extends RoadLookupKind {
  const RoadLookupRoads(this.ways, this.box, this.source);

  final List<SpeedLimitWay> ways;
  final GeoBox box;
  final SpeedLimitDataSource source;
}

class RoadLookupFailed extends RoadLookupKind {
  const RoadLookupFailed(this.outcome);

  final OverpassOutcome outcome;
}

class RoadLookupThrottled extends RoadLookupKind {
  const RoadLookupThrottled();
}

class RoadLookupResult {
  const RoadLookupResult(
    this.kind, {
    this.errors = const <OverpassServerError>[],
    this.nextRetry,
  });

  final RoadLookupKind kind;
  final List<OverpassServerError> errors;
  final DateTime? nextRetry;
}

/// Finds the roads around a point: built-in data first, then the disk cache,
/// then the Overpass servers.
class RoadLookup {
  RoadLookup({required this.client, this.cache, this.bundled});

  final OverpassClient client;
  final RoadTileCache? cache;
  final BundledSpeedLimitData? bundled;

  Future<RoadLookupResult> load({
    required GeoPoint around,
    required double radiusMeters,
    CancelToken? cancel,
  }) async {
    final List<RoadTileKey> tiles = RoadTileCache.tiles(
      OverpassCodec.bbox(around: around, radiusMeters: radiusMeters),
    );
    final GeoBox box = RoadTileCache.box(tiles);

    final BundledSpeedLimitData? data = bundled;
    if (data != null) {
      final List<SpeedLimitWay> ways = data.waysInTiles(tiles);
      final SpeedLimitResolution match = SpeedLimitResolver.resolution(
        ways: ways,
        at: around,
        courseDegrees: null,
      );
      if (match.result != null || match.ignored != null) {
        return RoadLookupResult(
          RoadLookupRoads(
            ways,
            box,
            SpeedLimitDataSource(
              SpeedLimitDataKind.bundled,
              date: data.dataDate,
            ),
          ),
        );
      }
    }

    final RoadTileLoad? saved = cache?.load(tiles);
    if (saved != null) {
      return RoadLookupResult(
        RoadLookupRoads(
          saved.ways,
          box,
          SpeedLimitDataSource(
            SpeedLimitDataKind.disk,
            date: saved.oldestFetch,
          ),
        ),
      );
    }

    final OverpassClientResult reply = await client.request(
      OverpassCodec.queryBody(
        minLat: box.minLat,
        minLon: box.minLon,
        maxLat: box.maxLat,
        maxLon: box.maxLon,
      ),
      cancel: cancel,
    );
    final RoadLookupKind kind;
    switch (reply.kind) {
      case OverpassData(:final data, :final serverHost):
        final List<SpeedLimitWay> ways = OverpassCodec.parseWays(data);
        cache?.store(ways: ways, tiles: tiles);
        kind = RoadLookupRoads(
          ways,
          box,
          SpeedLimitDataSource(SpeedLimitDataKind.network, host: serverHost),
        );
      case OverpassFailed(:final outcome):
        kind = RoadLookupFailed(outcome);
      case OverpassThrottled():
        kind = const RoadLookupThrottled();
    }
    return RoadLookupResult(
      kind,
      errors: reply.errors,
      nextRetry: reply.nextRetry,
    );
  }
}
