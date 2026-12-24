import '../../kit/hud_fonts.dart';
import '../../kit/hud_icons.dart';
import '../../kit/hud_theme.dart';
import '../../kit/material.dart';

/// One line of a [showDashboardMenu].
class DashboardMenuItem {
  const DashboardMenuItem(
    this.title, {
    required this.onSelected,
    this.symbol,
    this.isSelected = false,
    this.isDestructive = false,
    this.hint,
  });

  final String title;
  final VoidCallback onSelected;
  final HUDIcons? symbol;
  final bool isSelected;
  final bool isDestructive;

  /// Spoken by the screen reader after the title.
  final String? hint;
}

/// Opens a menu under the widget of [context]. The sections are parted by lines.
Future<void> showDashboardMenu(
  BuildContext context, {
  required List<List<DashboardMenuItem>> sections,
  String? title,
}) async {
  final button = context.findRenderObject();
  final overlay = Navigator.of(context).overlay?.context.findRenderObject();
  if (button is! RenderBox || overlay is! RenderBox) return;
  final p = HUDThemeScope.of(context);
  final topLeft = button.localToGlobal(Offset.zero, ancestor: overlay);
  final rect = topLeft & button.size;
  final position = RelativeRect.fromLTRB(
    rect.left,
    rect.bottom + 4,
    overlay.size.width - rect.right,
    overlay.size.height - rect.bottom,
  );
  final entries = <PopupMenuEntry<DashboardMenuItem>>[
    if (title != null)
      PopupMenuItem<DashboardMenuItem>(
        enabled: false,
        height: 32,
        child: Text(title,
            style: HUDFonts.footnote.copyWith(color: p.textSecondary)),
      ),
  ];
  for (final (index, section) in sections.indexed) {
    if (index > 0) entries.add(const PopupMenuDivider(height: 8));
    for (final item in section) {
      final color = item.isDestructive ? p.crit : p.textPrimary;
      final symbol = item.isSelected ? HUDIcons.checkmark : item.symbol;
      entries.add(PopupMenuItem<DashboardMenuItem>(
        value: item,
        height: 44,
        child: Semantics(
          selected: item.isSelected,
          hint: item.hint,
          child: Row(
            children: [
              SizedBox(
                width: 32,
                child: symbol == null
                    ? null
                    : Align(
                        alignment: Alignment.centerLeft,
                        child: HUDIcon(symbol,
                            size: 18,
                            color: item.isSelected ? p.accent : color),
                      ),
              ),
              Flexible(
                child: Text(item.title,
                    style: HUDFonts.bodyText.copyWith(color: color)),
              ),
            ],
          ),
        ),
      ));
    }
  }
  final chosen = await showMenu<DashboardMenuItem>(
    context: context,
    position: position,
    items: entries,
    color: p.surfaceHi,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: p.hairline),
    ),
  );
  chosen?.onSelected();
}
