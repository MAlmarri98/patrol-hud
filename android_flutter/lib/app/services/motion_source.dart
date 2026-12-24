// motion_source.dart. Gravity from the accelerometer. Milestone 1: no sensor.

import '../../core/interfaces.dart';

class InactiveMotionSource implements MotionSource {
  const InactiveMotionSource();

  @override
  Future<bool> isAvailable() async => false;

  @override
  Stream<Vector3> get gravity => const Stream<Vector3>.empty();
}
