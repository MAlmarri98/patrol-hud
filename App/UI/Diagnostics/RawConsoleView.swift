// RawConsoleView.swift (WP5). Read-only raw ELM327 console; policy rejections are shown inline.
import SwiftUI
import UIKit
import PIDDecoding
import ELM327
import VehicleState

struct RawConsoleView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette

    private struct Line: Identifiable {
        enum Kind { case tx, rx, error }
        let id = UUID()
        let kind: Kind
        let text: String
    }

    @State private var lines: [Line] = []
    @State private var input = ""
    @State private var busy = false
    @State private var history: [String] = []
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HUDNote("Read-only. Write services, coding and clearing are blocked here.")
                .hudPinnedBar()
            Divider().overlay(palette.hairline)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(lines) { l in
                            Text(prefix(l) + l.text)
                                .font(HUDTheme.consoleFont)
                                .foregroundStyle(color(l))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                                .id(l.id)
                        }
                    }
                    .padding(.horizontal, HUDTheme.marginPortrait)
                    .padding(.vertical, HUDTheme.gap)
                }
                .onChange(of: lines.count) { _, _ in
                    if let last = lines.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
            Divider().overlay(palette.hairline)
            HStack(spacing: HUDTheme.gap) {
                TextField("Command, e.g. 0100", text: $input)
                    .font(HUDTheme.consoleFont)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .focused($focused)
                    .submitLabel(.send)
                    .onSubmit(send)
                    .padding(.horizontal, HUDTheme.gap)
                    .frame(minHeight: 50)
                    .background(palette.surfaceHi, in: .rect(cornerRadius: HUDTheme.innerRadius, style: .continuous))
                Button("Send", action: send)
                    .buttonStyle(HUDPrimaryButtonStyle(fillsWidth: false))
                    .fixedSize(horizontal: true, vertical: false)
                    .disabled(busy || input.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .hudPinnedBar()
        }
        .background(palette.bg)
        .navigationTitle("Raw console")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Clear") { lines.removeAll() }
                Button { UIPasteboard.general.string = transcript } label: { Image(systemName: "doc.on.doc") }
                    .accessibilityLabel("Copy transcript")
                ShareLink(item: transcript) { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel("Share transcript")
            }
        }
        .onAppear { model.setConsoleMode(true) }
        .onDisappear { model.setConsoleMode(false) }
    }

    private var transcript: String { lines.map { prefix($0) + $0.text }.joined(separator: "\n") }

    private func prefix(_ l: Line) -> String {
        switch l.kind { case .tx: "> "; case .rx: ""; case .error: "! " }
    }

    private func color(_ l: Line) -> Color {
        switch l.kind { case .tx: palette.accent; case .rx: palette.textPrimary; case .error: palette.warn }
    }

    private func send() {
        let cmd = input.trimmingCharacters(in: .whitespaces)
        guard !cmd.isEmpty, !busy else { return }
        input = ""
        busy = true
        history.append(cmd)
        lines.append(Line(kind: .tx, text: cmd))
        Task {
            defer { busy = false }
            do {
                let reply = try await model.sendRaw(cmd)
                for part in reply.split(whereSeparator: \.isNewline) {
                    lines.append(Line(kind: .rx, text: String(part)))
                }
                if reply.isEmpty { lines.append(Line(kind: .rx, text: "(empty)")) }
            } catch {
                lines.append(Line(kind: .error, text: Self.explain(error)))
            }
        }
    }

    static func explain(_ error: Error) -> String {
        guard let e = error as? SessionError else { return error.localizedDescription }
        switch e {
        case .notReady: return "Not connected. Start a session or Demo first."
        case .noData: return "NO DATA"
        case .elm(let s): return "Adapter error: \(s)"
        case .rejected(let r):
            switch r {
            case .writeService(let m): return String(format: "Blocked: service %02X can write to the car.", m)
            case .forbiddenAT(let c): return "Blocked: \(c) is not allowed here."
            case .clearUseDedicatedFlow: return "Blocked: use Fault Codes to clear codes."
            case .malformed: return "Rejected: not a valid command."
            }
        }
    }
}
