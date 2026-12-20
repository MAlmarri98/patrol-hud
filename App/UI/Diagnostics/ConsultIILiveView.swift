// ConsultIILiveView.swift. Read-only Nissan Consult II live table. Candidate values are unconfirmed.
// Display only: nothing here feeds the dashboard or AppModel gauges.
import SwiftUI
import UIKit
import ELM327

struct ConsultIILiveView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @State private var runner = ConsultIILiveRunner()

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(palette.hairline)
            columnTitles
            Divider().overlay(palette.hairline)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(runner.rows) { row in
                        ConsultIIRowView(row: row)
                    }
                }
                .padding(10)
            }
            Divider().overlay(palette.hairline)
            footer
        }
        .background(palette.bg)
        .navigationTitle("Consult II live")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { runner.stop() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Unconfirmed candidate values, compare with Car Scanner",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(palette.accent)
            Label("Read-only. Stops the normal OBD session first. Not shown on the dashboard.",
                  systemImage: "lock.fill")
                .font(.footnote).foregroundStyle(palette.textSecondary)
            Text(runner.stateText)
                .font(HUDTheme.consoleFont)
                .foregroundStyle(palette.textPrimary)
            HStack {
                Button("Start") { runner.start(model: model) }
                    .buttonStyle(.borderedProminent).tint(palette.accent)
                    .disabled(runner.isRunning)
                Button("Stop", role: .destructive) { runner.stop() }
                    .buttonStyle(.bordered)
                    .disabled(!runner.isRunning)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(palette.surface)
    }

    private var columnTitles: some View {
        HStack(spacing: 8) {
            Text("ID").frame(width: 52, alignment: .leading)
            Text("RAW").frame(width: 64, alignment: .leading)
            Text("DEC").frame(width: 52, alignment: .leading)
            Text("CANDIDATE").frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(HUDTheme.consoleFont)
        .foregroundStyle(palette.textSecondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
    }

    private var footer: some View {
        HStack {
            ShareLink(item: runner.table) { Label("Share", systemImage: "square.and.arrow.up") }
                .buttonStyle(.borderedProminent).tint(palette.accent)
                .disabled(runner.table.isEmpty)
            Button {
                UIPasteboard.general.string = runner.table
            } label: { Label("Copy", systemImage: "doc.on.doc") }
                .buttonStyle(.bordered)
                .disabled(runner.table.isEmpty)
        }
        .padding(10)
        .background(palette.surface)
    }
}

private struct ConsultIIRowView: View {
    let row: ConsultIIRow
    @Environment(\.hudPalette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(row.idHex).frame(width: 52, alignment: .leading)
                    .foregroundStyle(palette.accent)
                Text(row.rawHex.isEmpty ? "--" : row.rawHex).frame(width: 64, alignment: .leading)
                Text(decimalText).frame(width: 52, alignment: .leading)
                VStack(alignment: .leading, spacing: 0) {
                    Text(row.label)
                    Text(candidateText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(detailText)
                .foregroundStyle(palette.textSecondary)
        }
        .font(HUDTheme.consoleFont)
        .foregroundStyle(palette.textPrimary)
        .textSelection(.enabled)
    }

    private var decimalText: String {
        guard let d = row.rawDecimal else { return "--" }
        return String(d)
    }

    private var candidateText: String {
        guard let v = row.candidateValue else { return "-- (unconfirmed)" }
        let number: String = String(format: "%.2f", v)
        let unitPart: String = row.unit.isEmpty ? "" : " " + row.unit
        return number + unitPart + " (unconfirmed)"
    }

    private var detailText: String {
        var parts: [String] = []
        parts.append("n=" + String(row.sampleCount))
        if let t = row.lastUpdate {
            parts.append(t.formatted(date: .omitted, time: .standard))
        } else {
            parts.append("--")
        }
        if !row.status.isEmpty { parts.append(row.status) }
        return parts.joined(separator: "  ")
    }
}
