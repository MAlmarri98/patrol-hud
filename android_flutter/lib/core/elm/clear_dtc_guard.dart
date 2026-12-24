// clear_dtc_guard.dart. Clearing codes only with the engine proven off and the user's confirmation
// (Swift: ELM327/ClearDTCGuard.swift).

import '../interfaces.dart';
import '../pid/core_types.dart';

abstract final class ClearDTCGuard {
  /// Seconds.
  static const double maxSampleAge = 2;
  static const double engineOffBelowRPM = 100;

  /// null = allowed. The engine state is checked before the confirmation.
  static ClearDTCError? check({
    required Sample? lastRPM,
    required bool confirmed,
    required DateTime now,
  }) {
    if (lastRPM == null ||
        lastRPM.key != const StandardMetric(MetricID.rpm) ||
        !(now.timeIntervalSince(lastRPM.date) < maxSampleAge)) {
      return const ClearDTCError(ClearDTCErrorKind.engineStateUnknown);
    }
    if (!(lastRPM.value < engineOffBelowRPM)) {
      return const ClearDTCError(ClearDTCErrorKind.engineRunning);
    }
    if (!confirmed) return const ClearDTCError(ClearDTCErrorKind.notConfirmed);
    return null;
  }
}
