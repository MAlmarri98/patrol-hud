// CoreTypesTests.swift (WP0). Tests for PIDDecoding/CoreTypes.swift.
import Foundation
import Testing
@testable import PIDDecoding

@Suite struct CoreTypesTests {
    @Test func pidCommandIsUppercaseHex() {
        #expect(PID(mode: 0x01, code: 0x0C).command == "010C")
        #expect(PID(mode: 0x01, code: 0xA6).command == "01A6")
    }

    @Test func missingReading() {
        #expect(Reading.missing.status == .missing)
        #expect(Reading.missing.value == nil)
    }

    @Test func durationTimeInterval() {
        #expect(Duration.milliseconds(1500).timeInterval == 1.5)
        let d = Date(timeIntervalSince1970: 0)
        #expect(d.adding(.seconds(2)) == Date(timeIntervalSince1970: 2))
    }

    @Test func metricKeyCodableRoundTrip() throws {
        let keys: [MetricKey] = [.standard(.rpm), .custom(UUID())]
        let data = try JSONEncoder().encode(keys)
        #expect(try JSONDecoder().decode([MetricKey].self, from: data) == keys)
    }

    @Test func manualTimeAdvancesWithoutSleepers() async {
        let start = Date(timeIntervalSince1970: 1000)
        let clock = ManualTimeSource(start: start)
        await clock.advance(by: .seconds(5))
        #expect(clock.now() == start.addingTimeInterval(5))
    }

    @Test func manualTimeResumesSleeperOnlyWhenDue() async throws {
        let start = Date(timeIntervalSince1970: 1000)
        let clock = ManualTimeSource(start: start)
        let task = Task { try await clock.sleep(for: .seconds(3)); return clock.now() }
        while clock.pendingSleepers == 0 { await Task.yield() }
        await clock.advance(by: .seconds(2))
        #expect(clock.pendingSleepers == 1)
        await clock.advance(by: .seconds(2))
        let woke = try await task.value
        #expect(woke == start.addingTimeInterval(3))
        #expect(clock.now() == start.addingTimeInterval(4))
    }

    @Test func manualTimeCancellationThrows() async {
        let clock = ManualTimeSource(start: Date(timeIntervalSince1970: 0))
        let task = Task { try await clock.sleep(for: .seconds(60)) }
        while clock.pendingSleepers == 0 { await Task.yield() }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(clock.pendingSleepers == 0)
    }

    @Test func standardPIDsCoverEveryMetric() {
        for id in MetricID.allCases {
            #expect(StandardPIDs.spec(id).id == id)
        }
    }
}
