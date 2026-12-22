// AccelerationRunStore.swift. Saved acceleration runs, one small JSON file per run.
import Foundation

public struct AccelerationRun: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var date: Date
    public var results: AccelerationResults
    public var source: AccelerationSource

    public init(id: UUID = UUID(), date: Date, results: AccelerationResults, source: AccelerationSource) {
        self.id = id
        self.date = date
        self.results = results
        self.source = source
    }
}

public struct AccelerationRunStore: Sendable {
    private let directory: URL

    public init(directory: URL) { self.directory = directory }

    public func save(_ run: AccelerationRun) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(run).write(to: url(run.id), options: .atomic)
    }

    /// Newest first; unreadable files are skipped.
    public func list() -> [AccelerationRun] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.lastPathComponent.hasPrefix("run-") && $0.pathExtension == "json" }
            .compactMap { file in
                guard let data = try? Data(contentsOf: file) else { return nil }
                return try? JSONDecoder().decode(AccelerationRun.self, from: data)
            }
            .sorted { $0.date > $1.date }
    }

    /// Deleting a missing run is not an error.
    public func delete(_ id: UUID) throws {
        let file = url(id)
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        try FileManager.default.removeItem(at: file)
    }

    private func url(_ id: UUID) -> URL {
        directory.appendingPathComponent("run-\(id.uuidString).json")
    }
}
