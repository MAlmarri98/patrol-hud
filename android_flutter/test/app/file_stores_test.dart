import 'dart:io';

import 'package:app/app/services/file_stores.dart';
import 'package:app/core/interfaces.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_services.dart';

void main() {
  late Directory folder;

  setUp(() => folder = Directory.systemTemp.createTempSync('stores'));
  tearDown(() => folder.deleteSync(recursive: true));

  FileSettingsStore store() => FileSettingsStore(
        path: '${folder.path}/settings.json',
        defaults: plainSettings,
        decode: (json) =>
            plainSettings.copyWith(keepAwake: json['keepAwake'] == true),
        encode: (settings) => <String, Object?>{'keepAwake': settings.keepAwake},
      );

  test('settings: defaults first, then the latest save', () async {
    expect(await store().load(), plainSettings);
    final AppSettings off = plainSettings.copyWith(keepAwake: false);
    final first = store();
    await Future.wait<void>(<Future<void>>[
      first.save(plainSettings.copyWith(keepAwake: true)),
      first.save(off),
    ]);
    expect((await store().load()).keepAwake, isFalse);
  });

  test('settings: a broken file gives the defaults', () async {
    File('${folder.path}/settings.json').writeAsStringSync('{oops');
    expect(await store().load(), plainSettings);
  });

  test('preferences survive a restart', () async {
    final path = '${folder.path}/prefs.json';
    final first = await FilePreferenceStore.open(path);
    first
      ..write('a', 1.5)
      ..write('b', true)
      ..write('b', null)
      ..write('last', true);
    expect(first.read('a'), 1.5);
    // The writes go to disk in the background, in order: the last one ends the wait.
    while (!File(path).existsSync() ||
        !File(path).readAsStringSync().contains('"last"')) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final second = await FilePreferenceStore.open(path);
    expect(second.read('a'), 1.5);
    expect(second.read('b'), isNull);
  });
}
