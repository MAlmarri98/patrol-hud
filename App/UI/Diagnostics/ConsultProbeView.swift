// ConsultProbeView.swift. Read-only Nissan Consult II probe: run, watch progress, share the raw log.
import SwiftUI
import UIKit
import ELM327

struct ConsultProbeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @State private var runner = ConsultProbeRunner()

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Label("Read-only probe. Sends only start/diagnostic-session, identification and read requests. Stops the normal OBD session first.",
                      systemImage: "lock.fill")
                    .font(.footnote).foregroundStyle(palette.textSecondary)
                if runner.isRunning {
                    Text(runner.progress).font(HUDTheme.consoleFont).foregroundStyle(palette.accent)
                    Text(String(format: "Elapsed %.0f s", runner.elapsed)).font(.footnote)
                        .foregroundStyle(palette.textSecondary)
                } else if !runner.outcome.isEmpty {
                    Text(runner.outcome).font(.footnote).foregroundStyle(palette.textPrimary)
                    Text(String(format: "Total time %.1f s", runner.elapsed)).font(.footnote)
                        .foregroundStyle(palette.textSecondary)
                }
                HStack {
                    Button("Run probe") { runner.start(model: model) }
                        .buttonStyle(.borderedProminent).tint(palette.accent)
                        .disabled(runner.isRunning)
                    Button("Cancel", role: .destructive) { runner.cancel() }
                        .buttonStyle(.bordered)
                        .disabled(!runner.isRunning)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(palette.surface)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(runner.entries.enumerated()), id: \.offset) { index, entry in
                            Text(ProbeLogFormatter.line(entry))
                                .font(HUDTheme.consoleFont)
                                .foregroundStyle(entry.kind == .tx ? palette.accent : palette.textPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                                .id(index)
                        }
                    }
                    .padding(10)
                }
                .onChange(of: runner.entries.count) { _, count in
                    if count > 0 { proxy.scrollTo(count - 1, anchor: .bottom) }
                }
            }

            Divider().overlay(palette.hairline)
            HStack {
                ShareLink(item: runner.report) { Label("Share log", systemImage: "square.and.arrow.up") }
                    .buttonStyle(.borderedProminent).tint(palette.accent)
                    .disabled(runner.entries.isEmpty || runner.isRunning)
                Button {
                    UIPasteboard.general.string = runner.report
                } label: { Label("Copy", systemImage: "doc.on.doc") }
                    .buttonStyle(.bordered)
                    .disabled(runner.entries.isEmpty || runner.isRunning)
            }
            .padding(10)
            .background(palette.surface)
        }
        .background(palette.bg)
        .navigationTitle("Consult II probe")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { runner.cancel() }
    }
}
