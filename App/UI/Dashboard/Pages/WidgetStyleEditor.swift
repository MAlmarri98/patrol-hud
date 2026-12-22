// WidgetStyleEditor.swift (DESIGN 14.6). Style, size and graph span of one widget, with live previews.
import SwiftUI
import PIDDecoding
import ELM327
import VehicleState

struct WidgetStyleEditor: View {
    @Binding var widget: DashboardWidget
    var isNew: Bool
    /// Nil while adding: Back leads to the data list.
    var onChangeData: (() -> Void)?
    var onSave: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat = 0

    var body: some View {
        let sample = WidgetSample.read(widget.source, model: model)
        let allowed = WidgetCatalogue.allowedStyles(for: widget.source, hasRange: sample.info.range != nil)
        let suggested = WidgetCatalogue.suggestion(for: widget.source).style
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 16) {
                preview(sample)
                if let onChangeData {
                    Button("Change data", systemImage: "arrow.left.arrow.right", action: onChangeData)
                        .buttonStyle(HUDSecondaryButtonStyle(fillsWidth: true))
                }
                HUDSectionHeader("Style")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: HUDTheme.gap, alignment: .top),
                                         count: typeSize.isAccessibilitySize ? 1 : 2), spacing: HUDTheme.gap) {
                    ForEach(WidgetStyle.allCases, id: \.self) { style in
                        styleCard(style, sample: sample, isAllowed: allowed.contains(style),
                                  isSuggested: style == suggested)
                    }
                }
                HUDSectionHeader("Size")
                Picker("Size", selection: $widget.size) {
                    Text("Half").tag(WidgetSize.half)
                    Text("Full").tag(WidgetSize.full)
                }
                .pickerStyle(.segmented)
                if widget.style == .graph {
                    HUDSectionHeader("Time span")
                    Picker("Time span", selection: $widget.span) {
                        ForEach(GraphSpan.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .padding(.horizontal, HUDTheme.marginPortrait)
            .padding(.vertical, 16)
        }
        .background(palette.bg.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button(isNew ? "Add" : "Save", action: onSave)
                .buttonStyle(HUDPrimaryButtonStyle(fillsWidth: true))
                .hudPinnedBar()
        }
        .navigationTitle(sample.info.name)
        .navigationBarTitleDisplayMode(.inline)
        // New data may not support the old style.
        .onAppear { fixStyle() }
        .onChange(of: widget.source) { fixStyle() }
    }

    /// The card as it will appear on the page.
    private func preview(_ sample: WidgetSample) -> some View {
        let isWide = widget.size == .full
        let half = max((width - HUDTheme.gap) / 2, 120)
        return WidgetContent(widget: widget, sample: sample, isActive: true, isWide: isWide)
            .hudCard(severity: sample.severity)
            .frame(width: isWide || typeSize.isAccessibilitySize || width == 0 ? nil : half)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Preview, \(sample.info.name)")
            .accessibilityValue(sample.spoken)
    }

    private func styleCard(_ style: WidgetStyle, sample: WidgetSample, isAllowed: Bool, isSuggested: Bool) -> some View {
        let isSelected = widget.style == style
        let example = DashboardWidget(id: widget.id, source: widget.source, style: style, size: .half, span: widget.span)
        return Button { widget.style = style } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 4) {
                    Label(style.title, systemImage: style.symbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.accent)
                    }
                }
                if isSuggested { HUDTag("Suggested", kind: .reference) }
                if isAllowed {
                    WidgetContent(widget: example, sample: sample, isActive: true, isWide: false, showsHeader: false)
                } else {
                    Text(reason(sample))
                        .font(.footnote)
                        .foregroundStyle(palette.textSecondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: HUDTheme.innerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: HUDTheme.innerRadius, style: .continuous)
                    .strokeBorder(isSelected ? palette.accent : palette.hairline, lineWidth: isSelected ? 2 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isAllowed)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(style.title)
        .accessibilityValue(isAllowed ? (isSuggested ? "Suggested" : "") : reason(sample))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { if isAllowed { widget.style = style } }
    }

    private func reason(_ sample: WidgetSample) -> String {
        sample.info.range == nil ? "Needs a known range" : "Shown as a number only"
    }

    private func fixStyle() {
        let info = WidgetSourceInfo.info(for: widget.source, settings: model.settings)
        let allowed = WidgetCatalogue.allowedStyles(for: widget.source, hasRange: info.range != nil)
        guard !allowed.contains(widget.style) else { return }
        let s = WidgetCatalogue.suggestion(for: widget.source)
        widget.style = allowed.contains(s.style) ? s.style : .number
        widget.size = s.size
        widget.span = s.span
    }
}
