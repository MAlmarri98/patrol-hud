// adapter_store.dart. The remembered adapter, kept inside the settings file
// (Swift: AdapterStore.swift).

import '../../core/interfaces.dart';

class AdapterStore {
  const AdapterStore(this._settings);

  final SettingsStorage _settings;

  Future<AdapterRecord?> load() async => (await _settings.load()).adapter;

  Future<void> save(AdapterRecord? adapter) async {
    final settings = await _settings.load();
    await _settings.save(
      adapter == null
          ? settings.copyWith(forgetAdapter: true)
          : settings.copyWith(adapter: adapter),
    );
  }
}
