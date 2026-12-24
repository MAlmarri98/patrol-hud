// dashboard_page.dart. Port of DashboardPage.swift: what a page of widgets needs beyond the types in
// interfaces.dart. The JSON codecs (one bad widget never costs the page) are in app_settings.dart.

import 'package:app/core/interfaces.dart';
import 'package:app/core/vehicle/app_settings.dart';

extension WidgetSourceInfo on WidgetSource {
  /// The saved text form, for example `std.rpm` or `trip.distance`.
  String get id => WidgetSourceCodec.toJson(this);

  /// Null for fuel rate, trip and phone values.
  MetricKey? get metricKey => switch (this) {
        MetricSource(:final MetricKey key) => key,
        FuelRateSource() || TripSource() || PhoneSource() || UnknownSource() => null,
      };
}

extension DashboardPageInfo on DashboardPage {
  /// Sources shown as a graph, in page order without duplicates.
  List<WidgetSource> get graphSources => <WidgetSource>{
        for (final DashboardWidget w in widgets)
          if (w.style == WidgetStyle.graph) w.source,
      }.toList();
}
