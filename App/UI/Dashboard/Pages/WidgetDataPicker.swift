// WidgetDataPicker.swift (DESIGN 14.6). The add / edit sheet, and its searchable list of every value a widget can show.
import SwiftUI
import PIDDecoding
import ELM327
import VehicleState

/// Add: data, then style and size. Edit: style and size, with the data list one step away.
struct WidgetEditorSheet: View {
    enum Mode: Identifiable {
        case add
        case edit(DashboardWidget, startsWithData: Bool)

        var id: String {
            switch self {
            case .add: "add"
            case .edit(let widget, _): widget.id.uuidString
            }
        }
    }

    private enum Step: Hashable { case data, style }

    var onSave: (DashboardWidget) -> Void
    private let isNew: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var draft: DashboardWidget?
    @State private var path: [Step]

    init(mode: Mode, onSave: @escaping (DashboardWidget) -> Void) {
        self.onSave = onSave
        switch mode {
        case .add:
            isNew = true
            _draft = State(initialValue: nil)
            _path = State(initialValue: [])
        case .edit(let widget, let startsWithData):
            isNew = false
            _draft = State(initialValue: widget)
            _path = State(initialValue: startsWithData ? [.data] : [])
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            root
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                }
                .navigationDestination(for: Step.self) { step in
                    switch step {
                    case .data: picker
                    case .style: editor
                    }
                }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private var root: some View {
        if isNew { picker } else { editor }
    }

    private var picker: some View {
        WidgetDataPicker(current: isNew ? nil : draft?.source) { source in
            if isNew {
                draft = DashboardWidget(suggestedFor: source)
                path = [.style]
            } else {
                change(to: source)
                path = []
            }
        }
    }

    @ViewBuilder
    private var editor: some View {
        if let widget = draft {
            WidgetStyleEditor(widget: Binding(get: { draft ?? widget }, set: { draft = $0 }), isNew: isNew,
                              onChangeData: isNew ? nil : { path = [.data] }) {
                onSave(draft ?? widget)
                dismiss()
            }
        }
    }

    /// Keeps the chosen look when the new data can be shown that way.
    private func change(to source: WidgetSource) {
        guard var widget = draft, widget.source != source else { return }
        widget.source = source
        draft = widget
    }
}

struct WidgetDataPicker: View {
    /// Source of the widget being changed, nil when adding.
    var current: WidgetSource?
    var onSelect: (WidgetSource) -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @State private var query = ""

    var body: some View {
        let settings = model.settings
        let entries = WidgetCatalogue.sources(
            profile: settings.layoutProtocol,
            customPIDs: settings.session.customPIDs.filter(\.enabled).map(\.id)
        ).map { source in
            let info = WidgetSourceInfo.info(for: source, settings: settings)
            return CatalogueEntry(source: source, name: info.name, label: info.label, unit: info.unit)
        }
        let found = WidgetCatalogue.search(entries, query)
        let missing = found.filter { model.availability($0.source) == .unavailable }
        let missingSources = Set(missing.map(\.source))
        let usable = found.filter { !missingSources.contains($0.source) }
        let onPage = Set((model.extraPage?.widgets ?? []).map(\.source))

        List {
            ForEach(WidgetGroup.allCases, id: \.self) { group in
                let rows = usable.filter { WidgetCatalogue.group(of: $0.source) == group }
                if !rows.isEmpty {
                    Section {
                        ForEach(rows, id: \.source) { entry in
                            Button { onSelect(entry.source) } label: {
                                WidgetDataRow(source: entry.source, isOnPage: onPage.contains(entry.source),
                                              isCurrent: entry.source == current)
                            }
                            .accessibilityAddTraits(entry.source == current ? .isSelected : [])
                        }
                    } header: {
                        HUDListHeader(group.title)
                    }
                    .hudRow()
                }
            }
            if !missing.isEmpty {
                Section {
                    ForEach(missing, id: \.source) { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.name).foregroundStyle(palette.stale)
                            Text("Not available").font(.caption).foregroundStyle(palette.stale)
                        }
                        .frame(maxWidth: .infinity, minHeight: HUDTheme.minTouch, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                } header: {
                    HUDListHeader("Not available on this vehicle")
                }
                .hudRow()
            }
            if found.isEmpty {
                Text("No data named '\(query)'")
                    .foregroundStyle(palette.textSecondary)
                    .frame(minHeight: HUDTheme.minTouch)
                    .hudRow()
            } else if model.sessionState != .polling {
                Section {
                    EmptyView()
                } footer: {
                    HUDListFooter("Available data is checked after connecting.")
                }
            }
        }
        .hudList()
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search data")
        .autocorrectionDisabled()
        .navigationTitle("Choose data")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Reads its own value, so new data redraws rows and not the whole list.
private struct WidgetDataRow: View {
    var source: WidgetSource
    var isOnPage: Bool
    var isCurrent: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette

    var body: some View {
        let sample = WidgetSample.read(source, model: model)
        HStack(spacing: 12) {
            Image(systemName: sample.info.symbol)
                .foregroundStyle(palette.accent)
                .frame(width: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(sample.info.name)
                    .foregroundStyle(palette.textPrimary)
                    .multilineTextAlignment(.leading)
                if isOnPage {
                    Text("On page").font(.caption).foregroundStyle(palette.textSecondary)
                }
            }
            Spacer(minLength: 8)
            Text(sample.isFresh ? "\(sample.text) \(sample.unit)" : sample.unit)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
            if isCurrent {
                Image(systemName: "checkmark").fontWeight(.semibold)
                    .foregroundStyle(palette.accent)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: HUDTheme.minTouch)
        .contentShape(Rectangle())
    }
}
