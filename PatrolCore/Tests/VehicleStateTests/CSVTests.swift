// CSVTests.swift (WP3). RFC 4180 CSV export.
import Foundation
import Testing
import PIDDecoding
@testable import VehicleState

@Suite struct CSVTests {
    private let names: [MetricKey: (name: String, unit: String)] = [
        rpmKey: (name: "Engine speed", unit: "rpm"),
        coolantKey: (name: "Coolant", unit: "C"),
    ]

    private func lines(_ csv: String) -> [String] {
        var parts = csv.components(separatedBy: "\r\n")
        if parts.last == "" { parts.removeLast() }
        return parts
    }

    private func trip(rows: [TripRow]) -> Trip { Trip(start: at(0), end: at(10), rows: rows) }

    @Test func headerAndRows() {
        let t = trip(rows: [
            TripRow(date: at(0), values: [rpmKey: 750]),
            TripRow(date: at(1), values: [rpmKey: 760.5, coolantKey: 90]),
            TripRow(date: at(1.5), values: [coolantKey: 91]),
        ])
        let csv = CSVExporter.csv(t, names: names)
        #expect(csv.hasSuffix("\r\n"))
        let l = lines(csv)
        #expect(l.count == 4)
        #expect(l[0] == "time,elapsed_s,Engine speed (rpm),Coolant (C)")
        #expect(l[1] == "2027-01-15T08:00:00Z,0,750.0,")
        #expect(l[2] == "2027-01-15T08:00:01Z,1,760.5,90.0")
        #expect(l[3].hasSuffix(",1.5,,91.0"))
    }

    @Test func absentAndNonFiniteValuesAreEmptyCells() {
        let t = trip(rows: [TripRow(date: at(2), values: [rpmKey: .nan])])
        let l = lines(CSVExporter.csv(t, names: names))
        #expect(l[1] == "2027-01-15T08:00:02Z,2,,")
    }

    @Test func emptyTripIsHeaderOnly() {
        let l = lines(CSVExporter.csv(trip(rows: []), names: [rpmKey: (name: "Engine speed", unit: "rpm")]))
        #expect(l == ["time,elapsed_s,Engine speed (rpm)"])
    }

    @Test func emptyUnitHasNoParentheses() {
        let l = lines(CSVExporter.csv(trip(rows: []), names: [rpmKey: (name: "Engine speed", unit: "")]))
        #expect(l[0] == "time,elapsed_s,Engine speed")
    }

    @Test func quotingOfCommasAndQuotes() {
        let l = lines(CSVExporter.csv(trip(rows: []), names: [rpmKey: (name: "Speed, \"engine\"", unit: "rpm")]))
        #expect(l[0] == "time,elapsed_s,\"Speed, \"\"engine\"\" (rpm)\"")
        #expect(CSVExporter.escape("plain") == "plain")
        #expect(CSVExporter.escape("a,b") == "\"a,b\"")
        #expect(CSVExporter.escape("say \"hi\"") == "\"say \"\"hi\"\"\"")
        #expect(CSVExporter.escape("two\nlines") == "\"two\nlines\"")
        #expect(CSVExporter.escape("") == "")
    }

    @Test func columnOrderStandardThenCustomByName() {
        let zeta = UUID(), alpha = UUID()
        let names: [MetricKey: (name: String, unit: String)] = [
            .custom(zeta): (name: "Zeta", unit: ""),
            .custom(alpha): (name: "Alpha", unit: ""),
            coolantKey: (name: "Coolant", unit: "C"),
            rpmKey: (name: "RPM", unit: "rpm"),
        ]
        let t = trip(rows: [TripRow(date: at(0), values: [.custom(zeta): 1, .custom(alpha): 2, coolantKey: 3, rpmKey: 4])])
        let l = lines(CSVExporter.csv(t, names: names))
        #expect(l[0] == "time,elapsed_s,RPM (rpm),Coolant (C),Alpha,Zeta")
        #expect(l[1] == "2027-01-15T08:00:00Z,0,4.0,3.0,2.0,1.0")
    }

    @Test func keysOnlyInRowsStillGetAColumn() {
        let t = trip(rows: [TripRow(date: at(0), values: [speedKey: 50])])
        let l = lines(CSVExporter.csv(t, names: [:]))
        #expect(l[0].components(separatedBy: ",").count == 3)
        #expect(l[1].hasSuffix(",0,50.0"))
    }
}
