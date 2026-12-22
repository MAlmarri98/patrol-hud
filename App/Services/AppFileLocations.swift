// AppFileLocations.swift (WP6). Application Support / App Group URLs and file protection helpers.
import Foundation

enum AppFileLocations {
    /// All app files use this protection so they stay readable while locked (CarPlay).
    static let protection: FileProtectionType = .completeUntilFirstUserAuthentication

    /// Application Support, created on first use with `protection` applied.
    static func applicationSupport() -> URL {
        let url = URL.applicationSupportDirectory
        ensureDirectory(url)
        return url
    }

    static func settingsURL() -> URL {
        applicationSupport().appending(path: "settings.json")
    }

    static func tripsDirectory() -> URL {
        let url = applicationSupport().appending(path: "Trips", directoryHint: .isDirectory)
        ensureDirectory(url)
        return url
    }

    static func accelerationRunsDirectory() -> URL {
        let url = applicationSupport().appending(path: "AccelerationRuns", directoryHint: .isDirectory)
        ensureDirectory(url)
        return url
    }

    /// Creates the directory (if needed) and applies the file protection class. Failures are non-fatal.
    static func ensureDirectory(_ url: URL) {
        let fm = FileManager.default
        try? fm.createDirectory(at: url, withIntermediateDirectories: true,
                                attributes: [.protectionKey: protection])
        try? fm.setAttributes([.protectionKey: protection], ofItemAtPath: url.path)
    }
}
