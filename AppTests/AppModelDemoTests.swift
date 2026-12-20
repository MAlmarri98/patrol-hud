// AppModelDemoTests.swift (WP6). Demo session reaches .polling with values; stop makes values stale.
import Foundation
import Testing
import PIDDecoding
import ELM327
import VehicleState
@testable import PatrolHUD

@MainActor
struct AppModelDemoTests {
    private func makeModel() -> AppModel {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let store = SettingsStore(url: base.appendingPathComponent("settings.json"))
        return AppModel(settingsStore: store, trips: FileTripStore(directory: base.appendingPathComponent("trips")))
    }

    @Test func modelStartsIdle() {
        let model = makeModel()
        #expect(model.sessionState == .idle)
    }

    @Test func demoSessionReachesPollingAndStopMakesValuesStale() async throws {
        let model = makeModel()
        model.settings.transport = .demo(.driving)
        model.startSession()

        var polling = false
        for _ in 0 ..< 200 {          // up to 10 s
            if model.sessionState == .polling { polling = true; break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(polling)

        var gotRPM = false
        for _ in 0 ..< 100 {
            if model.snapshot.reading(.standard(.rpm)).value != nil { gotRPM = true; break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(gotRPM)

        model.stopSession()
        #expect(model.sessionState == .idle)
        #expect(model.snapshot.reading(.standard(.rpm)).value == nil)
    }
}
