import 'dart:math' as math;

/// Critically damped follower for needles and arcs.
class NeedleSmoother {
  NeedleSmoother({this.timeConstant = 0.15});

  double timeConstant;

  double? get value => _value;
  double? _value;
  double _velocity = 0;
  double _linearFrom = 0;
  double? _linearTarget;
  double _linearElapsed = 0;

  static const double _linearDuration = 0.15;

  void reset() {
    _value = null;
    _velocity = 0;
    _linearTarget = null;
  }

  double? step(double? target, double dt, bool reduceMotion) {
    if (target == null || !target.isFinite) {
      reset();
      return null;
    }
    final current = _value;
    if (current == null) {
      _value = target;
      _velocity = 0;
      _linearFrom = target;
      _linearTarget = target;
      _linearElapsed = _linearDuration;
      return target;
    }
    final d = dt.isFinite ? dt.clamp(0.0, 0.25).toDouble() : 0.0;
    if (reduceMotion) {
      _velocity = 0;
      if (_linearTarget != target) {
        _linearFrom = current;
        _linearTarget = target;
        _linearElapsed = 0;
      }
      _linearElapsed = math.min(_linearElapsed + d, _linearDuration);
      final next = _linearFrom +
          (target - _linearFrom) * (_linearElapsed / _linearDuration);
      _value = next;
      return next;
    }
    _linearTarget = null;
    final omega = 2 * math.pi / math.max(timeConstant, 0.01);
    final x = current - target;
    final e = math.exp(-omega * d);
    final c = _velocity + omega * x;
    var nx = (x + c * d) * e;
    var nv = (_velocity - omega * c * d) * e;
    if (nx.abs() < 1e-4 && nv.abs() < 1e-3) {
      nx = 0;
      nv = 0;
    }
    if (x != 0 && nx != 0 && (x < 0) != (nx < 0)) {
      nx = 0;
      nv = 0;
    }
    final next = target + nx;
    _value = next;
    _velocity = nv;
    return next;
  }
}
