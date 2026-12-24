// dashboard_orientation.dart. Port of DashboardOrientation.swift: the pure rules that turn the user's screen
// direction into the allowed directions and a request. The JSON codec is in app_settings.dart.

import 'package:app/core/interfaces.dart';

extension ScreenSideOpposite on ScreenSide {
  ScreenSide get opposite => this == ScreenSide.left ? ScreenSide.right : ScreenSide.left;
}

extension DashboardOrientationChoice on DashboardOrientation {
  /// Keeps the side, but allows both landscapes again.
  DashboardOrientation choosing(DashboardOrientationMode mode) => DashboardOrientation(mode: mode, side: side);

  /// Sideways, fixed to the side opposite the one on screen (or opposite [side] when upright or unknown).
  DashboardOrientation turnedRound({required ScreenOrientation? from}) => DashboardOrientation(
        mode: DashboardOrientationMode.sideways,
        side: (from?.side ?? side).opposite,
        sideFixed: true,
      );
}

class OrientationPlan extends Value {
  const OrientationPlan({required this.allowed, this.request});

  final Set<ScreenOrientation> allowed;

  /// Null = ask the system for nothing.
  final Set<ScreenOrientation>? request;

  static ScreenOrientation _landscape(ScreenSide side) => switch (side) {
        ScreenSide.left => ScreenOrientation.landscapeLeft,
        ScreenSide.right => ScreenOrientation.landscapeRight,
      };

  /// [releasing]: narrower directions were applied and the screen has not yet been handed back to the phone.
  static OrientationPlan make(
    DashboardOrientation setting, {
    required bool dashboardActive,
    required ScreenOrientation actual,
    required bool deviceIsSideways,
    required bool releasing,
  }) {
    final Set<ScreenOrientation> upright = <ScreenOrientation>{ScreenOrientation.portrait};
    final Set<ScreenOrientation> sideways = <ScreenOrientation>{
      ScreenOrientation.landscapeLeft,
      ScreenOrientation.landscapeRight,
    };
    switch (dashboardActive ? setting.mode : DashboardOrientationMode.automatic) {
      case DashboardOrientationMode.automatic:
        final bool ask = releasing && actual.isLandscape != deviceIsSideways;
        return OrientationPlan(
          allowed: <ScreenOrientation>{...sideways, ...upright},
          request: ask ? (deviceIsSideways ? sideways : upright) : null,
        );
      case DashboardOrientationMode.upright:
        return OrientationPlan(allowed: upright, request: actual.isLandscape ? upright : null);
      case DashboardOrientationMode.sideways:
        final Set<ScreenOrientation> preferred = <ScreenOrientation>{_landscape(setting.side)};
        if (setting.sideFixed) {
          return OrientationPlan(allowed: preferred, request: preferred.contains(actual) ? null : preferred);
        }
        if (actual.isLandscape) return OrientationPlan(allowed: sideways);
        return OrientationPlan(allowed: sideways, request: deviceIsSideways ? sideways : preferred);
    }
  }

  @override
  List<Object?> get props => <Object?>[allowed, request];
}
