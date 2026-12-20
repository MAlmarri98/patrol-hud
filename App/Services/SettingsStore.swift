// SettingsStore.swift (WP6). AppSettings as JSON in Application Support (.completeUntilFirstUserAuthentication).
import Foundation
import VehicleState

final class SettingsStore: Sendable {
    let url: URL

    init(url: URL = AppFileLocations.settingsURL()) {
        self.url = url
    }

    /// Returns `.defaults` when there is no file or it cannot be decoded.
    func load() -> AppSettings {
        guard let data = try? Data(contentsOf: url),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data)
        else { return .defaults }
        return settings
    }

    func save(_ settings: AppSettings) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(settings)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
