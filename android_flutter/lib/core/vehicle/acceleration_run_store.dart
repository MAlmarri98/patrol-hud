// acceleration_run_store.dart. Port of AccelerationRunStore.swift: one JSON file per finished run.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../interfaces.dart';

/// Runs live in `<directory>/run-<id>.json`, with the iPhone app's keys.
class FileAccelerationRunStore implements AccelerationRunStore {
  FileAccelerationRunStore({required this.directory});

  final String directory;
  Future<void> _tail = Future<void>.value();

  /// One file operation at a time, in call order.
  Future<T> _serial<T>(Future<T> Function() work) {
    final Future<T> result = _tail.then((_) => work());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  String _path(String id) => '$directory/run-$id.json';

  @override
  Future<void> save(AccelerationRun run) => _serial<void>(() async {
        await Directory(directory).create(recursive: true);
        final File temporary = File('${_path(run.id)}.tmp');
        await temporary.writeAsString(
          jsonEncode(accelerationRunToJson(run)),
          flush: true,
        );
        await temporary.rename(_path(run.id));
      });

  /// Newest first. Unreadable files are skipped.
  @override
  Future<List<AccelerationRun>> list() =>
      _serial<List<AccelerationRun>>(() async {
        final Directory folder = Directory(directory);
        final List<AccelerationRun> runs = <AccelerationRun>[];
        if (!await folder.exists()) return runs;
        await for (final FileSystemEntity entity in folder.list()) {
          if (entity is! File) continue;
          final String name = entity.uri.pathSegments.last;
          if (!name.startsWith('run-') || !name.endsWith('.json')) continue;
          try {
            runs.add(accelerationRunFromJson(
              jsonDecode(await entity.readAsString()),
            ));
          } on FormatException {
            continue;
          } on FileSystemException {
            continue;
          }
        }
        runs.sort((AccelerationRun a, AccelerationRun b) =>
            b.date.compareTo(a.date));
        return runs;
      });

  @override
  Future<void> delete(String id) => _serial<void>(() async {
        final File file = File(_path(id));
        if (await file.exists()) await file.delete();
      });
}

Map<String, Object?> accelerationRunToJson(AccelerationRun run) {
  final AccelerationResults r = run.results;
  return <String, Object?>{
    'id': run.id,
    'date': run.date.toUtc().toIso8601String(),
    'results': <String, Object?>{
      if (r.zeroTo100 != null) 'zeroTo100': r.zeroTo100,
      if (r.hundredTo200 != null) 'hundredTo200': r.hundredTo200,
      if (r.zeroTo200 != null) 'zeroTo200': r.zeroTo200,
      if (r.quarterMile != null) 'quarterMile': r.quarterMile,
      if (r.trapSpeedKmh != null) 'trapSpeedKmh': r.trapSpeedKmh,
    },
    'source': run.source.name,
  };
}

/// Throws [FormatException] for anything that is not a run.
AccelerationRun accelerationRunFromJson(Object? json) {
  if (json is! Map<String, Object?>) {
    throw const FormatException('Not an acceleration run');
  }
  final Object? id = json['id'];
  final Object? date = json['date'];
  final Object? results = json['results'];
  final AccelerationSource? source =
      AccelerationSource.values.asNameMap()[json['source']];
  if (id is! String ||
      date is! String ||
      results is! Map<String, Object?> ||
      source == null) {
    throw const FormatException('Incomplete acceleration run');
  }
  double? number(String key) {
    final Object? value = results[key];
    return value is num && value.isFinite ? value.toDouble() : null;
  }

  return AccelerationRun(
    id: id,
    date: DateTime.parse(date).toUtc(),
    results: AccelerationResults(
      zeroTo100: number('zeroTo100'),
      hundredTo200: number('hundredTo200'),
      zeroTo200: number('zeroTo200'),
      quarterMile: number('quarterMile'),
      trapSpeedKmh: number('trapSpeedKmh'),
    ),
    source: source,
  );
}
