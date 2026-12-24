// dashboard_orientation_test.dart. Port of DashboardOrientationTests.swift.

import 'package:app/core/interfaces.dart';
import 'package:app/core/vehicle/dashboard_orientation.dart';
import 'package:flutter_test/flutter_test.dart';

const Set<ScreenOrientation> _both = <ScreenOrientation>{
  ScreenOrientation.landscapeLeft,
  ScreenOrientation.landscapeRight,
};
const Set<ScreenOrientation> _all = <ScreenOrientation>{ScreenOrientation.portrait, ..._both};
const Set<ScreenOrientation> _portrait = <ScreenOrientation>{ScreenOrientation.portrait};
const List<bool> _flags = <bool>[false, true];

ScreenOrientation _landscape(ScreenSide side) =>
    side == ScreenSide.left ? ScreenOrientation.landscapeLeft : ScreenOrientation.landscapeRight;

OrientationPlan _plan(
  DashboardOrientation s, {
  bool active = true,
  required ScreenOrientation actual,
  bool device = false,
  bool releasing = false,
}) =>
    OrientationPlan.make(
      s,
      dashboardActive: active,
      actual: actual,
      deviceIsSideways: device,
      releasing: releasing,
    );

const DashboardOrientation _automatic = DashboardOrientation(mode: DashboardOrientationMode.automatic);

List<DashboardOrientation> _settings() => <DashboardOrientation>[
      for (final DashboardOrientationMode mode in DashboardOrientationMode.values)
        for (final ScreenSide side in ScreenSide.values)
          for (final bool fixed in _flags) DashboardOrientation(mode: mode, side: side, sideFixed: fixed),
    ];

void main() {
  test('automatic without releasing never requests', () {
    for (final ScreenOrientation actual in _all) {
      for (final bool device in _flags) {
        expect(_plan(_automatic, actual: actual, device: device), const OrientationPlan(allowed: _all));
      }
    }
  });

  test('not active behaves as automatic', () {
    for (final DashboardOrientation s in _settings()) {
      for (final ScreenOrientation actual in _all) {
        for (final bool device in _flags) {
          for (final bool releasing in _flags) {
            final OrientationPlan p =
                _plan(s, active: false, actual: actual, device: device, releasing: releasing);
            expect(p.allowed, _all);
            expect(p, _plan(_automatic, actual: actual, device: device, releasing: releasing));
          }
        }
      }
    }
  });

  test('releasing follows the phone', () {
    for (final bool active in _flags) {
      final DashboardOrientation s = DashboardOrientation(
        mode: active ? DashboardOrientationMode.automatic : DashboardOrientationMode.sideways,
      );
      Set<ScreenOrientation>? request(ScreenOrientation actual, {bool device = false}) =>
          _plan(s, active: active, actual: actual, device: device, releasing: true).request;
      for (final ScreenSide side in ScreenSide.values) {
        expect(request(_landscape(side)), _portrait);
        expect(request(_landscape(side), device: true), isNull);
      }
      expect(request(ScreenOrientation.portrait, device: true), _both);
      expect(request(ScreenOrientation.portrait), isNull);
    }
  });

  test('upright', () {
    const DashboardOrientation s = DashboardOrientation(mode: DashboardOrientationMode.upright);
    for (final bool device in _flags) {
      expect(
        _plan(s, actual: ScreenOrientation.portrait, device: device),
        const OrientationPlan(allowed: _portrait),
      );
      for (final ScreenSide side in ScreenSide.values) {
        expect(
          _plan(s, actual: _landscape(side), device: device),
          const OrientationPlan(allowed: _portrait, request: _portrait),
        );
      }
    }
  });

  test('sideways, not fixed', () {
    for (final ScreenSide side in ScreenSide.values) {
      final DashboardOrientation s = DashboardOrientation(mode: DashboardOrientationMode.sideways, side: side);
      expect(
        _plan(s, actual: ScreenOrientation.portrait),
        OrientationPlan(allowed: _both, request: <ScreenOrientation>{_landscape(side)}),
      );
      expect(
        _plan(s, actual: ScreenOrientation.portrait, device: true),
        const OrientationPlan(allowed: _both, request: _both),
      );
      for (final ScreenSide shown in ScreenSide.values) {
        for (final bool device in _flags) {
          expect(_plan(s, actual: _landscape(shown), device: device), const OrientationPlan(allowed: _both));
        }
      }
    }
  });

  test('sideways, fixed', () {
    for (final ScreenSide side in ScreenSide.values) {
      final DashboardOrientation s =
          DashboardOrientation(mode: DashboardOrientationMode.sideways, side: side, sideFixed: true);
      final Set<ScreenOrientation> only = <ScreenOrientation>{_landscape(side)};
      final OrientationPlan asks = OrientationPlan(allowed: only, request: only);
      for (final bool device in _flags) {
        expect(_plan(s, actual: ScreenOrientation.portrait, device: device), asks);
        expect(_plan(s, actual: _landscape(side.opposite), device: device), asks);
        expect(_plan(s, actual: _landscape(side), device: device), OrientationPlan(allowed: only));
      }
    }
  });

  test('a request is always allowed', () {
    for (final DashboardOrientation s in _settings()) {
      for (final bool active in _flags) {
        for (final ScreenOrientation actual in _all) {
          for (final bool device in _flags) {
            for (final bool releasing in _flags) {
              final OrientationPlan p =
                  _plan(s, active: active, actual: actual, device: device, releasing: releasing);
              expect(p.allowed, isNotEmpty);
              final Set<ScreenOrientation>? request = p.request;
              if (request != null) {
                expect(request, isNotEmpty);
                expect(p.allowed.containsAll(request), isTrue);
              }
            }
          }
        }
      }
    }
  });

  test('choosing keeps the side and clears fixed', () {
    const DashboardOrientation s = DashboardOrientation(
      mode: DashboardOrientationMode.sideways,
      side: ScreenSide.left,
      sideFixed: true,
    );
    for (final DashboardOrientationMode mode in DashboardOrientationMode.values) {
      expect(s.choosing(mode), DashboardOrientation(mode: mode, side: ScreenSide.left));
    }
  });

  test('turned round', () {
    DashboardOrientation fixed(ScreenSide side) =>
        DashboardOrientation(mode: DashboardOrientationMode.sideways, side: side, sideFixed: true);
    for (final ScreenSide side in ScreenSide.values) {
      final DashboardOrientation s =
          DashboardOrientation(mode: DashboardOrientationMode.automatic, side: side);
      expect(s.turnedRound(from: null), fixed(side.opposite));
      expect(s.turnedRound(from: ScreenOrientation.portrait), fixed(side.opposite));
      for (final ScreenSide shown in ScreenSide.values) {
        final DashboardOrientation once = s.turnedRound(from: _landscape(shown));
        expect(once, fixed(shown.opposite));
        expect(once.turnedRound(from: _landscape(once.side)).side, shown);
      }
    }
  });
}
