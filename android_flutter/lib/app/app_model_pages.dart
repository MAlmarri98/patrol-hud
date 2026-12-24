// Dashboard page 2: which page is shown, the values, availability and graphs of its widgets.
// Swift: the page part of AppModel.swift. A separate class because Dart privates stop at the file.

import 'dart:async';

import '../core/elm/consult_ii_metrics.dart';
import '../core/interfaces.dart';
import '../core/pid/core_types.dart';
import '../core/pid/metric_spec.dart';
import '../core/vehicle/app_settings.dart';
import '../core/vehicle/dashboard_page.dart';
import '../core/vehicle/dashboard_poll_planner.dart';
import '../core/vehicle/history_buffer.dart';
import '../core/vehicle/widget_catalogue.dart';

/// What the page logic needs from the app model.
abstract interface class DashboardPagesHost {
  AppSettings get settings;

  /// Stores the pages through the normal settings path.
  void storePages(List<DashboardPage> pages);

  TimeSource get time;
  VehicleSnapshot get snapshot;
  FuelView get fuel;
  PhoneReadings get phoneReadings;
  bool get isPolling;
  bool get accelerationTestActive;
  bool get isConsult;
  bool get isForeground;

  /// False when horsepower and fuel have no valid basis (standard OBD-II on the Patrol).
  bool get derivedAllowed;
  bool get hasTrip;
  DateTime? get tripStartedAt;
  Set<PID> get supported;
  Set<int> get refusedConsultIDs;
  void applyPollPlan();
}

class DashboardPagesModel {
  DashboardPagesModel(this._host);

  static const Duration _settleTime = Duration(milliseconds: 500);

  final DashboardPagesHost _host;
  final HistoryStore _history = HistoryStore();

  DashboardPageID _pageShown = DashboardPageID.main;
  bool _onScreen = false;
  CancelToken? _settle;

  DashboardPage? get extraPage {
    final List<DashboardPage> pages = _host.settings.extraPages;
    return pages.isEmpty ? null : pages.first;
  }

  PollContext get pollContext => PollContext.resolve(
        testRunning: _host.accelerationTestActive,
        page2Selected: _pageShown == DashboardPageID.extra && extraPage != null,
        dashboardOnScreen: _onScreen,
        foreground: _host.isForeground,
      );

  void dispose() {
    _settle?.cancel();
    _settle = null;
  }

  // Editing

  void addExtraPage() {
    final List<DashboardPage> pages = _host.settings.extraPages;
    if (pages.length >= AppSettings.maxExtraPages) return;
    final List<DashboardWidget> widgets = WidgetCatalogue.starterSet(
      isAvailable: (WidgetSource source) => availability(source) != SourceAvailability.unavailable,
    );
    _host.storePages(<DashboardPage>[...pages, DashboardPage(id: newUuid(), widgets: widgets)]);
  }

  void removeExtraPage() {
    _pageShown = DashboardPageID.main;
    _host.storePages(const <DashboardPage>[]);
    _history.prune(keeping: const <WidgetSource>{});
  }

  void editExtraPage(DashboardPage Function(DashboardPage page) change) {
    final DashboardPage? old = extraPage;
    if (old == null) return;
    DashboardPage next = change(old);
    if (next.widgets.length > DashboardPage.maxWidgets) {
      next = next.copyWith(widgets: next.widgets.sublist(0, DashboardPage.maxWidgets));
    }
    if (next == old) return;
    _host.storePages(<DashboardPage>[next, ..._host.settings.extraPages.skip(1)]);
  }

  void endEditing() => _history.prune(keeping: _graphSources.toSet());

  // Visibility

  void dashboardVisible(DashboardPageID page, {required bool onScreen}) {
    if (page == _pageShown && onScreen == _onScreen) return;
    final bool swiped = page != _pageShown && onScreen && _onScreen;
    _pageShown = page;
    _onScreen = onScreen;
    _settle?.cancel();
    _settle = null;
    if (!_host.isConsult) return;
    if (!swiped) {
      _host.applyPollPlan();
      return;
    }
    final CancelToken token = CancelToken();
    _settle = token;
    unawaited(_applyAfterSettle(token));
  }

  Future<void> _applyAfterSettle(CancelToken token) async {
    try {
      await _host.time.sleep(_settleTime, cancel: token);
    } on CancelledException {
      return;
    }
    if (!token.isCancelled) _host.applyPollPlan();
  }

  // Values

