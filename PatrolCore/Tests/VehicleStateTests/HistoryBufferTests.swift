import Foundation
import Testing
import PIDDecoding
@testable import VehicleState

@Suite struct HistoryBufferTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func boundedByAgeAndCount() {
        var slow = HistoryBuffer()
        for i in 0..<2_000 { slow.add(1, at: t0 + Double(i), maxGap: 5) }
        #expect(slow.count == 901)
        var quick = HistoryBuffer()
        for i in 0..<20_000 { quick.add(1, at: t0 + Double(i) * 0.1, maxGap: 5) }
        #expect(quick.count <= HistoryBuffer.maxPoints)
        let p = quick.points(since: .distantPast)
        #expect(zip(p, p.dropFirst()).allSatisfy { $1.date.timeIntervalSince($0.date) >= 0.39 })
        #expect(p.last!.date.timeIntervalSince(p.first!.date) <= HistoryBuffer.maxAge)
    }

    @Test func gapsSurviveAndAreNeverJoined() {
        var b = HistoryBuffer()
        b.add(1, at: t0, maxGap: 30)
        b.add(2, at: t0 + 24, maxGap: 30)
        b.add(3, at: t0 + 60, maxGap: 30)
        b.markGap()
        b.add(4, at: t0 + 60.1, maxGap: 30)   // too close, gap stays pending
        b.add(5, at: t0 + 61, maxGap: 30)
        let p = b.points(since: t0)
        #expect(p.map(\.value) == [1, 2, 3, 5])
        #expect(p.map(\.segment) == [0, 0, 1, 2])
        #expect(b.points(since: t0 + 30).map(\.value) == [3, 5])
    }

    @Test func badValuesIgnored() {
        var b = HistoryBuffer()
        b.add(1, at: t0, maxGap: 5)
        b.add(.nan, at: t0 + 1, maxGap: 5)
        b.add(9, at: t0 - 1, maxGap: 5)
        #expect(b.points(since: .distantPast).map(\.value) == [1])
    }

    @Test func storeTracksAndPrunes() {
        var store = HistoryStore()
        let a = WidgetSource.metric(.standard(.coolant)), b = WidgetSource.phone(.altitude)
        store.add(a, 1, at: t0)
        #expect(store.points(a, since: t0).isEmpty)
        store.track([a, b])
        store.add(a, 1, at: t0)
        store.add(b, 1, at: t0)
        store.track([b])
        store.add(a, 2, at: t0 + 1)
        #expect(store.points(a, since: t0).count == 1)
        store.track([a, b])   // Undo
        store.add(a, 3, at: t0 + 2)
        #expect(store.points(a, since: t0).map(\.segment) == [0, 1])
        store.prune(keeping: [b])
        #expect(store.points(a, since: t0).isEmpty)
        #expect(store.points(b, since: t0).count == 1)
    }
}
