// location_source.dart. The one GPS stream. Milestone 1: no GPS and no permission question.

import '../../core/interfaces.dart';

class InactiveLocationSource implements LocationSource {
  const InactiveLocationSource();

  @override
  Future<LocationPermission> permission() async => LocationPermission.notAsked;

  @override
  Future<LocationPermission> request() async => LocationPermission.notAsked;

  @override
  Stream<PhoneLocation> get fixes => const Stream<PhoneLocation>.empty();
}
