// GaugePickerModel.swift. Pure filtering and layout edits for the gauge picker (DESIGN 17.5). No SwiftUI views.
import Foundation
import SwiftUI
import PIDDecoding
import VehicleState

struct GaugePickerRow: Equatable, Identifiable {
    var key: MetricKey
    /// False only when PID discovery finished and the vehicle does not report this metric.
    var isSupported: Bool
    /// Row toggle may be switched by the user.
    var isToggleEnabled: Bool
    var id: MetricKey { key }
}

struct GaugePickerSections: Equatable {
    /// Left and right flank cards (always present, assigned via a picker).
    var flanks: [GaugePickerRow]
    /// Secondary tiles in display order (toggle on; may be switched off or reordered).
    var onDashboard: [GaugePickerRow]
    /// Supported (or unknown-support) standard metrics not on the dashboard.
    var available: [GaugePickerRow]
    /// Enabled custom PIDs not on the dashboard.
    var custom: [GaugePickerRow]
    /// Standard metrics the vehicle does not report; shown disabled.
    var unsupported: [GaugePickerRow]
    /// True when supported PIDs were discovered (otherwise nothing is greyed out).
    var capabilitiesKnown: Bool
    /// Secondary tiles are at the maximum.
    var isFull: Bool
}

enum GaugePickerLogic {
    static let maxStrip = 6

    /// Metrics that can be placed on a flank or tile (hero metrics rpm and speed excluded).
    static var standardCandidates: [MetricKey] {
        MetricID.allCases.filter { $0 != .rpm && $0 != .speed && $0 != .baro }.map { MetricKey.standard($0) }
    }

    static func isSupported(_ key: MetricKey, supported: SupportedPIDs) -> Bool {
        guard !supported.isEmpty else { return true } // not discovered yet: do not grey out
        switch key {
        case .custom: return true
        case .standard(let id): return supported.supports(StandardPIDs.spec(id).pid.code)
        }
    }

    /// `consultKeys` (Consult II mode): the only values offered, in order (standard ones in Available, extras in the
    /// custom section). Nothing else is listed (no OBD-only metrics, no unsupported section, no custom PIDs).
    static func sections(supported: SupportedPIDs, customPIDs: [CustomPID], layout: GaugeLayout,
                         consultKeys: [MetricKey]? = nil) -> GaugePickerSections {
        if let consultKeys {
            return consultSections(keys: consultKeys, layout: layout)
        }
        let known = !supported.isEmpty
        let isFull = layout.strip.count >= maxStrip
        let used = Set([layout.left, layout.right] + layout.strip)

        func row(_ key: MetricKey, toggle: Bool) -> GaugePickerRow {
            GaugePickerRow(key: key, isSupported: isSupported(key, supported: supported), isToggleEnabled: toggle)
        }

        let flanks = [row(layout.left, toggle: false), row(layout.right, toggle: false)]
        let onDashboard = layout.strip.map { row($0, toggle: true) }

        var available: [GaugePickerRow] = []
        var unsupported: [GaugePickerRow] = []
        for key in standardCandidates where !used.contains(key) {
            if isSupported(key, supported: supported) {
                available.append(row(key, toggle: !isFull))
            } else {
                unsupported.append(row(key, toggle: false))
            }
        }
        let custom = (customPIDs.filter(\.enabled).map { MetricKey.custom($0.id) })
            .filter { !used.contains($0) }
            .map { row($0, toggle: !isFull) }

        return GaugePickerSections(flanks: flanks, onDashboard: onDashboard, available: available,
                                   custom: custom, unsupported: unsupported,
                                   capabilitiesKnown: known, isFull: isFull)
    }

    private static func consultSections(keys: [MetricKey], layout: GaugeLayout) -> GaugePickerSections {
        let isFull = layout.strip.count >= maxStrip
        let used = Set([layout.left, layout.right] + layout.strip)
        let offered = keys.filter { $0 != .standard(.rpm) && $0 != .standard(.speed) && !used.contains($0) }
        func row(_ key: MetricKey, toggle: Bool) -> GaugePickerRow {
            GaugePickerRow(key: key, isSupported: true, isToggleEnabled: toggle)
        }
        var available: [GaugePickerRow] = []
        var custom: [GaugePickerRow] = []
        for key in offered {
            if case .standard = key {
                available.append(row(key, toggle: !isFull))
            } else {
                custom.append(row(key, toggle: !isFull))
            }
        }
        return GaugePickerSections(flanks: [row(layout.left, toggle: false), row(layout.right, toggle: false)],
                                   onDashboard: layout.strip.map { row($0, toggle: true) },
                                   available: available, custom: custom, unsupported: [],
                                   capabilitiesKnown: true, isFull: isFull)
    }

    /// Flank picker choices. Consult mode: only `consultKeys` (hero metrics excluded). Standard mode: every standard
    /// candidate plus enabled custom PIDs. The current selection is always included (SwiftUI Picker needs its tag).
    static func flankOptions(consultKeys: [MetricKey]?, customPIDs: [CustomPID], selection: MetricKey) -> [MetricKey] {
        var out: [MetricKey]
        if let consultKeys {
            out = consultKeys.filter { $0 != .standard(.rpm) && $0 != .standard(.speed) }
        } else {
            out = standardCandidates + customPIDs.filter(\.enabled).map { MetricKey.custom($0.id) }
        }
        if !out.contains(selection) { out.append(selection) }
        return out
    }

    // MARK: Layout edits (each returns the new layout; unchanged when the edit is not allowed)

    static func adding(_ key: MetricKey, to layout: GaugeLayout) -> GaugeLayout {
        guard layout.strip.count < maxStrip, !layout.strip.contains(key),
              key != layout.left, key != layout.right else { return layout }
        var l = layout
        l.strip.append(key)
        return l
    }

    static func removing(_ key: MetricKey, from layout: GaugeLayout) -> GaugeLayout {
        var l = layout
        l.strip.removeAll { $0 == key }
        return l
    }

    static func moving(_ layout: GaugeLayout, from: IndexSet, to: Int) -> GaugeLayout {
        var l = layout
        l.strip.move(fromOffsets: from, toOffset: to)
        return l
    }

    /// Assigns a flank. If the metric sits on the other flank they swap; if it is a tile it leaves the strip.
    static func settingLeft(_ key: MetricKey, in layout: GaugeLayout) -> GaugeLayout {
        var l = layout
        if l.right == key { l.right = l.left }
        l.strip.removeAll { $0 == key }
        l.left = key
        return l
    }

    static func settingRight(_ key: MetricKey, in layout: GaugeLayout) -> GaugeLayout {
        var l = layout
        if l.left == key { l.left = l.right }
        l.strip.removeAll { $0 == key }
        l.right = key
        return l
    }
}
