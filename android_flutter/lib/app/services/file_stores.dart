// file_stores.dart. settings.json and prefs.json in the private documents folder
// (Swift: SettingsStore.swift and UserDefaults).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../core/interfaces.dart';

/// Writes one text file. Writes keep their order, and an interrupted one leaves the old file whole.
class OrderedFileWriter {
  OrderedFileWriter(this.path);

  final String path;
  Future<void> _tail = Future<void>.value();

  /// Never throws.
  Future<void> write(String text) => _tail = _tail.then((_) => _write(text));

  Future<void> _write(String text) async {
    try {
      final file = File(path);
      await file.parent.create(recursive: true);
      final fresh = File('$path.tmp');
      await fresh.writeAsString(text, flush: true);
      await fresh.rename(path);
    } catch (_) {
      // Storage full: the old file stays.
    }
  }

  /// The decoded JSON, or null when the file is missing or broken.
  Future<Object?> read() async {
    await _tail;
    try {
      return jsonDecode(await File(path).readAsString());
    } catch (_) {
      return null;
    }
  }
}

/// Pretty printed with sorted keys, like the iPhone app.
String sortedJson(Object? value) =>
    const JsonEncoder.withIndent('  ').convert(_sorted(value));

Object? _sorted(Object? value) {
  if (value is Map<String, Object?>) {
    final keys = value.keys.toList()..sort();
    return <String, Object?>{for (final key in keys) key: _sorted(value[key])};
  }
  if (value is List<Object?>) {
    return <Object?>[for (final item in value) _sorted(item)];
  }
  return value;
}

class FileSettingsStore implements SettingsStorage {
  FileSettingsStore({
    required String path,
    required this.defaults,
    required this.decode,
    required this.encode,
  }) : _file = OrderedFileWriter(path);

  final AppSettings defaults;
  final AppSettings Function(Map<String, Object?> json) decode;
  final Map<String, Object?> Function(AppSettings settings) encode;
  final OrderedFileWriter _file;
  AppSettings? _latest;

  @override
  Future<AppSettings> load() async {
    final known = _latest;
    if (known != null) return known;
    final json = await _file.read();
    var loaded = defaults;
    if (json is Map<String, Object?>) {
      try {
        loaded = decode(json);
      } catch (_) {
        loaded = defaults;
      }
    }
    // A save during the read is newer.
    return _latest ??= loaded;
  }

  @override
  Future<void> save(AppSettings settings) async {
    _latest = settings;
    final String text;
    try {
      text = sortedJson(encode(settings));
    } catch (_) {
      return;
    }
    await _file.write(text);
  }
}

class FilePreferenceStore implements PreferenceStorage {
  FilePreferenceStore._(this._file, this._values);

  static Future<FilePreferenceStore> open(String path) async {
    final file = OrderedFileWriter(path);
    final json = await file.read();
    return FilePreferenceStore._(
      file,
      json is Map<String, Object?>
          ? Map<String, Object?>.of(json)
          : <String, Object?>{},
    );
  }

  final OrderedFileWriter _file;
  final Map<String, Object?> _values;

  @override
  Object? read(String key) => _values[key];

  @override
  void write(String key, Object? value) {
    if (value == null) {
      _values.remove(key);
    } else {
      _values[key] = value;
    }
    final String text;
    try {
      text = sortedJson(_values);
    } catch (_) {
      _values.remove(key);
      return;
    }
    unawaited(_file.write(text));
  }
}
