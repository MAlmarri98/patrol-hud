// Port of PatrolHUDTests/AppModelDemoTests.swift.

import 'package:app/app/app_model.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_services.dart';
import '../support/mock_transport_b.dart';

AppModel _makeModel(ManualTimeSource time) {
  final AppModel model = AppModel(fakeServices(time: time), settings: plainSettings);
  addTearDown(model.dispose);
  return model;
}

void main() {
  test('modelStartsIdle', () {
    expect(_makeModel(ManualTimeSource()).sessionState, const SessionIdle());
  });

  test('demoSessionReachesPollingAndStopMakesValuesStale', () async {
    final ManualTimeSource time = ManualTimeSource();
    final AppModel model = _makeModel(time);
    model.settings = model.settings.copyWith(transport: const DemoTransport(Scenario.driving));
    model.startSession();

    expect(await waitFor(() => model.sessionState is SessionPolling, time: time), isTrue);
    expect(
      await waitFor(() => model.snapshot.standard(MetricID.rpm).value != null, time: time),
      isTrue,
    );

    model.stopSession();
    expect(model.sessionState, const SessionIdle());
    expect(model.snapshot.standard(MetricID.rpm).value, isNull);
  });
}
