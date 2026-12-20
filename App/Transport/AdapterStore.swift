// AdapterStore.swift (WP6). Reads and writes the remembered AdapterRecord via SettingsStore.
import Foundation
import VehicleState

@MainActor final class AdapterStore {
    private let settings: SettingsStore

    init(settings: SettingsStore) {
        self.settings = settings
    }

    func load() -> AdapterRecord? {
        settings.load().adapter
    }

    func save(_ record: AdapterRecord?) throws {
        var s = settings.load()
        s.adapter = record
        try settings.save(s)
    }
}
