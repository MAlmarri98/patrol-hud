// AdapterPickerView.swift (WP5). BLE adapter picker (foreground scan).
import SwiftUI
import PIDDecoding
import VehicleState

struct AdapterPickerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var scanner = BLEScanner()

    var body: some View {
        List {
            if let a = model.settings.adapter {
                Section {
                    HUDAdaptiveStack {
                        Text(a.name).foregroundStyle(palette.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button(role: .destructive) {
                            var s = model.settings; s.adapter = nil; model.settings = s
                        } label: {
                            HUDDestructiveLabel("Forget", systemImage: "trash")
                        }
                        .buttonStyle(HUDSecondaryButtonStyle(fillsWidth: false))
                    }
                } header: { HUDListHeader("Remembered adapter") }
                .hudRow()
            }
            Section {
                ForEach(scanner.devices, id: \.id) { d in
                    Button { choose(d) } label: {
                        HUDAdaptiveStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(d.name ?? "Unnamed device").foregroundStyle(palette.textPrimary)
                                if d.looksLikeOBD {
                                    Label("Looks like an OBD adapter", systemImage: "checkmark.circle").font(HUDTheme.labelFont).foregroundStyle(palette.accent)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Text("\(d.rssi) dBm").font(HUDTheme.consoleFont).foregroundStyle(palette.textSecondary)
                        }
                        .frame(minHeight: HUDTheme.minTouch)
                    }
                    .accessibilityHint("Remember this adapter and use Bluetooth")
                }
                if scanner.devices.isEmpty {
                    Text(scanner.isScanning ? "Scanning. Plug the adapter in and turn the ignition on."
                                            : "No devices found.")
                        .foregroundStyle(palette.textSecondary)
                }
            } header: {
                HStack { HUDListHeader("Nearby"); if scanner.isScanning { ProgressView().controlSize(.mini) } }
            }
            .hudRow()
        }
        .hudList()
        .navigationTitle("Adapter")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(scanner.isScanning ? "Stop" : "Scan") {
                    scanner.isScanning ? scanner.stop() : scanner.start()
                }
            }
        }
        .onAppear { scanner.start() }
        .onDisappear { scanner.stop() }
    }

    private func choose(_ d: DiscoveredAdapter) {
        var s = model.settings
        s.adapter = AdapterRecord(peripheralID: d.id, name: d.name ?? "OBD adapter")
        s.transport = .bluetooth
        model.settings = s
        scanner.stop()
        dismiss()
    }
}
