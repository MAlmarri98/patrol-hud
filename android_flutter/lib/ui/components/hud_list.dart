import '../kit/hud_components.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';

/// True from the first accessibility text size on.
bool isAccessibilitySize(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(100) / 100 >= 1.64;

/// Limits text growth for [child] to [maxScale].
Widget hudTextCap({required Widget child, double maxScale = 1.64}) =>
    MediaQuery.withClampedTextScaling(maxScaleFactor: maxScale, child: child);

/// Page with grouped cards on the app background.
Widget hudList({required List<Widget> children, ScrollController? controller}) =>
    _HUDList(controller: controller, children: children);

class _HUDList extends StatelessWidget {
  const _HUDList({required this.children, this.controller});

  final List<Widget> children;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    return ColoredBox(
      color: p.bg,
      child: DefaultTextStyle.merge(
        style: HUDFonts.bodyText.copyWith(color: p.textPrimary),
        child: ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: children,
        ),
      ),
    );
  }
}

/// One group of rows with its header and footer.
class HUDListSection extends StatelessWidget {
  const HUDListSection(
      {super.key, this.header, this.footer, required this.children});

  final Widget? header;
  final Widget? footer;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final h = header;
    final f = footer;
    return Padding(
      padding: const EdgeInsets.only(bottom: HUDTheme.sectionGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (h != null)
            Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: h),
          if (children.isNotEmpty)
            Material(
              color: p.surface,
              borderRadius: BorderRadius.circular(26),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    if (i > 0)
                      Container(
                        height: 0.5,
                        margin: const EdgeInsets.symmetric(horizontal: 16),
                        color: p.hairline,
                      ),
                    children[i],
                  ],
                ],
              ),
            ),
          if (f != null)
            Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0), child: f),
        ],
      ),
    );
  }
}

/// Row in a group; it reacts to touch when [onTap] is set.
Widget hudRow({required Widget child, VoidCallback? onTap}) =>
    _HUDRow(onTap: onTap, child: child);

class _HUDRow extends StatelessWidget {
  const _HUDRow({required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final Widget row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          heightFactor: 1,
          child: child,
        ),
      ),
    );
    final tap = onTap;
    if (tap == null) return row;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: tap,
        splashFactory: NoSplash.splashFactory,
        highlightColor: p.surfaceHi,
        child: row,
      ),
    );
  }
}

class HUDListHeader extends StatelessWidget {
  const HUDListHeader(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => HUDSectionHeader(title);
}

class HUDListFooter extends StatelessWidget {
  const HUDListFooter(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(text,
      style: HUDFonts.footnote
          .copyWith(color: HUDThemeScope.of(context).textSecondary));
}

class HUDRowLabel extends StatelessWidget {
  const HUDRowLabel(this.title, this.symbol, {super.key});

  final String title;
  final HUDIcons symbol;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    return Row(children: [
      SizedBox(
          width: 28,
          child: Center(
              child: HUDIcon(symbol, size: 20, color: p.textSecondary))),
      const SizedBox(width: 12),
      Expanded(
          child: Text(title,
              style: HUDFonts.bodyText.copyWith(color: p.textPrimary))),
    ]);
  }
}

/// A row that becomes a column at accessibility text sizes.
class HUDAdaptiveStack extends StatelessWidget {
  const HUDAdaptiveStack(
      {super.key, this.spacing = HUDTheme.gap, required this.children});

  final double spacing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => isAccessibilitySize(context)
      ? Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: spacing,
          children: children,
        )
      : Row(spacing: spacing, children: children);
}

class HUDValueRow extends StatelessWidget {
  const HUDValueRow(this.title, this.value,
      {super.key, this.isMono = false, this.symbol, this.tint});

  final String title;
  final String value;
  final bool isMono;
  final HUDIcons? symbol;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final stacked = isAccessibilitySize(context);
    final s = symbol;
    final Widget name = Text(title,
        style: HUDFonts.bodyText.copyWith(color: p.textPrimary));
    final Widget shown = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (s != null) ...[
          HUDIcon(s, size: 17, color: tint ?? p.textSecondary),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(
            value,
            textAlign: stacked ? TextAlign.start : TextAlign.end,
            style: (isMono ? HUDTheme.console : HUDFonts.bodyText).copyWith(
                color: isMono || s != null ? p.textPrimary : p.textSecondary),
          ),
        ),
      ],
    );
    return MergeSemantics(
      child: stacked
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [name, shown],
            )
          : LayoutBuilder(
              builder: (context, box) => Row(children: [
                Expanded(child: name),
                const SizedBox(width: 12),
                ConstrainedBox(
                    constraints: BoxConstraints(
                        maxWidth: box.maxWidth.isFinite
                            ? box.maxWidth * 0.62
                            : double.infinity),
                    child: shown),
              ]),
            ),
    );
  }
}

class HUDFieldRow extends StatelessWidget {
  const HUDFieldRow(this.title, {super.key, required this.field});

  final String title;
  final Widget field;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final Widget name = Text(title,
        style: HUDFonts.bodyText.copyWith(color: p.textPrimary));
    if (isAccessibilitySize(context)) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [name, field],
      );
    }
    return Row(children: [
      Expanded(child: name),
      const SizedBox(width: 12),
      ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 72, maxWidth: 160),
        child: field,
      ),
    ]);
  }
}

/// A choice in a list, with a check mark on the selected one.
class HUDSelectRow extends StatelessWidget {
  const HUDSelectRow(this.title,
      {super.key, required this.isSelected, required this.action});

  final String title;
  final bool isSelected;
  final VoidCallback action;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    return Semantics(
      button: true,
      selected: isSelected,
      child: hudRow(
        onTap: action,
        child: Row(children: [
          Expanded(
              child: Text(title,
                  style: HUDFonts.bodyText.copyWith(color: p.textPrimary))),
          if (isSelected)
            HUDIcon(HUDIcons.checkmark, size: 20, color: p.accent),
        ]),
      ),
    );
  }
}

class HUDNote extends StatelessWidget {
  const HUDNote(this.text,
      {super.key, this.symbol = HUDIcons.lockFill, this.tint});

  final String text;
  final HUDIcons symbol;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HUDIcon(symbol, size: 16, color: tint ?? p.reference),
        const SizedBox(width: 8),
        Expanded(
            child: Text(text,
                style: HUDFonts.footnote.copyWith(color: p.textSecondary))),
      ],
    );
  }
}

/// Full-width bar that stays in place above or below a scrolling page.
Widget hudPinnedBar({required Widget child}) => _PinnedBar(child: child);

class _PinnedBar extends StatelessWidget {
  const _PinnedBar({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => hudTextCap(
        child: Container(
          width: double.infinity,
          color: HUDThemeScope.of(context).surface,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: child,
        ),
      );
}
