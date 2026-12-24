// Port of SimPhysics.swift. Time-based physical models for the simulator scenarios, plus PID value
// encoding. Everything is a pure function of (scenario, seconds since the scenario started): no
// randomness, so tests are deterministic.
import 'dart:math' as math;

import '../interfaces.dart';

abstract final class SimTiming {
  /// In the disconnection scenario the link is dropped this long after each successful open().
  static const Duration dropInterval = Duration(seconds: 20);

  /// In the disconnection scenario open() throws this many times before it succeeds (after every drop too).
  static const int openFailuresBeforeSuccess = 2;
}

/// The physical state of the imaginary car at one instant.
final class SimPhysical {
  SimPhysical({
    required this.rpm,
    required this.speed,
    required this.coolant,
    required this.volts,
    required this.load,
    required this.throttle,
    required this.iat,
    required this.maf,
    required this.timing,
    required this.stft,
    required this.ltft,
    this.oil = 95,
    this.baro = 101,
  });

  double rpm;

  /// km/h
  double speed;

  /// deg C
  double coolant;
  double volts;

  /// %
  double load;

  /// %
  double throttle;

  /// deg C
  double iat;

  /// g/s
  double maf;

  /// deg
  double timing;

  /// %
  double stft;

  /// %
  double ltft;

  /// deg C
  double oil;

  /// kPa
  double baro;

  /// Intake manifold pressure (kPa). The engine has no turbo, so "boost" is vacuum that fades with load.
  double get map => math.min(baro - 2, 22 + load * 0.9);
}

abstract final class SimModel {
  /// [t] = seconds since the scenario started (negative values are treated as 0).
  static SimPhysical state(Scenario scenario, {required double t}) {
    final double s = math.max(0.0, t);
    final SimPhysical p = SimPhysical(
      rpm: 750,
      speed: 0,
      coolant: 90,
      volts: 14.0,
      load: 25,
      throttle: 14,
      iat: 30,
      maf: 3.0,
      timing: 10,
      stft: 1.2 * math.sin(s * 0.7),
      ltft: 2.3,
    );
    switch (scenario) {
      case Scenario.idle:
      case Scenario.disconnection:
        p.rpm = 750 + 25 * math.sin(s * 1.7);
        p.oil = 92;
      case Scenario.coldStart:
        p.rpm = 800 + 500 * math.exp(-s / 60);
        p.coolant = math.min(90.0, 15 + s * 0.4);
        p.oil = math.min(92.0, 15 + s * 0.25);
        p.iat = 15 + math.min(s * 0.05, 10.0);
        p.volts = 14.1;
        p.load = 35;
        p.maf = 4.0;
      case Scenario.driving:
        final double phase = 2.0 * math.pi * s / 60.0;
        final double cyc = 0.5 - 0.5 * math.cos(phase); // 0 ... 1 ... 0 every 60 s
        p.speed = 110 * cyc;
        final double wobble = 40.0 * math.sin(s * 3.0);
        p.rpm = 800.0 + 28.0 * p.speed + wobble;
        p.throttle = 10 + 35 * cyc;
        p.load = 20 + 50 * cyc;
        p.maf = 2 + 35 * cyc;
        p.oil = 96 + 5 * cyc;
        p.timing = 12 + 18 * cyc;
        p.volts = 14.1;
      case Scenario.overheating:
        p.rpm = 1800 + 30 * math.sin(s * 2);
        p.speed = 50;
        p.coolant = math.min(125.0, 95 + s * 0.25); // passes 112 at t = 68 s
        p.oil = math.min(135.0, 100 + s * 0.25);
        p.volts = 13.9;
        p.load = 45;
        p.throttle = 22;
        p.maf = 12;
      case Scenario.lowVoltage:
        p.rpm = 800 + 20 * math.sin(s * 1.3);
        p.volts = 12.4;
    }
    return p;
  }

  // PID encoding (inverse of the standard formulas)

  /// PIDs above 0x40 are only reachable when the simulator advertises the 0140 bitmap.
  static const Set<int> supportedPIDs = <int>{
    0x04, 0x05, 0x06, 0x07, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10, 0x11, 0x33, 0x5C, //
  };

  static int byte(double d) => math.max(0.0, math.min(255.0, d)).round();

  static List<int> word(double d) {
    final int v = math.max(0.0, math.min(65535.0, d)).round();
    return <int>[v >> 8, v & 0xFF];
  }

  /// Data bytes (after the `41 xx` echo) for a mode 01 PID, or null if the PID is not simulated.
  static List<int>? data(int pid, SimPhysical p) => switch (pid) {
    0x04 => <int>[byte(p.load * 255 / 100)],
    0x05 => <int>[byte(p.coolant + 40)],
    0x06 => <int>[byte(p.stft * 128 / 100 + 128)],
    0x07 => <int>[byte(p.ltft * 128 / 100 + 128)],
    0x0B => <int>[byte(p.map)],
    0x0C => word(p.rpm * 4),
    0x0D => <int>[byte(p.speed)],
    0x0E => <int>[byte((p.timing + 64) * 2)],
    0x0F => <int>[byte(p.iat + 40)],
    0x10 => word(p.maf * 100),
    0x11 => <int>[byte(p.throttle * 255 / 100)],
    0x33 => <int>[byte(p.baro)],
    0x42 => word(p.volts * 1000),
    0x5C => <int>[byte(p.oil + 40)],
    _ => null,
  };
}

abstract final class SimDTCCodec {
  static final RegExp _format = RegExp(r'^[PCBU][0-3][0-9A-F]{3}$');

  /// "P0128" -> (0x01, 0x28). Returns null for malformed text.
  static (int, int)? encode(String code) {
    final String c = code.toUpperCase();
    if (!_format.hasMatch(c)) return null;
    final int letter = 'PCBU'.indexOf(c[0]);
    final int digits = int.parse(c.substring(1), radix: 16);
    return (letter << 6 | digits >> 8, digits & 0xFF);
  }
}
