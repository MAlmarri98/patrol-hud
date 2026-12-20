// SerialCharacteristicSelector.swift (WP6). Pure ranking of GATT characteristics for the ELM327 serial link.
import Foundation

struct CharacteristicInfo: Sendable, Equatable {
    enum Prop: Sendable, Hashable { case read, write, writeWithoutResponse, notify, indicate }
    var service: String
    var uuid: String
    var properties: Set<Prop>

    var canWrite: Bool { properties.contains(.write) || properties.contains(.writeWithoutResponse) }
    var canNotify: Bool { properties.contains(.notify) || properties.contains(.indicate) }
}

struct SerialCandidate: Sendable, Equatable {
    var service: String
    var write: CharacteristicInfo
    var notify: CharacteristicInfo
}

enum SerialCharacteristicSelector {
    /// SIG services that never carry the serial link.
    static let skippedServices: Set<String> = ["1800", "1801", "180A", "180F"]

    /// Ranking hints only (never a requirement): common ELM327 BLE serial services.
    static let hintServices: Set<String> = ["FFF0", "FFE0", "18F0", "E7810A71-73AE-499D-8C15-FAA9AEF0C3F2"]

    /// Normalises "0000ffe0-0000-1000-8000-00805f9b34fb" and "ffe0" to "FFE0"; other UUIDs are only upper-cased.
    static func normalized(_ uuid: String) -> String {
        let u = uuid.uppercased()
        let suffix = "-0000-1000-8000-00805F9B34FB"
        if u.count == 36, u.hasSuffix(suffix), u.hasPrefix("0000") {
            return String(u.dropFirst(4).prefix(4))
        }
        return u
    }

    /// Ranked best-first; more than one result means the caller probes each with "ATI\r".
    /// Order: a single notify+write characteristic beats a notify/write pair in one service; known services
    /// rank ahead of unknown ones inside the same tier; otherwise discovery order is kept.
    static func rank(_ characteristics: [CharacteristicInfo]) -> [SerialCandidate] {
        var serviceOrder: [String] = []
        var byService: [String: [CharacteristicInfo]] = [:]
        for c in characteristics {
            let service = normalized(c.service)
            if skippedServices.contains(service) { continue }
            if byService[service] == nil { serviceOrder.append(service) }
            byService[service, default: []].append(c)
        }

        struct Scored { var candidate: SerialCandidate; var tier: Int; var hint: Int; var order: Int }
        var scored: [Scored] = []

        for service in serviceOrder {
            let chars = byService[service] ?? []
            let hint = hintServices.contains(service) ? 0 : 1
            let singles = chars.filter { $0.canWrite && $0.canNotify }
            if !singles.isEmpty {
                for c in singles {
                    scored.append(Scored(candidate: SerialCandidate(service: c.service, write: c, notify: c),
                                         tier: 0, hint: hint, order: scored.count))
                }
                continue
            }
            let notifiers = chars.filter { $0.canNotify }
            // Prefer write-without-response (faster) when several writers exist.
            let writers = chars.filter { $0.canWrite }
                .sorted { ($0.properties.contains(.writeWithoutResponse) ? 0 : 1) < ($1.properties.contains(.writeWithoutResponse) ? 0 : 1) }
            for n in notifiers {
                for w in writers where w.uuid != n.uuid {
                    scored.append(Scored(candidate: SerialCandidate(service: n.service, write: w, notify: n),
                                         tier: 1, hint: hint, order: scored.count))
                }
            }
        }

        return scored
            .sorted { a, b in
                if a.tier != b.tier { return a.tier < b.tier }
                if a.hint != b.hint { return a.hint < b.hint }
                return a.order < b.order
            }
            .map(\.candidate)
    }
}
