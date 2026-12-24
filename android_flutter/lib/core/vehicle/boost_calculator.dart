// Port of BoostCalculator.swift.
import '../interfaces.dart';

abstract final class BoostCalculator {
  static const double baselineBaroKPa = 101.3;

  /// Boost in bar relative to the outside air pressure.
  static double? boostBar({
    required double mapKPa,
    required double? baroKPa,
  }) {
    if (!mapKPa.isFinite) return null;
    final double baro = (baroKPa != null && baroKPa.isFinite && baroKPa > 0)
        ? baroKPa
        : baselineBaroKPa;
    return (mapKPa - baro) / 100;
  }

  static bool isEstimated({required Reading baro}) => baro.date == null;

  static String label({required Reading baro}) =>
      isEstimated(baro: baro) ? 'Boost (est.)' : 'Boost';
}
