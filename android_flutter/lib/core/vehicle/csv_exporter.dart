// csv_exporter.dart. Port of CSVExporter.swift. RFC 4180 export of one trip: CRLF line ends, one row per
// recorded second, an empty cell where a metric has no value.

import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:app/core/pid/metric_spec.dart';
import 'package:app/core/vehicle/reading_formatter.dart';

typedef MetricLabel = ({String name, String unit});

abstract final class CSVExporter {
  /// Columns: UTC time, seconds since the start, standard metrics in their usual order, custom ones by name.
  static String csv(Trip trip, {required Map<MetricKey, MetricLabel> names}) {
    final Set<MetricKey> keys = <MetricKey>{...names.keys};
    for (final TripRow row in trip.rows) {
      keys.addAll(row.values.keys);
    }
    final List<MetricKey> columns = _orderedColumns(keys, names);
    final StringBuffer out = StringBuffer();
    _writeLine(out, <String>[
      'time',
      'elapsed_s',
      for (final MetricKey key in columns) _headerLabel(key, names),
    ]);
    for (final TripRow row in trip.rows) {
      _writeLine(out, <String>[
        _time(row.date),
        _elapsed(row.date.timeIntervalSince(trip.start)),
        for (final MetricKey key in columns) _cell(row.values[key]),
      ]);
    }
    return out.toString();
  }

  /// Quotes a field containing a comma, a double quote, CR or LF; embedded quotes are doubled.
  static String escape(String field) {
    if (!field.contains(RegExp('[,"\r\n]'))) return field;
    return '"${field.replaceAll('"', '""')}"';
  }

  static void _writeLine(StringBuffer out, List<String> fields) {
    out
      ..write(fields.map(escape).join(','))
      ..write('\r\n');
  }

  static String _cell(double? value) => value == null || !value.isFinite ? '' : value.toString();

  /// ISO 8601 in UTC, whole seconds.
  static String _time(DateTime date) => '${date.toUtc().toIso8601String().split('.').first}Z';

  static List<MetricKey> _orderedColumns(Set<MetricKey> keys, Map<MetricKey, MetricLabel> names) {
    String name(CustomMetric key) => names[key]?.name ?? key.uuid;
    final List<CustomMetric> custom = keys.whereType<CustomMetric>().toList()
      ..sort((CustomMetric a, CustomMetric b) {
        final int byName = name(a).compareTo(name(b));
        return byName != 0 ? byName : a.uuid.compareTo(b.uuid);
      });
    return <MetricKey>[
      for (final MetricID id in MetricID.values)
        if (keys.contains(StandardMetric(id))) StandardMetric(id),
      ...custom,
    ];
  }

  static String _headerLabel(MetricKey key, Map<MetricKey, MetricLabel> names) {
    final MetricLabel label = names[key] ?? _defaultLabel(key);
    return label.unit.isEmpty ? label.name : '${label.name} (${label.unit})';
  }

  static MetricLabel _defaultLabel(MetricKey key) {
    switch (key) {
      case StandardMetric(:final MetricID id):
        final MetricSpec spec = StandardPIDs.spec(id);
        return (name: spec.name, unit: spec.unit);
      case CustomMetric(:final String uuid):
        return (name: uuid, unit: '');
    }
  }

  static String _elapsed(double seconds) {
    final String text = ReadingFormatter.number(seconds, decimals: 3) ?? '';
    return text.replaceFirst(RegExp(r'\.?0+$'), '');
  }
}
