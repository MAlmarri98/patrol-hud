// Port of EngineProfile.swift. EngineProfile and RPMBand live in
// interfaces.dart.
import '../interfaces.dart';

abstract final class EngineProfiles {
  static const EngineProfile petrol48 = EngineProfile(
    name: 'Petrol 4.8 (approx.)',
    gaugeMaxRPM: 7000,
    redlineRPM: 6000,
    idleMaxRPM: 1000,
    highMinRPM: 4000,
  );
  static const EngineProfile petrol45 = EngineProfile(
    name: 'Petrol 4.5 (approx.)',
    gaugeMaxRPM: 6500,
    redlineRPM: 5500,
    idleMaxRPM: 1000,
    highMinRPM: 3800,
  );
  static const EngineProfile diesel30 = EngineProfile(
    name: 'Diesel 3.0 (approx.)',
    gaugeMaxRPM: 5000,
    redlineRPM: 4200,
    idleMaxRPM: 900,
    highMinRPM: 3000,
  );
  static const List<EngineProfile> presets = <EngineProfile>[
    petrol48,
    petrol45,
    diesel30,
  ];
}

abstract final class RPMBands {
  static RPMBand? classify(double? rpm, EngineProfile profile) {
    if (rpm == null || !rpm.isFinite || rpm < 0) return null;
    if (rpm <= profile.idleMaxRPM) return RPMBand.idle;
    if (rpm >= profile.highMinRPM) return RPMBand.high;
    return RPMBand.cruise;
  }
}
