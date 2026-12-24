import 'dart:async';

import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import 'hud_list.dart';

/// Tells the content of a tab whether that tab is on screen.
class HUDTabScope extends InheritedWidget {
  const HUDTabScope({super.key, required this.isActive, required super.child});

  final bool isActive;

  /// True outside a tab.
  static bool isActiveOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HUDTabScope>()?.isActive ??
      true;

  @override
  bool updateShouldNotify(HUDTabScope oldWidget) =>
      oldWidget.isActive != isActive;
}

/// Pushes a page inside the current tab with the sideways slide of the iPhone app.
Future<void> hudPush(BuildContext context, Widget page) {
  final bool reduce = HUDTheme.reduceMotion(context);
  return Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      transitionDuration: Duration(milliseconds: reduce ? 200 : 350),
      reverseTransitionDuration: Duration(milliseconds: reduce ? 200 : 350),
      pageBuilder: (BuildContext context, Animation<double> animation,
              Animation<double> secondary) =>
          page,
      transitionsBuilder: (BuildContext context, Animation<double> animation,
          Animation<double> secondary, Widget child) {
        if (reduce) return FadeTransition(opacity: animation, child: child);
        final Animatable<Offset> enter = Tween<Offset>(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).chain(CurveTween(curve: Curves.easeOutCubic));
        final Animatable<Offset> leave = Tween<Offset>(
          begin: Offset.zero,
          end: const Offset(-0.3, 0),
        ).chain(CurveTween(curve: Curves.easeOutCubic));
        return SlideTransition(
          position: secondary.drive(leave),
          child: SlideTransition(position: animation.drive(enter), child: child),
        );
      },
    ),
  );
}

/// Opens [page] as a sheet above the tab bar.
Future<void> hudSheet(
  BuildContext context,
  Widget page, {
  double heightFactor = 0.92,
}) {
  final HUDPalette palette = HUDThemeScope.of(context);
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: palette.bg,
    elevation: 0,
    clipBehavior: Clip.antiAlias,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (BuildContext context) => FractionallySizedBox(
      heightFactor: heightFactor,
      child: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 4),
            child: Container(
              width: 36,
              height: 5,
              decoration: BoxDecoration(
                color: palette.hairline,
                borderRadius: BorderRadius.circular(2.5),
              ),
            ),
          ),
          Expanded(child: page),
        ],
      ),
    ),
  );
}

/// A screen with the title bar of the iPhone app over an inset list.
class HUDNavPage extends StatefulWidget {
  const HUDNavPage({
    super.key,
    required this.title,
    this.large = false,
    this.leading,
    this.trailing,
    this.children = const <Widget>[],
    this.body,
  });

  final String title;

  /// Large title that scrolls away, as on the tab roots.
  final bool large;

  /// Replaces the close / back button.
  final Widget? leading;
  final Widget? trailing;
  final List<Widget> children;

  /// Replaces the inset list (for long, lazily built content).
  final Widget? body;

  @override
  State<HUDNavPage> createState() => _HUDNavPageState();
}

class _HUDNavPageState extends State<HUDNavPage> {
  final ScrollController _scroll = ScrollController();
  bool _inlineTitle = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final bool next = _scroll.offset > 40;
    if (next != _inlineTitle) setState(() => _inlineTitle = next);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final HUDPalette palette = HUDThemeScope.of(context);
    final bool canPop = ModalRoute.of(context)?.canPop ?? false;
    final bool isSheet = ModalRoute.of(context) is PopupRoute<Object?>;
    final Widget? leading = widget.leading;
    final Widget? trailing = widget.trailing;
    final Widget? body = widget.body;
    return ColoredBox(
      color: palette.bg,
      child: SafeArea(
        bottom: false,
        top: !isSheet,
        child: Column(
          children: <Widget>[
            SizedBox(
              height: 44,
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 76),
                    child: AnimatedOpacity(
                      opacity: !widget.large || _inlineTitle ? 1 : 0,
                      duration: const Duration(milliseconds: 150),
                      child: hudTextCap(
                        maxScale: 1.2,
                        child: Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: HUDFonts.headline
                              .copyWith(color: palette.textPrimary),
                        ),
                      ),
                    ),
                  ),
                  if (leading != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 16),
                        child: leading,
                      ),
                    )
                  else if (canPop)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Semantics(
                        button: true,
                        label: isSheet ? 'Close' : 'Back',
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => unawaited(
                              Navigator.of(context).maybePop<void>()),
                          child: SizedBox(
                            width: 48,
                            height: 44,
                            child: Center(
                              child: HUDIcon(
                                isSheet ? HUDIcons.xmark : HUDIcons.chevronBack,
                                size: isSheet ? 20 : 24,
                                color: palette.accent,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (trailing != null)
                    Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 16),
                        child: trailing,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: body ??
                  hudList(
                    controller: _scroll,
                    children: <Widget>[
                      if (widget.large)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Semantics(
                            header: true,
                            child: Text(
                              widget.title,
                              style: HUDFonts.text(34, FontWeight.w700)
                                  .copyWith(color: palette.textPrimary),
                            ),
                          ),
                        ),
                      ...widget.children,
                    ],
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Accent text button for the title bar.
class HUDBarButton extends StatelessWidget {
  const HUDBarButton(
    this.title, {
    super.key,
    required this.onPressed,
    this.prominent = false,
  });

  final String title;

  /// Filled capsule for the main action of a sheet.
  final bool prominent;

  /// Null greys the button out.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final HUDPalette palette = HUDThemeScope.of(context);
    final bool enabled = onPressed != null;
    final Color color;
    if (!enabled) {
      color = palette.textSecondary;
    } else {
      color = prominent ? palette.onAccent : palette.accent;
    }
    final Widget label = hudTextCap(
      maxScale: 1.2,
      child: Text(
        title,
        maxLines: 1,
        style: HUDFonts.bodyText.copyWith(
          color: color,
          fontWeight: prominent ? FontWeight.w600 : null,
        ),
      ),
    );
    return Semantics(
      button: true,
      enabled: enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Center(
            widthFactor: 1,
            child: prominent
                ? DecoratedBox(
                    decoration: ShapeDecoration(
                      shape: const StadiumBorder(),
                      color: enabled ? palette.accent : palette.segOff,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 6),
                      child: label,
                    ),
                  )
                : label,
          ),
        ),
      ),
    );
  }
}

/// List row that opens another page.
class HUDNavRow extends StatelessWidget {
  const HUDNavRow({super.key, required this.child, required this.onTap});

  final Widget child;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => hudRow(
        onTap: onTap,
        child: Row(
          children: <Widget>[
            Expanded(child: child),
            const SizedBox(width: 8),
            HUDIcon(
              HUDIcons.chevronForward,
              size: 14,
              color: HUDThemeScope.of(context).textSecondary,
            ),
          ],
        ),
      );
}
