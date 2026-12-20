// ResponseParser.swift (WP2). Turns one raw ELM327 response into a typed value.
import Foundation
import PIDDecoding

public enum ELMResponse: Sendable, Equatable {
    case ok
    /// ATI, ATDPN, ATRV, ...
    case text(String)
    /// One payload per ECU line, starting with the service echo byte (e.g. 41 0C 1A F8); ISO-TP multi-frame
    /// is reassembled.
    case data([[UInt8]])
    case noData, unableToConnect, busInitError, stopped, canError, bufferFull, busBusy
    /// "?"
    case unknownCommand
    case error(String)
}

public enum ResponseParser {
    /// `.error` message used when hex lines were received but none answers the request. The client treats this as
    /// a stale/late response and keeps waiting instead of attributing it to the current request.
    public static let mismatchMessage = "mismatched response"

    /// Strips "SEARCHING...", "BUS INIT: ...OK", echo lines. Accepts spaced/unspaced hex. Handles CAN multi-frame
    /// ("00A" + "0:" "1:" lines). For OBD requests keeps only lines whose first bytes match (mode+0x40, pid).
    public static func parse(_ raw: String, for command: String) -> ELMResponse {
        let cmd = String(command.uppercased().filter { !$0.isWhitespace })
        let isAT = cmd.hasPrefix("AT")
        let isHexCommand = !cmd.isEmpty && cmd.allSatisfy { $0.isASCII && $0.isHexDigit }

        var lines: [String] = []
        for piece in raw.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let line = piece.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            let upper = line.uppercased()
            if upper.hasPrefix("SEARCHING") { continue }
            if upper.contains("BUS INIT") {
                if upper.contains("ERROR") { return .busInitError }
                continue
            }
            if String(upper.filter { !$0.isWhitespace }) == cmd { continue }   // echo
            lines.append(line)
        }

        // Single-token conditions.
        for line in lines {
            let upper = line.uppercased()
            switch upper {
            case "NO DATA": return .noData
            case "UNABLE TO CONNECT": return .unableToConnect
            case "STOPPED": return .stopped
            case "CAN ERROR": return .canError
            case "BUFFER FULL": return .bufferFull
            case "BUS BUSY": return .busBusy
            default: break
            }
            if upper.allSatisfy({ $0 == "?" }) { return .unknownCommand }
        }

        if isAT || !isHexCommand {
            let content = lines.filter { $0.uppercased() != "OK" }
            if content.isEmpty { return lines.isEmpty && !isAT ? .error("empty response") : .ok }
            return .text(content.joined(separator: "\n"))
        }
        return parseOBD(lines, command: cmd)
    }

    // MARK: OBD data

    private static func parseOBD(_ lines: [String], command: String) -> ELMResponse {
        guard lines.isEmpty == false else { return .error("empty response") }
        let payloads = hexPayloads(lines)
        let expected = expectedPrefix(for: command)

        let matching = payloads.filter { $0.starts(with: expected) }
        if !matching.isEmpty { return .data(matching) }

        if let negative = payloads.first(where: { $0.count >= 3 && $0[0] == 0x7F && $0[1] == (expected.first.map { $0 &- 0x40 } ?? 0xFF) }) {
            return .error("negative response 7F " + hex(negative[1]) + " " + hex(negative[2]))
        }
        if !payloads.isEmpty { return .error(mismatchMessage) }
        // No hex at all: report the first line as the adapter's text.
        return .error(lines[0])
    }

    /// Bytes the positive response must start with: mode+0x40 followed by the PID bytes.
    private static func expectedPrefix(for command: String) -> [UInt8] {
        let bytes = hexBytes(String(command.prefix(command.count / 2 * 2)))
        guard let mode = bytes.first else { return [] }
        let idLength = mode == 0x22 ? 3 : (bytes.count >= 2 ? 2 : 1)
        var prefix = [mode &+ 0x40]
        prefix.append(contentsOf: bytes.dropFirst().prefix(idLength - 1))
        return prefix
    }

    /// Converts hex lines to byte payloads, reassembling ISO-TP multi-frame responses.
    private static func hexPayloads(_ lines: [String]) -> [[UInt8]] {
        var result: [[UInt8]] = []
        var index = 0
        while index < lines.count {
            let line = lines[index]
            index += 1
            if isFrameLine(line) { continue }   // orphan "1:" frame without a length line
            let compact = String(line.filter { !$0.isWhitespace })
            // Length line of a multi-frame response: 3 hex digits (e.g. "00A") followed by "n:" lines.
            if compact.count == 3, compact.allSatisfy({ $0.isASCII && $0.isHexDigit }),
               index < lines.count, isFrameLine(lines[index]),
               let total = Int(compact, radix: 16) {
                var data: [UInt8] = []
                while index < lines.count, isFrameLine(lines[index]) {
                    if let colon = lines[index].firstIndex(of: ":") {
                        data.append(contentsOf: hexBytes(String(lines[index][lines[index].index(after: colon)...])))
                    }
                    index += 1
                }
                if data.count > total { data = Array(data.prefix(total)) }
                if !data.isEmpty { result.append(data) }
                continue
            }
            guard compact.count >= 2, compact.count % 2 == 0,
                  compact.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { continue }
            result.append(hexBytes(compact))
        }
        return result
    }

    private static func isFrameLine(_ line: String) -> Bool {
        guard let colon = line.firstIndex(of: ":") else { return false }
        let head = line[line.startIndex..<colon].trimmingCharacters(in: .whitespaces)
        return !head.isEmpty && head.count <= 2 && head.allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    private static func hexBytes(_ text: String) -> [UInt8] {
        let digits = text.filter { $0.isASCII && $0.isHexDigit }
        var bytes: [UInt8] = []
        var chars = digits.makeIterator()
        while let hi = chars.next(), let lo = chars.next() {
            if let b = UInt8(String([hi, lo]), radix: 16) { bytes.append(b) }
        }
        return bytes
    }

    private static func hex(_ b: UInt8) -> String {
        let s = String(b, radix: 16, uppercase: true)
        return s.count == 1 ? "0" + s : s
    }
}
