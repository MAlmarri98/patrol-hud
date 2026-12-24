import 'dart:async';

import 'package:flutter/scheduler.dart';

import '../../../core/interfaces.dart';
import '../../kit/hud_theme.dart';
import '../../kit/material.dart';

/// Two dashboard pages side by side (DESIGN 14.1). Used only when page 2
/// exists. Both pages stay built, so a swipe never starts from an empty page.
class DashboardPager extends StatefulWidget {
  const DashboardPager({
    super.key,
    required this.page,
    required this.onPageChanged,
    required this.onMovingChanged,
    required this.isEditing,
    required this.width,
    required this.isSideways,
    required this.main,
    required this.extra,
  });

  /// The settled page. Changing it scrolls there.
  final DashboardPageID page;
  final ValueChanged<DashboardPageID> onPageChanged;

  /// True while pages move, so both are visible.
  final ValueChanged<bool> onMovingChanged;
  final bool isEditing;
  final double width;

  /// Sideways the content reaches the screen edges, so no edge effect is drawn.
  final bool isSideways;
  final Widget main;
  final Widget extra;

  @override
  State<DashboardPager> createState() => _DashboardPagerState();
}

class _DashboardPagerState extends State<DashboardPager> {
  // A page position also keeps the page when the width changes on a turn.
  late final PageController _controller =
      PageController(initialPage: widget.page.index, keepPage: false);

  /// Where the pager is, or is already heading.
  late DashboardPageID _shown;
  bool _isMoving = false;

  @override
  void initState() {
    super.initState();
    // Not a lazy value: it must hold the first page, not the one a change brings.
    _shown = widget.page;
  }

  @override
  void didUpdateWidget(DashboardPager old) {
    super.didUpdateWidget(old);
    final page = widget.page;
    if (page == old.page || page == _shown) return;
    _shown = page;
    // Scrolling reports back to the parent, which is still building.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      if (HUDTheme.reduceMotion(context)) {
        _controller.jumpToPage(page.index);
      } else {
        unawaited(_controller.animateToPage(page.index,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut));
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification note) {
    if (note.depth != 0) return false;
    if (note is ScrollStartNotification) {
      _report(() => _setMoving(true));
    } else if (note is ScrollEndNotification) {
      _report(_settled);
    }
    return false;
  }

  /// A size change can end a scroll during layout; the parent hears it afterwards.
  void _report(VoidCallback action) {
    final scheduler = SchedulerBinding.instance;
    if (scheduler.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      scheduler.addPostFrameCallback((_) {
        if (mounted) action();
      });
    } else {
      action();
    }
  }

  void _setMoving(bool moving) {
    if (moving == _isMoving) return;
    _isMoving = moving;
    widget.onMovingChanged(moving);
  }

  void _settled() {
    _setMoving(false);
    if (!_controller.hasClients) return;
    final settled = (_controller.page ?? 0) >= 0.5
        ? DashboardPageID.extra
        : DashboardPageID.main;
    _shown = settled;
    if (widget.page != settled) widget.onPageChanged(settled);
  }

  @override
  Widget build(BuildContext context) {
    final behavior = ScrollConfiguration.of(context);
    Widget page(DashboardPageID id, Widget child) => SizedBox(
          width: widget.width,
          child: ExcludeSemantics(
            excluding: widget.page != id,
            // The pages keep the normal scroll look.
            child: ScrollConfiguration(behavior: behavior, child: child),
          ),
        );
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: ClipRect(
        clipper: const _SideClip(),
        child: ScrollConfiguration(
          behavior: behavior.copyWith(
              scrollbars: false, overscroll: !widget.isSideways),
          child: SingleChildScrollView(
            controller: _controller,
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            physics: widget.isEditing
                ? const NeverScrollableScrollPhysics()
                : const PageScrollPhysics(parent: ClampingScrollPhysics()),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                page(DashboardPageID.main, widget.main),
                page(DashboardPageID.extra, widget.extra),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Cuts only the sides, so the next page does not show in the side safe areas.
class _SideClip extends CustomClipper<Rect> {
  const _SideClip();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, -500, size.width, size.height + 500);

  @override
  bool shouldReclip(_SideClip oldClipper) => false;
}
