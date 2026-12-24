// `csv_exporter_test.dart`. Port of CSVTests.swift.
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:app/core/vehicle/csv_exporter.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/vehicle_support_b.dart';

final Map<MetricKey, MetricLabel> _names = <MetricKey, MetricLabel>{
  rpmKey: (name: 'Engine speed', unit: 'rpm'),
  coolantKey: (name: 'Coolant', unit: 'C'),
};

List<String> _lines(String csv) {
  final List<String> parts = csv.split('\r\n');
  if (parts.last.isEmpty) parts.removeLast();
  return parts;
}

Trip _trip(List<TripRow> rows) => Trip(id: newUuid(), start: at(0), end: at(10), rows: rows);

void main() {
  test('headerAndRows', () {
    final Trip trip = _trip(<TripRow>[
      TripRow(at(0), <MetricKey, double>{rpmKey: 750}),
      TripRow(at(1), <MetricKey, double>{rpmKey: 760.5, coolantKey: 90}),
      TripRow(at(1.5), <MetricKey, double>{coolantKey: 91}),
    ]);
    final String csv = CSVExporter.csv(trip, names: _names);
    expect(csv, endsWith('\r\n'));
    final List<String> l = _lines(csv);
    expect(l, hasLength(4));
    expect(l[0], 'time,elapsed_s,Engine speed (rpm),Coolant (C)');
    expect(l[1], '2027-01-15T08:00:00Z,0,750.0,');
    expect(l[2], '2027-01-15T08:00:01Z,1,760.5,90.0');
    expect(l[3], endsWith(',1.5,,91.0'));
  });

  test('absentAndNonFiniteValuesAreEmptyCells', () {
    final Trip trip = _trip(<TripRow>[
      TripRow(at(2), <MetricKey, double>{rpmKey: double.nan}),
    ]);
    expect(_lines(CSVExporter.csv(trip, names: _names))[1], '2027-01-15T08:00:02Z,2,,');
  });

  String header(String name, String unit) => _lines(
        CSVExporter.csv(
          _trip(const <TripRow>[]),
          names: <MetricKey, MetricLabel>{rpmKey: (name: name, unit: unit)},
        ),
      ).single;

  test('emptyTripIsHeaderOnly', () {
    expect(header('Engine speed', 'rpm'), 'time,elapsed_s,Engine speed (rpm)');
  });

  test('emptyUnitHasNoParentheses', () {
    expect(header('Engine speed', ''), 'time,elapsed_s,Engine speed');
  });

  test('quotingOfCommasAndQuotes', () {
    expect(header('Speed, "engine"', 'rpm'), 'time,elapsed_s,"Speed, ""engine"" (rpm)"');
    expect(CSVExporter.escape('plain'), 'plain');
    expect(CSVExporter.escape('a,b'), '"a,b"');
    expect(CSVExporter.escape('say "hi"'), '"say ""hi"""');
    expect(CSVExporter.escape('two\nlines'), '"two\nlines"');
    expect(CSVExporter.escape(''), '');
  });

  test('columnOrderStandardThenCustomByName', () {
    final MetricKey zeta = CustomMetric(newUuid());
    final MetricKey alpha = CustomMetric(newUuid());
    final Map<MetricKey, MetricLabel> names = <MetricKey, MetricLabel>{
      zeta: (name: 'Zeta', unit: ''),
      alpha: (name: 'Alpha', unit: ''),
      coolantKey: (name: 'Coolant', unit: 'C'),
      rpmKey: (name: 'RPM', unit: 'rpm'),
    };
    final Trip trip = _trip(<TripRow>[
      TripRow(at(0), <MetricKey, double>{zeta: 1, alpha: 2, coolantKey: 3, rpmKey: 4}),
    ]);
    final List<String> l = _lines(CSVExporter.csv(trip, names: names));
    expect(l[0], 'time,elapsed_s,RPM (rpm),Coolant (C),Alpha,Zeta');
    expect(l[1], '2027-01-15T08:00:00Z,0,4.0,3.0,2.0,1.0');
  });

  test('keysOnlyInRowsStillGetAColumn', () {
    final Trip trip = _trip(<TripRow>[
      TripRow(at(0), <MetricKey, double>{speedKey: 50}),
    ]);
    final List<String> l = _lines(CSVExporter.csv(trip, names: const <MetricKey, MetricLabel>{}));
    expect(l[0].split(','), hasLength(3));
    expect(l[1], endsWith(',0,50.0'));
  });
}
