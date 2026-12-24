// trip_store.dart. Port of TripStore.swift. One JSON file per trip plus index.json with the summaries. The
// index is only a cache: it is rebuilt from the trip files when missing or broken.

import 'dart:convert';
import 'dart:io';

import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';

enum TripStoreErrorKind { notFound, corrupted }

class TripStoreError extends Value implements Exception {
  /// [detail] is the trip id.
  const TripStoreError.notFound(this.detail) : kind = TripStoreErrorKind.notFound;

  /// [detail] says which file and why.
  const TripStoreError.corrupted(this.detail) : kind = TripStoreErrorKind.corrupted;

  final TripStoreErrorKind kind;
  final String detail;

  @override
  List<Object?> get props => <Object?>[kind, detail];

  @override
  String toString() => 'TripStoreError.${kind.name}: $detail';
}

class FileTripStore implements TripStore {
  FileTripStore({required this.directory});

  /// Created on the first save.
  final String directory;

  /// Operations run one after the other, so the index never loses an entry.
  Future<void> _tail = Future<void>.value();

  @override
  Future<void> save(Trip trip) => _serial<void>(() async {
        await Directory(directory).create(recursive: true);
        await _writeAtomically(_tripPath(trip.id), jsonEncode(TripCodec.toJson(trip)));
        final List<TripSummaryRef> refs = await _readIndex() ?? await _rebuild();
        await _writeIndex(<TripSummaryRef>[
          for (final TripSummaryRef ref in refs)
            if (ref.id != trip.id) ref,
          TripSummaryRef(trip.id, trip.start, trip.summary),
        ]);
      });

  @override
  Future<List<TripSummaryRef>> list() => _serial<List<TripSummaryRef>>(() async {
        final List<TripSummaryRef>? index = await _readIndex();
        if (index != null) return _sorted(index);
        if (!await Directory(directory).exists()) return <TripSummaryRef>[];
        final List<TripSummaryRef> refs = await _rebuild();
        if (refs.isNotEmpty) {
          try {
            await _writeIndex(refs);
          } on FileSystemException {
            // Storage full: the list is still right.
          }
        }
        return _sorted(refs);
      });

  @override
  Future<Trip> load(String id) => _serial<Trip>(() async {
        final File file = File(_tripPath(id));
        if (!await file.exists()) throw TripStoreError.notFound(id);
        try {
          return TripCodec.fromJson(jsonDecode(await file.readAsString()));
        } on Exception catch (error) {
          throw TripStoreError.corrupted('trip-$id.json: $error');
        }
      });

  /// Deleting a trip that does not exist is not an error.
  @override
  Future<void> delete(String id) => _serial<void>(() async {
        final File file = File(_tripPath(id));
        if (await file.exists()) await file.delete();
        final List<TripSummaryRef>? refs = await _readIndex();
        if (refs == null || !refs.any((TripSummaryRef ref) => ref.id == id)) return;
        await _writeIndex(<TripSummaryRef>[
          for (final TripSummaryRef ref in refs)
            if (ref.id != id) ref,
        ]);
      });

  Future<T> _serial<T>(Future<T> Function() body) {
    final Future<T> result = _tail.then<T>((_) => body());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  String _tripPath(String id) => '$directory/trip-$id.json';

  String get _indexPath => '$directory/index.json';

  static Future<void> _writeAtomically(String path, String text) async {
    final File fresh = File('$path.tmp');
    await fresh.writeAsString(text, flush: true);
    await fresh.rename(path);
  }

  Future<void> _writeIndex(List<TripSummaryRef> refs) => _writeAtomically(
        _indexPath,
        jsonEncode(<Object?>[for (final TripSummaryRef ref in _sorted(refs)) TripCodec.refToJson(ref)]),
      );

  /// Null when the index is missing or broken.
  Future<List<TripSummaryRef>?> _readIndex() async {
    try {
      final Object? json = jsonDecode(await File(_indexPath).readAsString());
      if (json is! List<Object?>) return null;
      return <TripSummaryRef>[for (final Object? item in json) TripCodec.refFromJson(item)];
    } on Exception {
      return null;
    }
  }

  /// Reads every trip file; unreadable ones are skipped.
  Future<List<TripSummaryRef>> _rebuild() async {
    final List<TripSummaryRef> refs = <TripSummaryRef>[];
    await for (final FileSystemEntity entity in Directory(directory).list()) {
      final String name = entity.path.split(RegExp(r'[/\\]')).last;
      if (entity is! File || !name.startsWith('trip-') || !name.endsWith('.json')) continue;
      try {
        final Trip trip = TripCodec.fromJson(jsonDecode(await entity.readAsString()));
        refs.add(TripSummaryRef(trip.id, trip.start, trip.summary));
      } on Exception {
        // A broken file must not hide the other trips.
      }
    }
    return refs;
  }

  /// Newest first.
  static List<TripSummaryRef> _sorted(List<TripSummaryRef> refs) => List<TripSummaryRef>.of(refs)
    ..sort((TripSummaryRef a, TripSummaryRef b) {
      final int byStart = b.start.compareTo(a.start);
      return byStart != 0 ? byStart : b.id.compareTo(a.id);
    });
}

/// JSON with the keys of the iPhone app. Reading throws [FormatException] when a required part is wrong.
abstract final class TripCodec {
  static Map<String, Object?> toJson(Trip trip) => <String, Object?>{
        'id': trip.id,
        'start': _date(trip.start),
        if (trip.end case final DateTime end) 'end': _date(end),
        'rows': <Object?>[
          for (final TripRow row in trip.rows)
            <String, Object?>{'date': _date(row.date), 'values': _valuesToJson(row.values)},
        ],
        'summary': _summaryToJson(trip.summary),
      };

