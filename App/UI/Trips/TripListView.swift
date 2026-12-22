// TripListView.swift (WP5). Trip history list with totals header and swipe delete.
import SwiftUI
import PIDDecoding
import VehicleState

struct TripListView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var refs: [TripSummaryRef] = []
    @State private var loadError: String?
    @State private var width: CGFloat = 0

    /// Two titled links and Edit need a Pro Max width at normal text sizes.
    private var fitsBothTitles: Bool { width >= 430 && typeSize <= .large }

    var body: some View {
        NavigationStack {
            Group {
                if refs.isEmpty {
                    emptyState
                } else {
                    List {
                        Section {
                            totals
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        }
                        Section {
                            ForEach(refs, id: \.id) { ref in
                                NavigationLink(value: ref.id) { row(ref) }
                                    .listRowBackground(palette.surface)
                                    .listRowSeparatorTint(palette.hairline)
                            }
                            .onDelete(perform: delete)
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(palette.bg)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .navigationTitle("Trips")
            .navigationDestination(for: UUID.self) { id in
                if let ref = refs.first(where: { $0.id == id }) { TripDetailView(ref: ref) }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink { AccelerationTestView() } label: {
                        Label("Acceleration test", systemImage: "stopwatch").labelStyle(.titleAndIcon)
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink { OffRoadView() } label: {
                        let label = Label("Off-road", systemImage: "mountain.2.fill")
                        if fitsBothTitles { label.labelStyle(.titleAndIcon) } else { label.labelStyle(.iconOnly) }
                    }
                }
                if !refs.isEmpty { ToolbarItem(placement: .topBarTrailing) { EditButton() } }
            }
            .onAppear(perform: reload)
            .refreshable { reload() }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 20) {
            HUDRidge()
                .aspectRatio(3, contentMode: .fit)
                .frame(maxWidth: 240)
                .accessibilityHidden(true)
            Text(loadError ?? "No trips yet. Start driving or run Demo.")
                .font(.body)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(HUDTheme.sectionGap)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var totals: some View {
        let km = refs.compactMap(\.summary.distanceKm).reduce(0, +)
        let secs = refs.map { Self.seconds($0.summary.duration) }.reduce(0, +)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return layout {
            HUDStat(label: "Trips", value: "\(refs.count)")
                .frame(maxWidth: .infinity, alignment: .leading)
            HUDStat(label: "Distance", value: String(format: "%.1f", km), unit: "km")
                .frame(maxWidth: .infinity, alignment: .leading)
            HUDStat(label: "Time", value: Self.format(duration: secs))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .hudCard()
        .accessibilityElement(children: .combine)
    }

    private func row(_ ref: TripSummaryRef) -> some View {
        let s = ref.summary
        let isLarge = typeSize.isAccessibilitySize
        let layout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 4) {
                Text(ref.start.formatted(date: .abbreviated, time: .shortened))
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                Text("\(Self.format(duration: Self.seconds(s.duration))) \u{00B7} \(Self.text(s.distanceKm, unit: "km"))")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(palette.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: isLarge ? .leading : .trailing, spacing: 4) {
                HStack(spacing: 6) {
                    HUDTag("approx.", kind: .reference)
                    Text("Fuel \(Self.text(s.fuelLiters, unit: "L"))")
                        .foregroundStyle(palette.textPrimary)
                        .accessibilityLabel("Fuel used \(Self.spoken(s.fuelLiters, unit: "liters"))")
                }
                Text("Avg \(Self.text(s.avgLitersPer100, unit: "L/100 km"))")
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityLabel("Average \(Self.spoken(s.avgLitersPer100, unit: "liters per 100 kilometers"))")
            }
            .font(.subheadline)
            .monospacedDigit()
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private static func text(_ value: Double?, unit: String) -> String {
        value.map { String(format: "%.1f", $0) + " " + unit } ?? ReadingFormatter.placeholder
    }

    private static func spoken(_ value: Double?, unit: String) -> String {
        value.map { String(format: "%.1f", $0) + " " + unit } ?? "no data"
    }

    private func delete(at offsets: IndexSet) {
        for i in offsets {
            do { try model.trips.delete(refs[i].id) } catch { loadError = error.localizedDescription }
        }
        reload()
    }

    private func reload() {
        do {
            refs = try model.trips.list().sorted { $0.start > $1.start }
            loadError = nil
        } catch {
            refs = []
            loadError = "Could not read trips: \(error.localizedDescription)"
        }
    }

    static func seconds(_ d: Duration) -> Double {
        Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
    }

    static func format(duration secs: Double) -> String {
        let t = Int(secs.rounded())
        let h = t / 3600, m = (t % 3600) / 60, s = t % 60
        return h > 0 ? String(format: "%dh %02dm", h, m) : String(format: "%dm %02ds", m, s)
    }
}
