// `orientation_controller_test.dart`. OrientationController with a fake screen and a manual clock.
import 'package:app/app/services/orientation_controller.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_services.dart';

void main() {
  late ManualTimeSource time;
  late FakeScreenRotation rotation;
  late DashboardOrientation saved;

  setUp(() {
    time = ManualTimeSource();
    rotation = FakeScreenRotation();
    saved = const DashboardOrientation();
  });

  OrientationController make({bool sideways = true}) {
    final OrientationController c = OrientationController(
      rotation: rotation,
      time: time,
      read: () => saved,
      write: (DashboardOrientation value) => saved = value,
      sidewaysEnabled: sideways,
    );
    addTearDown(c.dispose);
    return c;
  }

  test('without the sideways Dashboard a choice is only saved', () async {
    final OrientationController c = make(sideways: false)
      ..setDashboardActive(true)
      ..choose(DashboardOrientationMode.sideways);
    await time.advance(by: const Duration(seconds: 2));
    expect(saved.mode, DashboardOrientationMode.sideways);
    expect(rotation.allowed, isEmpty);
    expect(c.notice, isNull);
  });

  test('sideways offers to turn round, then the offer expires', () async {
    final OrientationController c = make()..choose(DashboardOrientationMode.sideways);
    await time.settle();
    expect(rotation.allowed.last, <ScreenOrientation>{ScreenOrientation.landscapeRight});
    rotation.turn(ScreenOrientation.landscapeRight);
    await time.settle();
    expect(
      rotation.allowed.last,
      <ScreenOrientation>{ScreenOrientation.landscapeLeft, ScreenOrientation.landscapeRight},
    );
    expect(c.notice, OrientationNotice.offerTurnRound);
    await time.advance(by: const Duration(seconds: 7));
    expect(c.notice, isNull);
  });

  test('turning round fixes the other side', () async {
    rotation.actual = ScreenOrientation.landscapeRight;
    saved = const DashboardOrientation(mode: DashboardOrientationMode.sideways);
    make().turnRound();
    await time.settle();
    expect(
      saved,
      const DashboardOrientation(
        mode: DashboardOrientationMode.sideways,
        side: ScreenSide.left,
        sideFixed: true,
      ),
    );
    expect(rotation.allowed.last, <ScreenOrientation>{ScreenOrientation.landscapeLeft});
  });

  test('a refused choice puts the last working setting back', () async {
    final OrientationController c = make()..choose(DashboardOrientationMode.sideways);
    await time.advance(by: const Duration(milliseconds: 1100));
    expect(saved, const DashboardOrientation());
    expect(c.notice, OrientationNotice.refused);
    expect(rotation.allowed.last, contains(ScreenOrientation.portrait));
    await time.advance(by: const Duration(seconds: 5));
    expect(c.notice, isNull);
  });

  test('leaving the Dashboard hides the notice and frees the screen', () async {
    final OrientationController c = make()..choose(DashboardOrientationMode.sideways);
    rotation.turn(ScreenOrientation.landscapeRight);
    await time.settle();
    expect(c.notice, OrientationNotice.offerTurnRound);
    c.setDashboardActive(false);
    expect(c.notice, isNull);
    rotation.turn(ScreenOrientation.portrait);
    await time.settle();
    expect(rotation.allowed.last, <ScreenOrientation>{
      ScreenOrientation.portrait,
      ScreenOrientation.landscapeLeft,
      ScreenOrientation.landscapeRight,
    });
    expect(saved.mode, DashboardOrientationMode.sideways);
  });
}
