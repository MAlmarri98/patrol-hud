// TripStore.swift (WP3). Trip persistence: one JSON per trip + index.json.
import Foundation
import PIDDecoding

public protocol TripStore: Sendable {
    func save(_ t: Trip) throws
    func list() throws -> [TripSummaryRef]
    func load(_ id: UUID) throws -> Trip
    func delete(_ id: UUID) throws
}

/// Errors thrown by `FileTripStore`. (Added by WP0.)
public enum TripStoreError: Error, Sendable, Equatable {
    case notFound(UUID)
    case corrupted(String)
}

/// The caller passes a directory whose file protection is set (app: .completeUntilFirstUserAuthentication).
/// Layout: `trip-<UUID>.json` per trip plus `index.json` (summaries, newest first). The index is a cache:
/// if it is missing or unreadable, `list()` rebuilds it from the trip files. Unreadable trip files are skipped
/// when rebuilding. Writes are atomic.
public final class FileTripStore: TripStore, @unchecked Sendable {
    private let directory: URL
    private let lock = NSLock()

    public init(directory: URL) {
        self.directory = directory
    }

    public func save(_ t: Trip) throws {
        try locked {
            try ensureDirectory()
            let data = try Self.encoder().encode(t)
            try data.write(to: tripURL(t.id), options: .atomic)
            var refs = (try? readIndex()) ?? rebuildIndexRefs()
            refs.removeAll { $0.id == t.id }
            refs.append(TripSummaryRef(id: t.id, start: t.start, summary: t.summary))
            try writeIndex(refs)
        }
    }

    public func list() throws -> [TripSummaryRef] {
        try locked {
            if let refs = try? readIndex() { return Self.sorted(refs) }
            guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
            let refs = rebuildIndexRefs()
            if !refs.isEmpty { try? writeIndex(refs) }
            return Self.sorted(refs)
        }
    }

    public func load(_ id: UUID) throws -> Trip {
        try locked {
            let url = tripURL(id)
            guard FileManager.default.fileExists(atPath: url.path) else { throw TripStoreError.notFound(id) }
            do {
                return try Self.decoder().decode(Trip.self, from: Data(contentsOf: url))
            } catch {
                throw TripStoreError.corrupted("\(url.lastPathComponent): \(error)")
            }
        }
    }

    /// Deleting a trip that does not exist is not an error.
    public func delete(_ id: UUID) throws {
        try locked {
            let url = tripURL(id)
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            guard var refs = try? readIndex() else { return }
            refs.removeAll { $0.id == id }
            try writeIndex(refs)
        }
    }

    // MARK: - Private

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    private func tripURL(_ id: UUID) -> URL {
        directory.appendingPathComponent("trip-\(id.uuidString).json")
    }

    private var indexURL: URL { directory.appendingPathComponent("index.json") }

    private func ensureDirectory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func readIndex() throws -> [TripSummaryRef] {
        try Self.decoder().decode([TripSummaryRef].self, from: Data(contentsOf: indexURL))
    }

    private func writeIndex(_ refs: [TripSummaryRef]) throws {
        try ensureDirectory()
        try Self.encoder().encode(Self.sorted(refs)).write(to: indexURL, options: .atomic)
    }

    private func rebuildIndexRefs() -> [TripSummaryRef] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return [] }
        var refs: [TripSummaryRef] = []
        for name in names where name.hasPrefix("trip-") && name.hasSuffix(".json") {
            let url = directory.appendingPathComponent(name)
            if let data = try? Data(contentsOf: url), let trip = try? Self.decoder().decode(Trip.self, from: data) {
                refs.append(TripSummaryRef(id: trip.id, start: trip.start, summary: trip.summary))
            }
        }
        return refs
    }

    private static func sorted(_ refs: [TripSummaryRef]) -> [TripSummaryRef] {
        refs.sorted { ($0.start, $0.id.uuidString) > ($1.start, $1.id.uuidString) }
    }

    private static func encoder() -> JSONEncoder { JSONEncoder() }
    private static func decoder() -> JSONDecoder { JSONDecoder() }
}