  WidgetReading widgetReading(WidgetSource source) {
    final FuelView fuel = _host.fuel;
    final bool fuelShown = _host.derivedAllowed;
    switch (source) {
      case MetricSource(:final MetricKey key):
        final Reading reading = _host.snapshot.reading(key);
        if (key != ConsultIIMetrics.fuelEconomy.key || !fuelShown) return WidgetReading(reading);
        return WidgetReading(
          reading,
          switch (fuel.display()?.unit) {
            FuelDisplayUnit.litersPer100 => 'L/100 km',
            FuelDisplayUnit.litersPerHour => 'L/h',
            null => null,
          },
        );
      case FuelRateSource():
        return _computed(_host.isPolling && fuelShown ? fuel.smoothedLitersPerHour : null);
      case TripSource(:final TripValue value):
        if (!_host.hasTrip) return _computed(null);
        return _computed(_tripValue(value, fuel, fuelShown));
      case PhoneSource(:final PhoneValue value):
        return _computed(_phoneValue(value));
      case UnknownSource():
        return const WidgetReading(Reading.missing);
    }
  }

  double? _tripValue(TripValue value, FuelView fuel, bool fuelShown) {
    switch (value) {
      case TripValue.distance:
        return fuel.tripKm;
      case TripValue.duration:
        final DateTime? started = _host.tripStartedAt;
        return started == null ? null : _host.time.now().timeIntervalSince(started);
      case TripValue.fuelUsed:
        return !fuelShown || fuel.method == null ? null : fuel.tripLiters;
      case TripValue.average:
        return fuelShown ? fuel.tripAverage : null;
    }
  }

  double? _phoneValue(PhoneValue value) {
    final PhoneReadings phone = _host.phoneReadings;
    return switch (value) {
      PhoneValue.speed => phone.gpsSpeedKmh,
      PhoneValue.altitude => phone.altitudeMeters,
      PhoneValue.heading => phone.heading?.degrees,
      PhoneValue.roll => phone.attitude?.rollDegrees,
      PhoneValue.pitch => phone.attitude?.pitchDegrees,
    };
  }

  WidgetReading _computed(double? value) => WidgetReading(
        value == null
            ? Reading.missing
            : Reading(value: value, date: _host.time.now(), status: ReadingStatus.fresh),
      );

  SourceAvailability availability(WidgetSource source) {
    final bool polling = _host.isPolling;
    if (polling && !_host.derivedAllowed && _needsFuelModel(source)) {
      return SourceAvailability.unavailable;
    }
    final AppSettings settings = _host.settings;
    return WidgetCatalogue.availability(
      source,
      profile: settings.layoutProtocol,
      isConnected: polling,
      supported: <MetricKey>{
        for (final MetricID id in MetricID.values)
          if (_isSupported(id)) StandardMetric(id),
      },
      refused: <MetricKey>{
        for (final int id in _host.refusedConsultIDs)
          if (ConsultIIMetrics.key(id) case final MetricKey key) key,
      },
      customPIDs: <String>[
        for (final CustomPID custom in settings.session.customPIDs)
          if (custom.enabled) custom.id,
      ],
    );
  }

  static bool _needsFuelModel(WidgetSource source) => switch (source) {
        MetricSource(:final MetricKey key) =>
          ConsultIIMetrics.fuelKeys.contains(key) || key == ConsultIIMetrics.horsepower.key,
        FuelRateSource() => true,
        TripSource(:final TripValue value) =>
          value == TripValue.fuelUsed || value == TripValue.average,
        PhoneSource() || UnknownSource() => false,
      };

  bool _isSupported(MetricID id) {
    final Set<PID> supported = _host.supported;
    return supported.isEmpty || supported.contains(StandardPIDs.spec(id).pid);
  }

  // Graphs

  List<WidgetSource> get _graphSources => extraPage?.graphSources ?? const <WidgetSource>[];

  void trackHistory() => _history.track(_graphSources.toSet());

  void markGapAll() => _history.markGapAll();

  List<HistoryPoint> history(WidgetSource source, GraphSpan span) =>
      _history.points(source, since: _host.time.now().subtract(span.duration));

  void recordSample(Sample sample) {
    final WidgetSource source = MetricSource(sample.key);
    if (!_history.isTracked(source)) return;
    final Reading reading = _host.snapshot.reading(sample.key);
    final double? value = reading.value;
    if (value == null || reading.status != ReadingStatus.fresh) return;
    _history.add(source, value, at: sample.date);
  }

  void recordComputed(DateTime now) {
    for (final WidgetSource source in _graphSources) {
      if (HistoryStore.isPolled(source)) continue;
      final double? value = _graphValue(source);
      if (value == null) {
        _history.markGap(source);
      } else {
        _history.add(source, value, at: now);
      }
    }
  }

  double? _graphValue(WidgetSource source) {
    if (source is MetricSource) {
      if (!_host.isPolling) return null;
      if (source.key == ConsultIIMetrics.fuelEconomy.key) {
        return _host.derivedAllowed ? _host.fuel.instantLitersPer100 : null;
      }
    }
    final Reading reading = widgetReading(source).reading;
    return reading.status == ReadingStatus.fresh ? reading.value : null;
  }
}
