// GaugeLayoutEditor.swift (WP5). Hero fixed (RPM + speed), 2 flank slots, up to 6 strip slots; drag to reorder.
import SwiftUI
import PIDDecoding
import VehicleState

struct GaugeLayoutEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.hudPalette) private var palette
    @State private var confirmReset = false

    private static let maxStrip = 6

    var body: some View {
        let settings = model.settings
        let layout = settings.layout
        List {
            Section("Hero") {
                Label("RPM arc with speed inside", systemImage: "gauge.with.dots.needle.67percent")
                Text("Fixed. Always shown in the centre.").font(.footnote).foregroundStyle(palette.textSecondary)
            }
            Section("Flanks") {
                flankPicker("Left", selection: layout.left, other: layout.right) { setLeft($0) }
                flankPicker("Right", selection: layout.right, other: layout.left) { setRight($0) }
            }
            Section {
                ForEach(layout.strip, id: \.self) { key in
                    let info = MetricInfo.info(for: key, settings: settings)
                    Label {
                        VStack(alignment: .leading) {
                            Text(info.name)
                            if !isSupported(key) {
                                Text("Not supported by this vehicle").font(.caption).foregroundStyle(palette.warn)
                            }
                        }
                    } icon: { Image(systemName: "line.3.horizontal") }
                    .foregroundStyle(isSupported(key) ? palette.textPrimary : palette.stale)
                    .accessibilityHint("Use the Move Up and Move Down actions to reorder")
                }
                .onMove(perform: moveStrip)
                .onDelete { offsets in
                    var l = model.settings.layout
                    l.strip.remove(atOffsets: offsets)
                    model.settings.layout = l
                }
                if layout.strip.count < Self.maxStrip {
                    Menu {
                        ForEach(candidates(excluding: layout.strip), id: \.self) { key in
                            Button(MetricInfo.info(for: key, settings: settings).name) { addStrip(key) }
                                .disabled(!isSupported(key))
                        }
                    } label: { Label("Add gauge", systemImage: "plus.circle") }
                }
            } header: {
                Text("Strip (\(layout.strip.count) of \(Self.maxStrip))")
            } footer: {
                Text("Gauges the vehicle does not report are greyed out and show no data.")
            }
            Section {
                Button("Reset to default layout", role: .destructive) { confirmReset = true }
            }
        }
        .environment(\.editMode, .constant(.active))
        .scrollContentBackground(.hidden)
        .background(palette.bg)
        .navigationTitle("Layout")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .confirmationDialog("Reset the gauge layout?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset layout", role: .destructive) { model.settings.layout = .default }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: Helpers

    private func flankPicker(_ title: String, selection: MetricKey, other: MetricKey,
                             set: @escaping (MetricKey) -> Void) -> some View {
        Picker(title, selection: Binding(get: { selection }, set: set)) {
            ForEach(candidates(excluding: []), id: \.self) { key in
                let info = MetricInfo.info(for: key, settings: model.settings)
                Text(isSupported(key) || key == selection ? info.name : "\(info.name) (not supported)")
                    .tag(key)
            }
        }
    }

    /// Everything that can be placed on a small gauge (hero metrics excluded).
    private func candidates(excluding: [MetricKey]) -> [MetricKey] {
        let std = MetricID.allCases.filter { $0 != .rpm && $0 != .speed }.map { MetricKey.standard($0) }
        let custom = model.settings.session.customPIDs.filter(\.enabled).map { MetricKey.custom($0.id) }
        return (std + custom).filter { !excluding.contains($0) }
    }

    private func isSupported(_ key: MetricKey) -> Bool {
        let supported = model.diagnostics.supported
        guard !supported.isEmpty else { return true } // not discovered yet: do not grey out
        switch key {
        case .custom: return true
        case .standard(let id): return supported.supports(StandardPIDs.spec(id).pid.code)
        }
    }

    private func setLeft(_ k: MetricKey) {
        var l = model.settings.layout
        if l.right == k { l.right = l.left }
        l.left = k
        model.settings.layout = l
    }

    private func setRight(_ k: MetricKey) {
        var l = model.settings.layout
        if l.left == k { l.left = l.right }
        l.right = k
        model.settings.layout = l
    }

    private func moveStrip(from: IndexSet, to: Int) {
        var l = model.settings.layout
        l.strip.move(fromOffsets: from, toOffset: to)
        model.settings.layout = l
    }

    private func addStrip(_ key: MetricKey) {
        var l = model.settings.layout
        guard l.strip.count < Self.maxStrip, !l.strip.contains(key) else { return }
        l.strip.append(key)
        model.settings.layout = l
    }
}
