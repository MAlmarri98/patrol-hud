// ConsultIILiveView.swift. Read-only Nissan Consult II live table. Each row shows its confidence level.
// Display only: this screen feeds nothing. Sections: Confirmed / Unconfirmed / Raw (bit flags as hex + binary).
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
                    ForEach(ConsultIILiveSection.allCases, id: \.self) { section in
                        let sectionRows: [ConsultIIRow] = runner.rows.filter {
                            ConsultIICandidates.candidate(for: $0.id).section == section
                        }
                        if !sectionRows.isEmpty {
                            Text(section.title)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(palette.accent)
                                .padding(.top, 6)
                            ForEach(sectionRows) { row in
                                ConsultIIRowView(row: row)
                                    .onAppear { runner.rowAppeared(row.id) }
                                    .onDisappear { runner.rowDisappeared(row.id) }
                            }
                        }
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
            Label("Each value shows its level: confirmed, verify on drive or unconfirmed",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(palette.accent)
            Label("Read-only. Stops the main session first. Any value here with a number can go on the dashboard (Gauges).",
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
        switch row.kind {
        case .bitFlags:
            return row.rawHex.isEmpty ? "--" : "bin " + row.rawBinary
        case .staticInfo:
            return "read once per session"
        case .unknown:
            return "raw only"
        case .value:
            break
        }
        guard let v = row.candidateValue else { return "-- (\(row.confidence.text))" }
        let number: String = String(format: "%.2f", v)
        let unitPart: String = row.unit.isEmpty ? "" : " " + row.unit
        return number + unitPart + " (\(row.confidence.text))"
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