  static Trip fromJson(Object? json) {
    final Map<String, Object?> map = _map(json);
    final Object? rows = map['rows'];
    if (rows is! List<Object?>) throw const FormatException('rows missing');
    return Trip(
      id: _id(map['id']),
      start: _requiredDate(map['start']),
      end: map['end'] == null ? null : _requiredDate(map['end']),
      rows: <TripRow>[for (final Object? row in rows) _row(row)],
      summary: _summary(map['summary']),
    );
  }

  static Map<String, Object?> refToJson(TripSummaryRef ref) => <String, Object?>{
        'id': ref.id,
        'start': _date(ref.start),
        'summary': _summaryToJson(ref.summary),
      };

  static TripSummaryRef refFromJson(Object? json) {
    final Map<String, Object?> map = _map(json);
    return TripSummaryRef(_id(map['id']), _requiredDate(map['start']), _summary(map['summary']));
  }

  /// Key, value, key, value: how Swift writes a dictionary whose keys are not strings.
  static List<Object?> _valuesToJson(Map<MetricKey, double> values) => <Object?>[
        for (final MapEntry<MetricKey, double> entry in values.entries)
          if (entry.value.isFinite) ...<Object?>[metricKeyToJson(entry.key), entry.value],
      ];

  static TripRow _row(Object? json) {
    final Map<String, Object?> map = _map(json);
    final Object? list = map['values'];
    if (list is! List<Object?>) throw const FormatException('values missing');
    final Map<MetricKey, double> values = <MetricKey, double>{};
    for (int i = 0; i + 1 < list.length; i += 2) {
      final MetricKey? key = metricKeyFromJson(list[i]);
      final double? value = _number(list[i + 1]);
      if (key != null && value != null) values[key] = value;
    }
    return TripRow(_requiredDate(map['date']), values);
  }

  /// Duration in seconds.
  static Map<String, Object?> _summaryToJson(TripSummary s) => <String, Object?>{
        'duration': s.duration.timeInterval,
        'distanceKm': _number(s.distanceKm),
        'maxRPM': _number(s.maxRPM),
        'maxCoolant': _number(s.maxCoolant),
        'minVoltage': _number(s.minVoltage),
        'fuelLiters': _number(s.fuelLiters),
        'avgLitersPer100': _number(s.avgLitersPer100),
      };

  static TripSummary _summary(Object? json) {
    final Map<String, Object?> map = _map(json);
    return TripSummary(
      duration: durationFromSeconds(_number(map['duration']) ?? 0),
      distanceKm: _number(map['distanceKm']),
      maxRPM: _number(map['maxRPM']),
      maxCoolant: _number(map['maxCoolant']),
      minVoltage: _number(map['minVoltage']),
      fuelLiters: _number(map['fuelLiters']),
      avgLitersPer100: _number(map['avgLitersPer100']),
    );
  }

  static Map<String, Object?> _map(Object? json) =>
      json is Map<String, Object?> ? json : throw const FormatException('object expected');

  static String _id(Object? json) =>
      json is String && json.isNotEmpty ? json : throw const FormatException('id missing');

  static String _date(DateTime date) => date.toUtc().toIso8601String();

  static DateTime _requiredDate(Object? json) =>
      json is String ? DateTime.parse(json).toUtc() : throw const FormatException('date missing');

  /// Null when missing or not finite (JSON has no such numbers).
  static double? _number(Object? json) => json is num && json.isFinite ? json.toDouble() : null;
}
