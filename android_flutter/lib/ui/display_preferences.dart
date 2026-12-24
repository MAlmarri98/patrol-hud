import 'dart:math' as math;

import '../core/interfaces.dart';
import 'kit/material.dart';

/// Display choices kept outside [AppSettings]: high contrast and dimming.
class HUDDisplayPreferences extends ChangeNotifier {
  HUDDisplayPreferences(this._storage)
      : _highContrast = _storage.read(PreferenceKeys.highContrast) == true,
        _dim = _readDim(_storage.read(PreferenceKeys.dim));

  static const double minimumDim = 0.2;

  final PreferenceStorage _storage;
  bool _highContrast;
  double _dim;

  static double _readDim(Object? raw) =>
      raw is num ? _clampDim(raw.toDouble()) : 1.0;

  static double _clampDim(double value) =>
      value.isFinite ? math.min(math.max(value, minimumDim), 1.0) : 1.0;

  bool get highContrast => _highContrast;
  set highContrast(bool value) {
    if (value == _highContrast) return;
    _highContrast = value;
    _storage.write(PreferenceKeys.highContrast, value);
    notifyListeners();
  }

  /// 0.2 (darkest) to 1.0 (no dimming).
  double get dim => _dim;
  set dim(double value) {
    final double next = _clampDim(value);
    if (next == _dim) return;
    _dim = next;
    _storage.write(PreferenceKeys.dim, next);
    notifyListeners();
  }
}

class HUDDisplayScope extends InheritedNotifier<HUDDisplayPreferences> {
  const HUDDisplayScope({
    super.key,
    required HUDDisplayPreferences preferences,
    required super.child,
  }) : super(notifier: preferences);

  static HUDDisplayPreferences of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<HUDDisplayScope>()!
      .notifier!;
}
