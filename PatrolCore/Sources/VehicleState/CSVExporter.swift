// CSVExporter.swift (WP3). ISO8601 time, elapsed_s, one column per metric, empty cell if absent, RFC 4180 quoting.
import Foundation
import PIDDecoding

public enum CSVExporter {
    /// Header `time,elapsed_s,<name (unit)>...`; CRLF line endings (RFC 4180), every line CRLF-terminated.
    /// Columns: every key in `names` or in any row. Standard metrics first (MetricID order), then custom
    /// metrics by name, then id. Keys missing from `names` use the standard spec name / the UUID.
    /// time is ISO 8601 UTC; elapsed_s is seconds since trip start (3 decimals max); values use Swift's
    /// shortest round-trip form ("." separator); a missing or non-finite value is an empty cell.
    public static func csv(_ t: Trip, names: [MetricKey: (name: String, unit: String)]) -> String {
        var keySet = Set(names.keys)
        for row in t.rows { keySet.formUnion(row.values.keys) }
        let columns = orderedColumns(keySet, names: names)

        var lines: [String] = []
        lines.reserveCapacity(t.rows.count + 1)
        var header = ["time", "elapsed_s"]
        for key in columns { header.append(headerLabel(key, names: names)) }
        lines.append(header.map(escape).joined(separator: ","))

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        iso.timeZone = TimeZone(identifier: "UTC")
        for row in t.rows {
            var fields = [iso.string(from: row.date), elapsed(row.date.timeIntervalSince(t.start))]
            for key in columns {
                if let v = row.values[key], v.isFinite {
                    fields.append(String(describing: v))
                } else {
                    fields.append("")
                }
            }
            lines.append(fields.map(escape).joined(separator: ","))
        }
        return lines.map { $0 + "\r\n" }.joined()
    }

    /// RFC 4180: quote a field containing a comma, a double quote, CR or LF; double embedded quotes.
    public static func escape(_ field: String) -> String {
        let needsQuotes = field.contains { $0 == "," || $0 == "\"" || $0 == "\r" || $0 == "\n" || $0 == "\r\n" }
        guard needsQuotes else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    // MARK: - Private

    private static func orderedColumns(_ keys: Set<MetricKey>,
                                       names: [MetricKey: (name: String, unit: String)]) -> [MetricKey] {
        var standard: [MetricKey] = []
        for id in MetricID.allCases where keys.contains(.standard(id)) { standard.append(.standard(id)) }
        var custom: [(name: String, id: UUID)] = []
        for key in keys {
            if case .custom(let id) = key { custom.append((names[key]?.name ?? id.uuidString, id)) }
        }
        custom.sort { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) }
        return standard + custom.map { .custom($0.id) }
    }

    private static func headerLabel(_ key: MetricKey, names: [MetricKey: (name: String, unit: String)]) -> String {
        let name: String
        let unit: String
        if let n = names[key] {
            name = n.name
            unit = n.unit
        } else {
            switch key {
            case .standard(let id):
                let spec = StandardPIDs.spec(id)
                name = spec.name
                unit = spec.unit
            case .custom(let id):
                name = id.uuidString
                unit = ""
            }
        }
        return unit.isEmpty ? name : "\(name) (\(unit))"
    }

    private static func elapsed(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite else { return "" }
        var text = ReadingFormatter.number(seconds, decimals: 3) ?? ""
        if text.contains(".") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        return text
    }
}
