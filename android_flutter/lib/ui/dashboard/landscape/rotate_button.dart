import 'dart:async';

import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';

import '../../../app/app_scope.dart';
import '../../../core/interfaces.dart';
import '../../components/hud_controls.dart';
import '../../kit/hud_icons.dart';
import '../../kit/hud_theme.dart';
import '../../kit/material.dart';
import '../hold_button.dart';
import 'dashboard_menu.dart';

/// Turns the dashboard. Held, it offers the direction setting.
class RotateButton extends StatelessWidget {
  const RotateButton({
    super.key,
    required this.landscape,
    required this.onTurn,
  });

  final bool landscape;

  /// Runs before the screen turns.
  final VoidCallback onTurn;

  static String _name(DashboardOrientationMode mode) => switch (mode) {
        DashboardOrientationMode.automatic => 'Automatic',
        DashboardOrientationMode.upright => 'Upright',
        DashboardOrientationMode.sideways => 'Sideways',
      };

  void _choose(AppController app, DashboardOrientationMode mode) {
    onTurn();
    app.orientation.choose(mode);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = HUDThemeScope.of(context);
    final mode = app.settings.dashboardOrientation.mode;
    final isFixed = mode != DashboardOrientationMode.automatic;
    void turn() => _choose(
        app,
        landscape
            ? DashboardOrientationMode.upright
            : DashboardOrientationMode.sideways);

    final face = SizedBox.square(
      dimension: HUDTheme.minTouch,
      child: Stack(
        alignment: Alignment.center,
        children: [
          HUDIcon(landscape ? HUDIcons.phone : HUDIcons.phoneLandscape,
              size: 18, color: p.textSecondary),
          if (isFixed)
            Positioned(
              right: 8,
              bottom: 8,
              child: HUDIcon(HUDIcons.lockFill, size: 9, color: p.accent),
            ),
        ],
      ),
    );
    return Semantics(
      container: true,
      button: true,
      label: landscape ? 'Turn screen upright' : 'Turn screen sideways',
      value: isFixed ? '${_name(mode)}, fixed' : 'Direction: Automatic',
      onTap: turn,
      customSemanticsActions: {
        for (final m in DashboardOrientationMode.values)
          CustomSemanticsAction(label: _name(m)): () => _choose(app, m),
      },
      child: HoldButton(
        onTap: turn,
        onHold: () {
          unawaited(HapticFeedback.mediumImpact());
          unawaited(showDashboardMenu(
            context,
            title: 'Direction',
            sections: [
              [
                for (final m in DashboardOrientationMode.values)
                  DashboardMenuItem(
                    _name(m),
                    isSelected: m == mode,
                    onSelected: () => _choose(app, m),
                  ),
              ],
            ],
          ));
        },
        child: landscape ? hudGlassControl(child: face) : face,
      ),
    );
  }
}
