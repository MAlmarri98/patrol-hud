import 'dart:math' as math;

import '../../../core/interfaces.dart';
import '../../../core/vehicle/landscape_fit.dart';
import '../../components/hud_controls.dart';
import '../../kit/hud_components.dart';
import '../../kit/hud_fonts.dart';
import '../../kit/hud_theme.dart';
import '../../kit/material.dart';
import 'widget_card.dart';
import 'widget_card_fit.dart';

/// Flat grid of half and full cards with drag to reorder (DESIGN 14.4). Keeps
/// the given order; a card that does not fit starts a new row, and a row takes
/// its tallest height.
class WidgetGrid extends StatefulWidget {
  const WidgetGrid({
    super.key,
    required this.widgets,
    required this.columns,
    required this.isActive,
    required this.isEditing,
    required this.actions,
    required this.onReorder,
    this.fit,
  });

  final List<DashboardWidget> widgets;
  final int columns;
  final bool isActive;
  final bool isEditing;
  final WidgetCardActions Function(DashboardWidget widget) actions;
  final ValueChanged<List<DashboardWidget>> onReorder;

  /// Sideways card sizes; null = upright.
  final WidgetCardFit? fit;

  @override
  State<WidgetGrid> createState() => _WidgetGridState();
}

class _WidgetGridState extends State<WidgetGrid> {
  /// Order while a finger is down; saved once when it lifts.
  List<DashboardWidget>? _draft;
  String? _draggedID;
  String? _lastTarget;

  /// Keeps a card's state, and the drag in progress, when it changes rows.
  final Map<String, GlobalKey> _keys = {};

  @override
  void didUpdateWidget(WidgetGrid old) {
    super.didUpdateWidget(old);
    final live = widget.widgets.map((item) => item.id).toSet();
    _keys.removeWhere((id, _) => !live.contains(id));
    if (old.isEditing && !widget.isEditing && _draggedID != null) {
      // The parent is building, so the order is saved after this frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _finish();
      });
    }
  }

  void _dragged(String id, Offset point) {
    if (!widget.isEditing) return;
    final order = [...(_draft ?? widget.widgets)];
    String? target;
    for (final item in order) {
      final box = _keys[item.id]?.currentContext?.findRenderObject();
      if (box is RenderBox &&
          box.hasSize &&
          box.size.contains(box.globalToLocal(point))) {
        target = item.id;
        break;
      }
    }
    if (_draggedID != id) setState(() => _draggedID = id);
    // One move per card entered, so cards of different sizes cannot swap back
    // and forth under a still finger.
    if (target == _lastTarget) return;
    _lastTarget = target;
    if (target == null || target == id) return;
    final from = order.indexWhere((item) => item.id == id);
    final to = order.indexWhere((item) => item.id == target);
    if (from < 0 || to < 0) return;
    order.insert(to, order.removeAt(from));
    setState(() => _draft = order);
  }

  void _finish() {
    if (_draggedID == null && _draft == null) return;
    final draft = _draft;
    setState(() {
      _draft = null;
      _draggedID = null;
      _lastTarget = null;
    });
    if (draft == null || draft.length != widget.widgets.length) return;
    for (final (index, item) in draft.indexed) {
      if (item.id != widget.widgets[index].id) {
        widget.onReorder(draft);
        return;
      }
    }
  }

  int _span(DashboardWidget item, int count) =>
      item.size == WidgetSize.full ? math.min(2, count) : 1;

  @override
  Widget build(BuildContext context) {
    final fit = widget.fit;
    final gap = fit == null ? HUDTheme.gap : LandscapeFit.pageTwoGap;
    final shown = _draft ?? widget.widgets;
    final count = math.max(widget.columns, 1);

    final rows = <List<int>>[];
    var used = count;
    for (final (index, item) in shown.indexed) {
      final span = _span(item, count);
      if (used + span > count) {
        rows.add(<int>[]);
        used = 0;
      }
      rows.last.add(index);
      used += span;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final column =
            math.max((constraints.maxWidth - gap * (count - 1)) / count, 1.0);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: gap,
          children: [
            for (final row in rows)
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: fit?.height ?? 0),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: gap,
                    children: [
                      for (final index in row)
                        SizedBox(
                          width: column * _span(shown[index], count) +
                              gap * (_span(shown[index], count) - 1),
                          child: _card(shown, index),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _card(List<DashboardWidget> shown, int index) {
    final item = shown[index];
    return WidgetCard(
      key: _keys.putIfAbsent(item.id, GlobalKey.new),
      widget: item,
      isWide: item.size == WidgetSize.full,
      isActive: widget.isActive,
      isEditing: widget.isEditing,
      isLifted: _draggedID == item.id,
      canMoveEarlier: index > 0,
      canMoveLater: index < shown.length - 1,
      actions: widget.actions(item),
      onDrag: (point) => _dragged(item.id, point),
      onDragEnd: _finish,
      fit: widget.fit,
    );
  }
}

class WidgetEmptyState extends StatelessWidget {
  const WidgetEmptyState(
      {super.key, required this.onStarterSet, required this.onAdd});

  final VoidCallback onStarterSet;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          const ExcludeSemantics(
              child: SizedBox(width: 240, height: 56, child: HUDRidge())),
          Text('Choose what to see here',
              textAlign: TextAlign.center,
              style: HUDFonts.headline.copyWith(color: p.textPrimary)),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: HUDTheme.gap,
              children: [
                HUDPrimaryButton(
                    onPressed: onStarterSet,
                    child: const Text('Use starter set')),
                HUDSecondaryButton(
                    onPressed: onAdd, child: const Text('Add widget')),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
