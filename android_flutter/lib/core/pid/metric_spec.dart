// metric_spec.dart. Standard mode 01 metrics: metadata and formulas (Swift: PIDDecoding/MetricSpec.swift).

import '../interfaces.dart';

class MetricSpec {
  const MetricSpec({
    required this.id,
    required this.pid,
    required this.name,
    required this.unit,
    required this.dataBytes,
    required this.range,
    required this.decimals,
    required this.pollClass,
  });

  final MetricID id;
  final PID pid;
  final String name;
  final String unit;
  final int dataBytes;
  final NumRange range;
  final int decimals;
  final PollClass pollClass;

  /// Decodes the data bytes after the `41 xx` echo (extra bytes are ignored). Null if there are too
  /// few bytes or the result is outside [range].
  double? decode(List<int> data) {
    if (dataBytes <= 0 || data.length < dataBytes) return null;
    final a = data[0].toDouble();
    final b = data.length > 1 ? data[1].toDouble() : 0.0;
    final double value;
    switch (id) {
      case MetricID.rpm:
        value = (256 * a + b) / 4;
      case MetricID.speed:
        value = a;
      case MetricID.throttle:
      case MetricID.load:
        value = a * 100 / 255;
      case MetricID.coolant:
      case MetricID.intakeTemp:
      case MetricID.oilTemp:
        value = a - 40;
      case MetricID.voltage:
        value = (256 * a + b) / 1000;
      case MetricID.maf:
        value = (256 * a + b) / 100;
      case MetricID.timing:
        value = a / 2 - 64;
      case MetricID.stft1:
      case MetricID.ltft1:
        value = (a - 128) * 100 / 128;
      case MetricID.boost:
      case MetricID.baro:
        value = a; // raw kPa; the reducer turns boost into bar
    }
    return value.isFinite && range.contains(value) ? value : null;
  }
}

abstract final class StandardPIDs {
  /// Ranges are the full physical range of each SAE J1979 formula. `boost` is PID 010B in raw kPa.
  static const List<MetricSpec> all = <MetricSpec>[
    MetricSpec(
      id: MetricID.rpm,
      pid: PID(0x01, 0x0C),
      name: 'Engine RPM',
      unit: 'rpm',
      dataBytes: 2,
      range: NumRange(0, 16383.75),
      decimals: 0,
      pollClass: PollClass.fast,
    ),
    MetricSpec(
      id: MetricID.speed,
      pid: PID(0x01, 0x0D),
      name: 'Speed',
      unit: 'km/h',
      dataBytes: 1,
      range: NumRange(0, 255),
      decimals: 0,
      pollClass: PollClass.medium,
    ),
    MetricSpec(
      id: MetricID.throttle,
      pid: PID(0x01, 0x11),
      name: 'Throttle',
      unit: '%',
      dataBytes: 1,
      range: NumRange(0, 100),
      decimals: 0,
      pollClass: PollClass.medium,
    ),
    MetricSpec(
      id: MetricID.load,
      pid: PID(0x01, 0x04),
      name: 'Engine Load',
      unit: '%',
      dataBytes: 1,
      range: NumRange(0, 100),
      decimals: 0,
      pollClass: PollClass.medium,
    ),
    MetricSpec(
      id: MetricID.coolant,
      pid: PID(0x01, 0x05),
      name: 'Coolant',
      unit: '°C',
      dataBytes: 1,
      range: NumRange(-40, 215),
      decimals: 0,
      pollClass: PollClass.slow,
    ),
    MetricSpec(
      id: MetricID.voltage,
      pid: PID(0x01, 0x42),
      name: 'Voltage',
      unit: 'V',
      dataBytes: 2,
      range: NumRange(0, 65.535),
      decimals: 1,
      pollClass: PollClass.slow,
    ),
    MetricSpec(
      id: MetricID.intakeTemp,
      pid: PID(0x01, 0x0F),
      name: 'Intake Air',
      unit: '°C',
      dataBytes: 1,
      range: NumRange(-40, 215),
      decimals: 0,
      pollClass: PollClass.verySlow,
    ),
    MetricSpec(
      id: MetricID.maf,
      pid: PID(0x01, 0x10),
      name: 'MAF',
      unit: 'g/s',
      dataBytes: 2,
      range: NumRange(0, 655.35),
      decimals: 1,
      pollClass: PollClass.slow,
    ),
    MetricSpec(
      id: MetricID.timing,
      pid: PID(0x01, 0x0E),
      name: 'Timing Advance',
      unit: '°',
      dataBytes: 1,
      range: NumRange(-64, 63.5),
      decimals: 1,
      pollClass: PollClass.slow,
    ),
    MetricSpec(
      id: MetricID.stft1,
      pid: PID(0x01, 0x06),
      name: 'STFT B1',
      unit: '%',
      dataBytes: 1,
      range: NumRange(-100, 99.21875),
      decimals: 1,
      pollClass: PollClass.verySlow,
    ),
    MetricSpec(
      id: MetricID.ltft1,
      pid: PID(0x01, 0x07),
      name: 'LTFT B1',
      unit: '%',
      dataBytes: 1,
      range: NumRange(-100, 99.21875),
      decimals: 1,
      pollClass: PollClass.verySlow,
    ),
    MetricSpec(
      id: MetricID.oilTemp,
      pid: PID(0x01, 0x5C),
      name: 'Oil Temp',
      unit: '°C',
      dataBytes: 1,
      range: NumRange(-40, 215),
      decimals: 0,
      pollClass: PollClass.slow,
    ),
    MetricSpec(
      id: MetricID.boost,
      pid: PID(0x01, 0x0B),
      name: 'Boost',
      unit: 'bar',
      dataBytes: 1,
      range: NumRange(0, 255),
      decimals: 2,
      pollClass: PollClass.medium,
    ),
    MetricSpec(
      id: MetricID.baro,
      pid: PID(0x01, 0x33),
      name: 'Barometric',
      unit: 'kPa',
      dataBytes: 1,
      range: NumRange(0, 255),
      decimals: 0,
      pollClass: PollClass.verySlow,
    ),
  ];

  /// Every [MetricID] has exactly one entry in [all].
  static MetricSpec spec(MetricID id) => all.firstWhere((s) => s.id == id);

  /// The standard metric for a mode 01 PID code, if any.
  static MetricSpec? specForCode(int code) {
    for (final s in all) {
      if (s.pid.mode == 0x01 && s.pid.code == code) return s;
    }
    return null;
  }
}
