// TripListView.swift (WP5). Trip history list with totals header and swipe delete.
import SwiftUI
import PIDDecoding
import VehicleState

struct TripListView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @State private var refs: [TripSummaryRef] = []
    @State private var loadError: String?

    var body: some View {
        NavigationStack {
            Group {
                if refs.isEmpty {
                    ContentUnavailableView {
                        Label("No trips yet", systemImage: "road.lanes")
                    } description: {
                        Text(loadError ?? "No trips yet. Start driving or run Demo.")
                    }
                } else {
                    List {
                        Section { totals }
                        Section {
                            ForEach(refs, id: \.id) { ref in
                                NavigationLink(value: ref.id) { row(ref) }
                                    .listRowBackground(palette.surface)
                            }
                            .onDelete(perform: delete)
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(palette.bg)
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
                if !refs.isEmpty { ToolbarItem(placement: .topBarTrailing) { EditButton() } }
            }
            .onAppear(perform: reload)
            .refreshable { reload() }
        }
    }

    private var totals: some View {
        let km = refs.compactMap(\.summary.distanceKm).reduce(0, +)
        let secs = refs.map { Self.seconds($0.summary.duration) }.reduce(0, +)
        return HStack {
            stat("TRIPS", "\(refs.count)")
            Spacer()
            stat("DISTANCE", String(format: "%.1f km", km))
            Spacer()
            stat("TIME", Self.format(duration: secs))
        }
        .accessibilityElement(children: .combine)
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HUDLabel(title)
            Text(value).font(HUDTheme.numeral(size: 22)).foregroundStyle(palette.textPrimary)
        }
    }

    private func row(_ ref: TripSummaryRef) -> some View {
        let s = ref.summary
        let avg: String = {
            let secs = Self.seconds(s.duration)
            guard let d = s.distanceKm, secs > 0 else { return ReadingFormatter.placeholder }
            return String(format: "%.0f km/h", d / (secs / 3600))
        }()
        return VStack(alignment: .leading, spacing: 6) {
            Text(ref.start.formatted(date: .abbreviated, time: .shortened))
                .font(.headline).foregroundStyle(palette.textPrimary)
            HStack(spacing: 16) {
                Text(Self.format(duration: Self.seconds(s.duration)))
                Text(s.distanceKm.map { String(format: "%.1f km", $0) } ?? ReadingFormatter.placeholder)
                Text("Max \(s.maxCoolant.map { String(format: "%.0f", $0) } ?? ReadingFormatter.placeholder) \u{00B0}C")
                Text("Avg \(avg)")
            }
            .font(HUDTheme.consoleFont).foregroundStyle(palette.textSecondary)
            .lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 16) {
                Text("Fuel used \(s.fuelLiters.map { String(format: "%.1f L", $0) } ?? ReadingFormatter.placeholder)")
                Text("Avg \(s.avgLitersPer100.map { String(format: "%.1f L/100 km", $0) } ?? ReadingFormatter.placeholder) approx.")
            }
            .font(HUDTheme.consoleFont).foregroundStyle(palette.textSecondary)
            .lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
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
