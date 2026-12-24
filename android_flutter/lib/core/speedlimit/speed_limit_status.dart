import '../interfaces.dart';
import 'overpass_client.dart';

/// One line of the speed limit section in Diagnostics.
typedef SpeedLimitStatusLine = ({String label, String value});

abstract final class SpeedLimitStatusFormatter {
  static String isoDate(DateTime date) {
    final DateTime utc = date.toUtc();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${utc.year.toString().padLeft(4, '0')}-'
        '${two(utc.month)}-${two(utc.day)}';
  }

  static String copyText(SpeedLimitStatus status, DateTime now) =>
      'Speed limit status\n${lines(status, now).map(
            (SpeedLimitStatusLine line) => '${line.label}: ${line.value}',
          ).join('\n')}';

  static List<SpeedLimitStatusLine> lines(
    SpeedLimitStatus status,
    DateTime now,
  ) {
    final List<SpeedLimitStatusLine> result = <SpeedLimitStatusLine>[];
    void add(String label, String value) =>
        result.add((label: label, value: value));

    add(
      'Feature',
      status.enabled ? 'On, tolerance ${status.toleranceKmh} km/h' : 'Off',
    );
    final SpeedLimitInactiveReason? reason = status.inactiveReason;
    add(
      'Lookup',
      status.lookupActive
          ? 'Active'
          : 'Inactive${reason == null ? '' : ' (${reason.text})'}',
    );
    if (status.isDemo) {
      add(
        'Source',
        'Demo mode: speed is simulated; the limit uses the device GPS, '
            'which does not follow the demo route',
      );
    }
    add(
      'Location permission',
      switch (status.permission) {
        LocationPermission.notAsked => 'not asked',
        LocationPermission.denied => 'denied',
        LocationPermission.granted => 'when in use',
      },
    );
    add('Last GPS fix', _fixText(status, now));
    add('Overpass request', requestText(status, now));
    final SpeedLimitDataSource? source = status.dataSource;
    if (source != null) {
      add('Road data source', _sourceText(source, now));
    }
    for (final OverpassServerError error in status.serverErrors) {
      add('Server ${error.host}', error.message);
    }
    final double? area = status.cachedAreaMeters;
    add('Cached area', area == null ? 'none' : '${_whole(area)} m across');

    final SpeedLimitNearestRoad? nearest = status.nearest;
    if (nearest == null) {
      add(
        'Nearest road',
        'none in cache (roads without a maxspeed tag are not fetched)',
      );
    } else {
      final String? name = nearest.name;
      final String? highway = nearest.highway;
      add(
        'Nearest road',
        name != null && highway != null
            ? '$name ($highway)'
            : name ?? highway ?? 'unnamed road',
      );
      add(
        'Distance',
        '${_whole(nearest.distanceMeters)} m, '
            '${nearest.withinMatchDistance ? 'within' : 'outside'} 30 m match',
      );
      add('maxspeed tag', nearest.rawMaxspeed ?? 'none');
    }

    final double? speed = status.speedKmh;
    add(
      'Speed used',
      speed == null
          ? 'unknown'
          : '${_whole(speed)} km/h (${status.speedSource ?? '-'})',
    );
    final SpeedLimitIgnoredRoad? ignored = status.ignoredRoad;
    if (ignored != null) {
      add(
        'Ignored road',
        '${ignored.name ?? 'unnamed road'} '
            '${_whole(ignored.limitKmh)} km/h ignored (<60)',
      );
    }
    final double? limit = status.limitKmh;
    if (limit != null) {
      add('Current limit', '${_whole(limit)} km/h');
      if (status.limitIsApproximate) {
        final double? distance = status.limitDistanceMeters;
        add(
          'Limit source',
          'approximate: nearest main road '
              '${status.limitWayName ?? 'unnamed road'}, '
              '${distance == null ? '?' : _whole(distance)} m',
        );
      }
    } else {
      add(
        'Current limit',
        ignored != null ? 'none (no main road in range)' : 'unknown',
      );
    }
    add('Over limit', status.isOver ? 'Yes' : 'No');
    return result;
  }

  static String requestText(SpeedLimitStatus status, DateTime now) {
    final OverpassOutcome? outcome = status.requestOutcome;
    if (status.dataSource?.kind == SpeedLimitDataKind.bundled &&
        outcome == null &&
        !status.requestInFlight) {
      return 'not needed (built-in data)';
    }
    final List<String> parts = <String>[];
    if (status.requestInFlight) {
      parts.add('in flight');
    }
    if (outcome != null) {
      parts.add(outcome.text);
      final DateTime? date = status.requestDate;
      if (date != null) {
        parts.add('${_age(date, now)} s ago');
      }
    } else if (!status.requestInFlight) {
      parts.add('none yet');
    }
    final DateTime? retry = status.nextRetryDate;
    if (outcome?.kind != OverpassOutcomeKind.ok &&
        retry != null &&
        retry.isAfter(now)) {
      final int seconds =
          (retry.difference(now).inMilliseconds / 1000).ceil();
      parts.add('throttled, next retry in $seconds s');
    }
    return parts.join(', ');
  }

  static String _fixText(SpeedLimitStatus status, DateTime now) {
    final DateTime? date = status.fixDate;
    if (date == null) {
      return 'none';
    }
    final double? accuracy = status.fixAccuracyMeters;
    final double? course = status.courseDegrees;
    return 'accuracy ${accuracy == null ? '-' : '${_whole(accuracy)} m'}, '
        'age ${_age(date, now)} s, '
        'course ${course == null ? '-' : '${_whole(course)} deg'}';
  }

  static String _sourceText(SpeedLimitDataSource source, DateTime now) {
    final DateTime? date = source.date;
    switch (source.kind) {
      case SpeedLimitDataKind.bundled:
        return 'built-in UAE data (OSM, '
            '${date == null ? '-' : isoDate(date)})';
      case SpeedLimitDataKind.network:
        return 'Overpass server ${source.host ?? '-'}';
      case SpeedLimitDataKind.disk:
        final int days =
            date == null ? 0 : _age(date, now) ~/ Duration.secondsPerDay;
        return 'disk cache, $days ${days == 1 ? 'day' : 'days'} old';
    }
  }

  static int _age(DateTime date, DateTime now) {
    final int seconds = now.difference(date).inSeconds;
    return seconds < 0 ? 0 : seconds;
  }

  static String _whole(double value) =>
      value.isFinite ? value.round().toString() : '-';
}
