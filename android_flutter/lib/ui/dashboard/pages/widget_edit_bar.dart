import 'dart:async';
import 'dart:math' as math;

import '../../../core/interfaces.dart';
import '../../components/hud_controls.dart';
import '../../components/hud_list.dart';
import '../../kit/hud_fonts.dart';
import '../../kit/hud_icons.dart';
import '../../kit/hud_theme.dart';
import '../../kit/material.dart';
import '../landscape/dashboard_menu.dart';

/// Pinned bar of the page editor (DESIGN 14.7).
class WidgetEditBar extends StatelessWidget {
  const WidgetEditBar({
    super.key,
    required this.count,
    required this.roundSeconds,
    required this.onAdd,
    required this.onDone,
    required this.onStarterSet,
    required this.onMainPage,
    required this.onOffRoad,
    required this.onRemovePage,
    this.compact = false,
  });

  final int count;

  /// Seconds for one full update of all widgets; null = fast enough to say nothing.
  final double? roundSeconds;
  final VoidCallback onAdd;
  final VoidCallback onDone;
  final VoidCallback onStarterSet;
  final VoidCallback onMainPage;
  final VoidCallback onOffRoad;
  final VoidCallback onRemovePage;

  /// Sideways: only the buttons, without notes and without the pinned background.
  final bool compact;

  bool get _isFull => count >= DashboardPage.maxWidgets;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    if (compact) {
      return hudTextCap(
        maxScale: 1.24,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            _doneButton(),
            Flexible(child: _addButton(fillsWidth: false)),
            _optionsMenu(p),
          ],
        ),
      );
    }
    final seconds = roundSeconds;
    return hudPinnedBar(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          if (seconds != null && seconds.isFinite)
            HUDNote(
                'Many widgets: values update about every '
                '${math.max(seconds.round(), 1)} s.',
                symbol: HUDIcons.clock,
                tint: p.reference),
          if (_isFull)
            Text(
                '$count of ${DashboardPage.maxWidgets}. '
                'Remove one to add another.',
                style: HUDFonts.footnote.copyWith(color: p.textSecondary)),
          Row(
            spacing: 8,
            children: [
              Expanded(child: _addButton(fillsWidth: true)),
              _doneButton(),
              _optionsMenu(p),
            ],
          ),
        ],
      ),
    );
  }

  Widget _addButton({required bool fillsWidth}) => HUDPrimaryButton(
        onPressed: _isFull ? null : onAdd,
        fillsWidth: fillsWidth,
        child: const Text('Add widget',
            maxLines: 1, overflow: TextOverflow.ellipsis),
      );

  Widget _doneButton() => HUDSecondaryButton(
      onPressed: onDone,
      fillsWidth: false,
      child: const Text('Done', maxLines: 1));

  Widget _optionsMenu(HUDPalette p) => Builder(
        builder: (context) => Semantics(
          button: true,
          label: 'Page options',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => unawaited(showDashboardMenu(context, sections: [
              [
                DashboardMenuItem('Use starter set',
                    symbol: HUDIcons.grid, onSelected: onStarterSet),
                DashboardMenuItem('Go to main page',
                    symbol: HUDIcons.speedometer, onSelected: onMainPage),
                DashboardMenuItem('Off-road',
                    symbol: HUDIcons.mountain, onSelected: onOffRoad),
                DashboardMenuItem('Remove page',
                    symbol: HUDIcons.trash,
                    isDestructive: true,
                    onSelected: onRemovePage),
              ],
            ])),
            child: SizedBox.square(
              dimension: HUDTheme.minTouch,
              child: Center(
                  child: HUDIcon(HUDIcons.ellipsisCircle,
                      size: 20, color: p.accent)),
            ),
          ),
        ),
      );
}

/// Undo bar after a removal.
class WidgetUndoBar extends StatelessWidget {
  const WidgetUndoBar({super.key, required this.text, required this.onUndo});

  final String text;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    return hudTextCap(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            HUDTheme.marginPortrait, 0, HUDTheme.marginPortrait, 8),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: p.surfaceHi,
            borderRadius: BorderRadius.circular(HUDTheme.innerRadius),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Text(text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style:
                          HUDFonts.subheadline.copyWith(color: p.textPrimary)),
                ),
                Semantics(
                  button: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onUndo,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                          minWidth: HUDTheme.minTouch,
                          minHeight: HUDTheme.minTouch),
                      child: Center(
                        widthFactor: 1,
                        heightFactor: 1,
                        child: Text('Undo',
                            style: HUDFonts.subheadline.copyWith(
                                color: p.accent, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
