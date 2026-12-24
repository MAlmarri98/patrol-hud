import 'dart:async';

import '../../../app/app_scope.dart';
import '../../../core/interfaces.dart';
import '../../../core/vehicle/landscape_fit.dart';
import '../../app_tab.dart';
import '../../components/hud_controls.dart';
import '../../components/hud_list.dart';
import '../../kit/hud_fonts.dart';
import '../../kit/hud_icons.dart';
import '../../kit/hud_theme.dart';
import '../../kit/material.dart';
import '../connection_banner.dart';
import 'dashboard_menu.dart';
import 'rotate_button.dart';

/// Controls of the sideways dashboard, in the two upper corners. The tab bar is hidden, so Menu replaces it.
class LandscapeCorners extends StatelessWidget {
  const LandscapeCorners({
    super.key,
    required this.fit,
    required this.pages,
    required this.page,
    required this.isEditing,
    required this.state,
    required this.isDemo,
    required this.isActive,
    required this.isCustomising,
    required this.openTab,
    required this.onPage,
    required this.onCustomise,
    required this.onStartStop,
    required this.onTurn,
  });

  final LandscapeFit fit;
  final int pages;
  final DashboardPageID page;

  /// Page 2 is being edited: its edit bar takes the leading corner.
  final bool isEditing;
  final SessionState state;
  final bool isDemo;
  final bool isActive;
  final bool isCustomising;
  final ValueChanged<AppTab> openTab;
  final VoidCallback onPage;
  final VoidCallback onCustomise;
  final VoidCallback onStartStop;
  final VoidCallback onTurn;

  static const double _menuWidth = 84;
  static const double _capsulePadding = 24;
  static const double _markWidth = 14;
  static const double _markGap = 6;

  static TextStyle get _words => HUDFonts.text(15, FontWeight.w600);

  /// The state in the corner. A running demo says so.
  static ConnectionDesc connection(SessionState state, {required bool isDemo}) {
    final desc = ConnectionBanner.describe(state);
    return isDemo && desc.good
        ? ConnectionDesc('Demo', desc.symbol, good: true)
        : desc;
  }

