// LayoutRepair.swift. Pure, mode-dependent gauge layout repair. In Consult II mode every slot must hold a value
// the car provides; slots with anything else (standard OBD-only metrics, the removed "Injection B1" value, unknown
// custom keys) are replaced by available values not already on the layout. Standard mode keeps its own layout.
import Foundation
import PIDDecoding
import ELM327

public enum ConsultLayout {
    /// Replacement order: MAF g/s, Throttle sensor 1 V, STFT B1, LTFT B1, Injection pulse #1, Idle RPM setpoint,
    /// MAF V. After these, any other value Consult provides (picker order).
    public static var replacementOrder: [MetricKey] {
        var out: [MetricKey] = [.standard(.maf)]
        if let k = ConsultIIMetrics.key(for: 0x120F) { out.append(k) }
        out.append(.standard(.stft1))
        out.append(.standard(.ltft1))
        if let k = ConsultIIMetrics.key(for: 0x1206) { out.append(k) }
        if let k = ConsultIIMetrics.key(for: 0x110D) { out.append(k) }
        out.append(ConsultIIMetrics.mafVoltage.key)
        return out
    }

    /// Values a Consult layout slot may hold (everything the Consult session fills).
    public static func isAvailable(_ key: MetricKey) -> Bool {
        ConsultIIMetrics.providedKeys.contains(key)
    }

    /// Values the gauge picker offers in Consult mode (fixed RPM / speed gauge excluded), in picker order.
    public static var pickerKeys: [MetricKey] {
        ConsultIIMetrics.providedKeys.filter { $0 != .standard(.rpm) && $0 != .standard(.speed) }
    }

    /// `layout` with every unavailable slot replaced.
    public static func repaired(_ layout: GaugeLayout) -> GaugeLayout {
        LayoutRepair.repaired(layout, isValid: { isAvailable($0) }, order: replacementOrder + pickerKeys)
    }

    /// The default layout as shown in Consult mode.
    public static var `default`: GaugeLayout { hpInsteadOfMAF(repaired(.default)) }

    /// Swaps the MAF g/s slot for HP (est.). Does nothing when HP is already on the layout. MAF stays in the picker.
    public static func hpInsteadOfMAF(_ layout: GaugeLayout) -> GaugeLayout {
        let maf = MetricKey.standard(.maf), hp = ConsultIIMetrics.horsepower.key
        let all = [layout.left, layout.right] + layout.strip
        guard all.contains(maf), !all.contains(hp) else { return layout }
        var l = layout
        if l.left == maf { l.left = hp } else if l.right == maf { l.right = hp } else if let i = l.strip.firstIndex(of: maf) { l.strip[i] = hp }
        return l
    }
}

public enum LayoutRepair {
    /// Standard OBD-II mode: Consult-only keys (extras, removed Consult ids) are replaced by standard metrics.
    /// User custom PIDs are left alone.
    public static func standardRepaired(_ layout: GaugeLayout) -> GaugeLayout {
        let order: [MetricKey] = [.standard(.coolant), .standard(.voltage), .standard(.load), .standard(.throttle),
                                  .standard(.intakeTemp), .standard(.maf), .standard(.timing), .standard(.stft1),
                                  .standard(.ltft1)]
        return repaired(layout, isValid: { !ConsultIIMetrics.isConsultKey($0) }, order: order)
    }

    /// Replaces invalid slots (left, right, then strip in order) with the first key of `order` that is valid and
    /// not yet on the layout. Flanks always get a key (first valid of `order` when everything is used); strip slots
    /// with no unused replacement are dropped. Valid slots are never changed.
    public static func repaired(_ layout: GaugeLayout, isValid: (MetricKey) -> Bool,
                                order: [MetricKey]) -> GaugeLayout {
        let all: [MetricKey] = [layout.left, layout.right] + layout.strip
        var used = Set(all.filter { isValid($0) })
        let candidates: [MetricKey] = order.filter { isValid($0) }
        func next() -> MetricKey? {
            guard let k = candidates.first(where: { !used.contains($0) }) else { return nil }
            used.insert(k)
            return k
        }
        var l = layout
        if !isValid(l.left) { l.left = next() ?? candidates.first ?? l.left }
        if !isValid(l.right) { l.right = next() ?? candidates.first ?? l.right }
        var strip: [MetricKey] = []
        for k in layout.strip {
            if isValid(k) {
                strip.append(k)
            } else if let r = next() {
                strip.append(r)
            }
        }
        l.strip = strip
        return l
    }
}

extension AppSettings {
    /// Applies the layout rules after a change from `old` (nil = settings just loaded). When the active layout's
    /// protocol changes (Standard, Consult II, E63), the current layout is saved under the old protocol and the
    /// new protocol's saved layout is loaded; a protocol used for the first time gets a default (Consult: the
    /// repaired current layout, E63: `GaugeLayout.e63Default`, Standard: the current layout). The active layout
    /// is then repaired for the current mode.
    public func reconcilingLayout(from old: AppSettings?) -> AppSettings {
        var s = self
        let now = layoutProtocol
        if let old, old.layoutProtocol != now {
            s.protocolLayouts[old.layoutProtocol.rawValue] = layout
            if let saved = s.protocolLayouts.removeValue(forKey: now.rawValue) {
                s.layout = saved
            } else if now == .mercedesE63W213 {
                s.layout = .e63Default
            }
        } else if old == nil, now == .nissanConsultII, s.protocolLayouts[VehicleProtocol.standardOBD2.rawValue] == nil {
            // Loaded in Consult mode with no saved standard layout: keep the pre-repair layout for standard mode.
            s.protocolLayouts[VehicleProtocol.standardOBD2.rawValue] = LayoutRepair.standardRepaired(layout)
        }
        if old == nil, !s.hpMigrationDone {
            // One-time: MAF g/s tile -> HP (est.) in the saved Consult layout (active or stored).
            s.hpMigrationDone = true
            let consult = VehicleProtocol.nissanConsultII.rawValue
            if now == .nissanConsultII {
                s.layout = ConsultLayout.hpInsteadOfMAF(s.layout)
            } else if let saved = s.protocolLayouts[consult] {
                s.protocolLayouts[consult] = ConsultLayout.hpInsteadOfMAF(saved)
            }
        }
        s.layout = now == .nissanConsultII ? ConsultLayout.repaired(s.layout) : LayoutRepair.standardRepaired(s.layout)
        return s
    }
}
