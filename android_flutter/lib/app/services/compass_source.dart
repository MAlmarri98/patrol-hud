// compass_source.dart. True heading. Milestone 1: no compass.

import '../../core/interfaces.dart';

class InactiveCompassSource implements CompassSource {
  const InactiveCompassSource();

  @override
  Stream<PhoneCompass> get headings => const Stream<PhoneCompass>.empty();

  @override
  void updateLocation(PhoneLocation location) {}
}