  /// False = only the symbol fits; the words go to the message slot.
  static bool showsWords(ConnectionDesc desc, LandscapeFit fit) {
    final painter = TextPainter(
      text: TextSpan(text: desc.text, style: _words),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final width = painter.width.ceilToDouble();
    painter.dispose();
    return width + _capsulePadding + _markWidth + _markGap <=
        fit.corner - LandscapeFit.gap - _menuWidth;
  }

  String get _customiseTitle => page == DashboardPageID.extra
      ? 'Edit My page'
      : 'Customise gauges';

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(
          top: fit.topMargin,
          left: fit.leadingMargin,
          right: fit.trailingMargin,
        ),
        child: SizedBox(
          height: LandscapeFit.cornerHeight,
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: fit.corner,
                  child: isEditing ? null : _leading(context),
                ),
                const Spacer(),
                SizedBox(width: fit.corner, child: _trailing(context)),
              ],
            ),
          ),
        ),
      );

  Widget _leading(BuildContext context) => Row(
        children: [
          _menu(context),
          const SizedBox(width: LandscapeFit.gap),
          Flexible(child: _connection(context)),
        ],
      );

  Widget _menu(BuildContext context) {
    final p = HUDThemeScope.of(context);
    return Builder(
      builder: (context) => CornerButton(
        label: 'Menu',
        hint: 'Trips, faults, diagnostics, settings and gauges',
        width: _menuWidth,
        onTap: () => _openMenu(context),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            HUDIcon(HUDIcons.listBullet, size: 16, color: p.textPrimary),
            const SizedBox(width: 6),
            Text('Menu', style: _words.copyWith(color: p.textPrimary)),
          ],
        ),
      ),
    );
  }

  void _openMenu(BuildContext context) {
    final orientation = AppScope.read(context).orientation;
    unawaited(showDashboardMenu(
      context,
      sections: [
        [
          DashboardMenuItem('Trips',
              symbol: HUDIcons.roadLanes, onSelected: () => openTab(AppTab.trips)),
          DashboardMenuItem('Faults',
              symbol: HUDIcons.warning, onSelected: () => openTab(AppTab.faults)),
          DashboardMenuItem('Diagnostics',
              symbol: HUDIcons.waveform,
              onSelected: () => openTab(AppTab.diagnostics)),
          DashboardMenuItem('Settings',
              symbol: HUDIcons.gearshape,
              onSelected: () => openTab(AppTab.settings)),
        ],
        [
          DashboardMenuItem(_customiseTitle,
              symbol: HUDIcons.sliders, onSelected: onCustomise),
        ],
        [
          DashboardMenuItem('Turn upright', symbol: HUDIcons.phone,
              onSelected: () {
            onTurn();
            orientation.choose(DashboardOrientationMode.upright);
          }),
          DashboardMenuItem('Turn the other way round',
              symbol: HUDIcons.rotateRight,
              hint: 'Use if the screen is upside down',
              onSelected: orientation.turnRound),
        ],
      ],
    ));
  }

  Widget _connection(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final desc = connection(state, isDemo: isDemo);
    final isDemoLive = isDemo && desc.good;
    return Semantics(
      container: true,
      label: isDemoLive ? 'Demo mode, simulated data' : desc.text,
      child: ExcludeSemantics(
        child: hudGlassControl(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 36),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox.square(
                    dimension: _markWidth,
                    child: FittedBox(child: ConnectionMark(desc)),
                  ),
                  if (showsWords(desc, fit)) ...[
                    const SizedBox(width: _markGap),
                    Flexible(
                      child: Text(
                        desc.text,
                        maxLines: 1,
                        overflow: TextOverflow.fade,
                        softWrap: false,
                        style: _words.copyWith(
                            color: isDemoLive ? p.reference : desc.tint(p)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _trailing(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final corner = fit.trailingCorner(pages: pages);
    final number = page == DashboardPageID.extra ? 2 : 1;
    final tint = isActive ? p.textPrimary : p.accent;
    const space = SizedBox(width: LandscapeFit.gap);
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        if (pages > 1) ...[
          CornerButton(
            label: 'Dashboard page, $number of 2',
            hint: 'Switches page',
            onTap: onPage,
            child: Text('$number/2',
                style: _words.copyWith(
                    color: p.textPrimary, fontFeatures: HUDFonts.tabular)),
          ),
          space,
        ],
        if (corner.showsCustomise) ...[
          CornerButton(
            label: _customiseTitle,
            onTap: onCustomise,
            child: HUDIcon(HUDIcons.sliders,
                size: 18, color: isCustomising ? p.accent : p.textSecondary),
          ),
          space,
        ],
        RotateButton(landscape: true, onTurn: onTurn),
        space,
        CornerButton(
          label: isActive ? 'Stop' : 'Start',
          width: corner.stopHasText ? 88 : 44,
          onTap: onStartStop,
          child: corner.stopHasText
              ? Text(isActive ? 'Stop' : 'Start',
                  style: _words.copyWith(color: tint))
              : HUDIcon(isActive ? HUDIcons.stopFill : HUDIcons.playFill,
                  size: 18, color: tint),
        ),
      ],
    );
  }
}

/// Raised 44 pt button of the sideways dashboard.
class CornerButton extends StatelessWidget {
  const CornerButton({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
    this.hint,
    this.width = LandscapeFit.cornerHeight,
  });

  final String label;
  final String? hint;
  final double width;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        button: true,
        label: label,
        hint: hint,
        onTap: onTap,
        excludeSemantics: true,
        child: HUDButton(
          kind: HUDButtonKind.plain,
          onPressed: onTap,
          child: hudGlassControl(
            child: SizedBox(
              width: width,
              height: LandscapeFit.cornerHeight,
              child: Center(child: child),
            ),
          ),
        ),
      );
}
