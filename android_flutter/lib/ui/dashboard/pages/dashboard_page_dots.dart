import '../../../core/interfaces.dart';
import '../../kit/hud_theme.dart';
import '../../kit/material.dart';

/// Two dots in the gap under the status row (DESIGN 14.1). Display only; swipe
/// to change page.
class DashboardPageDots extends StatelessWidget {
  const DashboardPageDots(
      {super.key, required this.page, required this.onPageChanged});

  final DashboardPageID page;
  final ValueChanged<DashboardPageID> onPageChanged;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final isMain = page == DashboardPageID.main;
    Widget dot(DashboardPageID id) => AnimatedContainer(
          duration: HUDTheme.reduceMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          curve: Curves.easeInOut,
          width: page == id ? 16 : 6,
          height: 6,
          decoration: BoxDecoration(
            color: page == id ? p.accent : p.stale,
            borderRadius: BorderRadius.circular(3),
          ),
        );
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: 'Dashboard page',
      value: isMain ? '1 of 2' : '2 of 2',
      increasedValue: isMain ? '2 of 2' : null,
      decreasedValue: isMain ? null : '1 of 2',
      onIncrease: isMain ? () => onPageChanged(DashboardPageID.extra) : null,
      onDecrease: isMain ? null : () => onPageChanged(DashboardPageID.main),
      child: IgnorePointer(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [dot(DashboardPageID.main), dot(DashboardPageID.extra)],
        ),
      ),
    );
  }
}
