// AppModel+DashboardPages.swift. Second dashboard page: editing, widget values, availability and history (PLAN 11.8).
import Foundation
import PIDDecoding
import ELM327
import VehicleState

enum DashboardPageID: String, Hashable, Sendable { case main, extra }

struct WidgetReading: Equatable, Sendable {
    var reading: Reading
    /// Set only when the unit depends on the moment (fuel economy: L/100 km moving, L/h standing).
    var unit: String?
}

extension AppModel {
    // MARK: Page

    var extraPage: DashboardPage? { settings.extraPages.first }

    /// Adds page 2 with the suggested widgets this car can show.
    func addExtraPage() {
        guard settings.extraPages.count < AppSettings.maxExtraPages else { return }
        let widgets = WidgetCatalogue.starterSet { availability($0) != .unavailable }
        settings.extraPages.append(DashboardPage(widgets: widgets))
    }

    func removeExtraPage() {
        guard extraPage != nil else { return }
        pageShown = .main
        settings.extraPages = []
        historyStore.prune(keeping: [])
    }

    /// Saves at once. Call `endEditingExtraPage()` when edit mode ends.
    func editExtraPage(_ change: (inout DashboardPage) -> Void) {
        guard var page = extraPage else { return }
        change(&page)
        if page.widgets.count > DashboardPage.maxWidgets {
            page.widgets = Array(page.widgets.prefix(DashboardPage.maxWidgets))
        }
        guard page != extraPage else { return }
        settings.extraPages[0] = page
    }

    /// Edit mode ended: Undo is no longer possible, so the history of removed graphs goes too.
    func endEditingExtraPage() {
        historyStore.prune(keeping: Set(extraPage?.graphSources ?? []))
    }

    /// The dashboard reports the settled page and whether it is on screen. A swipe has to rest for 0.5 s
    /// before the car is asked for other values.
    func dashboardVisible(page: DashboardPageID, onScreen: Bool) {
        guard page != pageShown || onScreen != dashboardOnScreen else { return }
        let swiped = page != pageShown && onScreen && dashboardOnScreen
        pageShown = page
        dashboardOnScreen = onScreen
        pageSettle?.cancel()
        pageSettle = nil
        guard isConsultSession else { return }
        guard swiped else {
            applyPollPlan()
            return
        }
        pageSettle = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.applyPollPlan()
        }
    }

    /// Seconds until every widget was refreshed once on the Patrol; nil when unknown or not slowed by widgets.
    var widgetRoundSeconds: Double? {
        guard isConsultSession, sessionState == .polling else { return nil }
        return consultPlan?.roundSeconds(requestsPerSecond: consultRequestRate)
    }

    // MARK: Values

    func widgetReading(_ source: WidgetSource) -> WidgetReading {
        switch source {
        case .metric(let key):
            var unit: String?
            if key == ConsultIIMetrics.fuelEconomy.key, let display = fuel.display() {
                unit = switch display {
                case .litersPer100: "L/100 km"
                case .litersPerHour: "L/h"
                }
            }
            return WidgetReading(reading: snapshot.reading(key), unit: unit)
        case .fuelRate:
            return Self.computed(sessionState == .polling ? fuel.smoothedLitersPerHour : nil)
        case .trip(let value):
            guard tripRecorder.currentTrip != nil else { return Self.computed(nil) }
            return switch value {
            case .distance: Self.computed(fuel.tripKm)
            case .duration: Self.computed(tripStartedAt.map { Date.now.timeIntervalSince($0) })
            case .fuelUsed: Self.computed(fuel.method == nil ? nil : fuel.tripLiters)
            case .average: Self.computed(fuel.tripAverage)
            }
        case .phone(let value):
            let r = phone.readings
            return switch value {
            case .speed: Self.computed(r.gpsSpeedKmh)
            case .altitude: Self.computed(r.altitudeMeters)
            case .heading: Self.computed(r.heading?.degrees)
            case .roll: Self.computed(r.attitude?.rollDegrees)
            case .pitch: Self.computed(r.attitude?.pitchDegrees)
            }
        case .unknown:
            return Self.computed(nil)
        }
    }

    private static func computed(_ value: Double?) -> WidgetReading {
        WidgetReading(reading: Reading(value: value, date: .now, status: value == nil ? .missing : .fresh), unit: nil)
    }

    func availability(_ source: WidgetSource) -> SourceAvailability {
        let discovered = diagnostics.supported
        let supported = MetricID.allCases.map { MetricKey.standard($0) }
            .filter { GaugePickerLogic.isSupported($0, supported: discovered) }
        return WidgetCatalogue.availability(
            source, profile: settings.layoutProtocol, isConnected: sessionState == .polling,
            supported: Set(supported), refused: Set(refusedConsultIDs.compactMap { ConsultIIMetrics.key(for: $0) }),
            customPIDs: settings.session.customPIDs.filter(\.enabled).map(\.id))
    }

    // MARK: History

    func history(_ source: WidgetSource, span: GraphSpan) -> [HistoryPoint] {
        historyStore.points(source, since: Date.now.addingTimeInterval(-span.seconds))
    }

    /// Records the graphs of page 2, also while it is hidden.
    func trackHistory() {
        historyStore.track(Set(extraPage?.graphSources ?? []))
    }

    /// A vehicle value, in display units, with the time it was read.
    func recordHistory(of sample: Sample) {
        let source = WidgetSource.metric(sample.key)
        guard historyStore.isTracked(source) else { return }
        let reading = snapshot.reading(sample.key)
        guard reading.status == .fresh, let value = reading.value else { return }
        historyStore.add(source, value, at: sample.date)
    }

    /// Derived, trip and phone values, every 500 ms. No value is a gap, never a repeated one.
    func recordComputedHistory(now: Date) {
        for source in extraPage?.graphSources ?? [] where !HistoryStore.isPolled(source) {
            if let value = graphValue(source) {
                historyStore.add(source, value, at: now)
            } else {
                historyStore.markGap(source)
            }
        }
    }

    private func graphValue(_ source: WidgetSource) -> Double? {
        if case .metric(let key) = source {
            guard sessionState == .polling else { return nil }
            // L/h while standing never joins an L/100 km line.
            if key == ConsultIIMetrics.fuelEconomy.key { return fuel.instantLitersPer100 }
        }
        let reading = widgetReading(source).reading
        return reading.status == .fresh ? reading.value : nil
    }
}
