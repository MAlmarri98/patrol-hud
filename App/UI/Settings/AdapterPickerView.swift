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
                Section("Remembered adapter") {
                    HStack {
                        Text(a.name).foregroundStyle(palette.textPrimary)
                        Spacer()
                        Button("Forget", role: .destructive) {
                            var s = model.settings; s.adapter = nil; model.settings = s
                        }
                    }
                }
            }
            Section {
                ForEach(scanner.devices, id: \.id) { d in
                    Button { choose(d) } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(d.name ?? "Unnamed device").foregroundStyle(palette.textPrimary)
                                if d.looksLikeOBD {
                                    Text("Looks like an OBD adapter").font(.caption).foregroundStyle(palette.accent)
                                }
                            }
                            Spacer()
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
                HStack { Text("Nearby"); if scanner.isScanning { ProgressView().controlSize(.mini) } }
            }
            .listRowBackground(palette.surface)
        }
        .scrollContentBackground(.hidden)
        .background(palette.bg)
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
