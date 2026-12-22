// ConsultIILiveView.swift. Read-only Nissan Consult II live table. Each row shows its confidence level.
// Display only: this screen feeds nothing. Sections: Confirmed / Unconfirmed / Raw (bit flags as hex + binary).
import SwiftUI
import UIKit
import ELM327

struct ConsultIILiveView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var runner = ConsultIILiveRunner()
    private var columns = ConsultIIColumns()

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(palette.hairline)
            if !ConsultIIColumns.stacks(typeSize) {
                columnTitles
                Divider().overlay(palette.hairline)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(ConsultIILiveSection.allCases, id: \.self) { section in
                        let sectionRows: [ConsultIIRow] = runner.rows.filter {
                            ConsultIICandidates.candidate(for: $0.id).section == section
                        }
                        if !sectionRows.isEmpty {
                            HUDSectionHeader(section.title)
                                .padding(.top, HUDTheme.gap)
                            ForEach(sectionRows) { row in
                                ConsultIIRowView(row: row)
                                    .onAppear { runner.rowAppeared(row.id) }
                                    .onDisappear { runner.rowDisappeared(row.id) }
                            }
                        }
                    }
                }
                .padding(.horizontal, HUDTheme.gap)
                .padding(.bottom, HUDTheme.gap)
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
            HUDNote("Each value shows its level: confirmed, verify on drive or unconfirmed",
                    systemImage: "exclamationmark.triangle.fill", tint: palette.warn)
            HUDNote("Read-only. Stops the main session first. Any value here with a number can go on the dashboard (Gauges).")
            Text(runner.stateText)
                .font(HUDTheme.consoleFont)
                .foregroundStyle(palette.textPrimary)
            HUDAdaptiveStack {
                Button("Start") { runner.start(model: model) }
                    .buttonStyle(HUDPrimaryButtonStyle())
                    .disabled(runner.isRunning)
                Button(role: .destructive) { runner.stop() } label: {
                    HUDDestructiveLabel("Stop", systemImage: "stop.fill")
                }
                    .buttonStyle(HUDGlassButtonStyle())
                    .disabled(!runner.isRunning)
            }
        }
        .hudPinnedBar()
    }

    private var columnTitles: some View {
        HStack(spacing: 8) {
            Text("ID").frame(width: columns.id, alignment: .leading)
            Text("Raw").frame(width: columns.raw, alignment: .leading)
            Text("Dec").frame(width: columns.dec, alignment: .leading)
            Text("Candidate").frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(HUDTheme.consoleFont)
        .foregroundStyle(palette.textSecondary)
        .padding(.horizontal, HUDTheme.gap + ConsultIIColumns.rowInset)
        .padding(.vertical, 4)
    }

    private var footer: some View {
        HUDAdaptiveStack {
            ShareLink(item: runner.table) { Label("Share", systemImage: "square.and.arrow.up") }
                .buttonStyle(HUDPrimaryButtonStyle())
                .disabled(runner.table.isEmpty)
            Button {
                UIPasteboard.general.string = runner.table
            } label: { Label("Copy", systemImage: "doc.on.doc") }
                .buttonStyle(HUDSecondaryButtonStyle())
                .disabled(runner.table.isEmpty)
        }
        .hudPinnedBar()
    }
}

/// Table columns shared by the titles and the rows; they grow with the text size.
private struct ConsultIIColumns: DynamicProperty {
    @ScaledMetric(relativeTo: .footnote) var id: CGFloat = 52
    @ScaledMetric(relativeTo: .footnote) var raw: CGFloat = 64
    @ScaledMetric(relativeTo: .footnote) var dec: CGFloat = 52

    static let rowInset: CGFloat = 8

    /// Large text: no room for four columns, so each row stacks instead.
    static func stacks(_ size: DynamicTypeSize) -> Bool { size > .xLarge }
}

private struct ConsultIIRowView: View {
    let row: ConsultIIRow
    @Environment(\.hudPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    private var columns = ConsultIIColumns()

    init(row: ConsultIIRow) { self.row = row }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if ConsultIIColumns.stacks(typeSize) {
                Text(row.idHex).fontWeight(.semibold)
                Text("Raw " + rawText + "  Dec " + decimalText)
                Text(row.label)
                Text(candidateText)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(row.idHex).fontWeight(.semibold)
                        .frame(width: columns.id, alignment: .leading)
                    Text(rawText).frame(width: columns.raw, alignment: .leading)
                    Text(decimalText).frame(width: columns.dec, alignment: .leading)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(row.label)
                        Text(candidateText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Text(detailText)
                .foregroundStyle(palette.textSecondary)
        }
        .font(HUDTheme.consoleFont)
        .foregroundStyle(palette.textPrimary)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(ConsultIIColumns.rowInset)
        .background(palette.surface, in: .rect(cornerRadius: HUDTheme.innerRadius, style: .continuous))
    }

    private var rawText: String { row.rawHex.isEmpty ? "--" : row.rawHex }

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
