// TripStoreTests.swift (WP3). FileTripStore in a temporary directory.
import Foundation
import Testing
import PIDDecoding
@testable import VehicleState

private func isCorrupted(_ e: Error) -> Bool { if case TripStoreError.corrupted = e { return true } else { return false } }

@Suite struct FileTripStoreTests {
    private func makeDir() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("patrolhud-tests-\(UUID().uuidString)")
    }

    private func makeTrip(start: Double, maxRPM: Double = 3000) -> Trip {
        Trip(start: at(start), end: at(start + 60),
             rows: [TripRow(date: at(start), values: [rpmKey: 800, coolantKey: 85.5]),
                    TripRow(date: at(start + 1), values: [rpmKey: 900])],
             summary: TripSummary(duration: .seconds(60), distanceKm: 1.25, maxRPM: maxRPM, maxCoolant: 90,
                                  minVoltage: 13.9))
    }

    @Test func listOnMissingDirectoryIsEmpty() throws {
        let store = FileTripStore(directory: makeDir())
        #expect(try store.list().isEmpty)
    }

    @Test func saveListLoadRoundTrip() throws {
        let dir = makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FileTripStore(directory: dir)
        let trip = makeTrip(start: 100)
        try store.save(trip)
        let refs = try store.list()
        #expect(refs.count == 1)
        #expect(refs[0].id == trip.id)
        #expect(refs[0].start == trip.start)
        #expect(refs[0].summary == trip.summary)
        let loaded = try store.load(trip.id)
        #expect(loaded.id == trip.id)
        #expect(loaded.start == trip.start)
        #expect(loaded.end == trip.end)
        #expect(loaded.rows == trip.rows)
        #expect(loaded.summary == trip.summary)
    }

    @Test func listIsNewestFirst() throws {
        let dir = makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FileTripStore(directory: dir)
        let a = makeTrip(start: 100), b = makeTrip(start: 300), c = makeTrip(start: 200)
        for t in [a, b, c] { try store.save(t) }
        #expect(try store.list().map(\.id) == [b.id, c.id, a.id])
    }

    @Test func overwritingASaveUpdatesTheIndex() throws {
        let dir = makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FileTripStore(directory: dir)
        var trip = makeTrip(start: 100)
        try store.save(trip)
        trip.summary.maxRPM = 4500
        try store.save(trip)
        let refs = try store.list()
        #expect(refs.count == 1)
        #expect(refs[0].summary.maxRPM == 4500)
        #expect(try store.load(trip.id).summary.maxRPM == 4500)
    }

    @Test func deleteRemovesTheTripAndIsIdempotent() throws {
        let dir = makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FileTripStore(directory: dir)
        let a = makeTrip(start: 100), b = makeTrip(start: 200)
        try store.save(a)
        try store.save(b)
        try store.delete(a.id)
        #expect(try store.list().map(\.id) == [b.id])
        #expect(throws: TripStoreError.notFound(a.id)) { try store.load(a.id) }
        try store.delete(a.id)
        try store.delete(UUID())
        #expect(try store.list().count == 1)
    }

    @Test func deleteOnMissingDirectoryDoesNotThrow() throws {
        let store = FileTripStore(directory: makeDir())
        try store.delete(UUID())
    }

    @Test func loadUnknownIdThrowsNotFound() throws {
        let dir = makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FileTripStore(directory: dir)
        let id = UUID()
        #expect(throws: TripStoreError.notFound(id)) { try store.load(id) }
    }

    @Test func indexIsRebuiltWhenMissing() throws {
        let dir = makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FileTripStore(directory: dir)
        let a = makeTrip(start: 100), b = makeTrip(start: 200)
        try store.save(a)
        try store.save(b)
        try FileManager.default.removeItem(at: dir.appendingPathComponent("index.json"))
        #expect(try store.list().map(\.id) == [b.id, a.id])
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("index.json").path))
    }

    @Test func indexIsRebuiltWhenCorruptAndBadTripFilesAreSkipped() throws {
        let dir = makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FileTripStore(directory: dir)
        let a = makeTrip(start: 100), b = makeTrip(start: 200)
        try store.save(a)
        try store.save(b)
        try Data("not json".utf8).write(to: dir.appendingPathComponent("index.json"))
        try Data("{ broken".utf8).write(to: dir.appendingPathComponent("trip-\(UUID().uuidString).json"))
        #expect(try store.list().map(\.id) == [b.id, a.id])
    }

    @Test func corruptTripFileThrowsCorrupted() throws {
        let dir = makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FileTripStore(directory: dir)
        let trip = makeTrip(start: 100)
        try store.save(trip)
        try Data("garbage".utf8).write(to: dir.appendingPathComponent("trip-\(trip.id.uuidString).json"))
        #expect { try store.load(trip.id) } throws: { isCorrupted($0) }
    }

    @Test func customMetricKeysSurviveStorage() throws {
        let dir = makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FileTripStore(directory: dir)
        let custom = MetricKey.custom(UUID())
        let trip = Trip(start: at(0), end: at(5), rows: [TripRow(date: at(0), values: [custom: 12.5, rpmKey: 800])])
        try store.save(trip)
        #expect(try store.load(trip.id).rows == trip.rows)
    }
}
