import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';

import '../../../app/app_scope.dart';
import '../../../core/interfaces.dart';
import '../../../core/vehicle/dashboard_page.dart';
import '../../kit/hud_icons.dart';
import '../../kit/hud_theme.dart';
import '../../kit/material.dart';
import '../hold_button.dart';
import '../landscape/dashboard_menu.dart';
import 'widget_card_fit.dart';
import 'widget_source_info.dart';
import 'widget_styles.dart';

class WidgetCardActions {
  const WidgetCardActions({
    required this.select,
    required this.beginEditing,
    required this.edit,
    required this.changeData,
    required this.remove,
    required this.toggleSize,
    required this.move,
  });

  final ValueChanged<MetricKey> select;
  final VoidCallback beginEditing;
  final VoidCallback edit;
  final VoidCallback changeData;
  final VoidCallback remove;
  final VoidCallback toggleSize;

  /// -1 = earlier, 1 = later.
  final ValueChanged<int> move;
}

/// One widget on the second dashboard page, in normal and edit mode (DESIGN 14.4, 14.7).
class WidgetCard extends StatefulWidget {
  const WidgetCard({
    super.key,
    required this.widget,
    required this.isWide,
    required this.isActive,
    required this.isEditing,
    required this.isLifted,
    required this.canMoveEarlier,
    required this.canMoveLater,
    required this.actions,
    required this.onDrag,
    required this.onDragEnd,
    this.fit,
  });

  final DashboardWidget widget;
  final bool isWide;

  /// False while the page is hidden: the card keeps its last content and stops drawing.
  final bool isActive;
  final bool isEditing;
  final bool isLifted;
  final bool canMoveEarlier;
  final bool canMoveLater;
  final WidgetCardActions actions;

  /// Finger position in global coordinates while the handle is dragged.
  final ValueChanged<Offset> onDrag;
  final VoidCallback onDragEnd;
  final WidgetCardFit? fit;

  @override
  State<WidgetCard> createState() => _WidgetCardState();
}

class _WidgetCardState extends State<WidgetCard> {
  WidgetSample? _last;
  String _graphSummary = '';

  double get _padding {
    if (widget.fit == null) return HUDTheme.cardPadding;
    return widget.widget.style == WidgetStyle.gauge ? 6 : 10;
  }

  /// A hidden card keeps its last sample.
  WidgetSample _sample(BuildContext context) {
    final source = widget.widget.source;
    final last = _last;
    if (!widget.isActive && last != null && last.info.source == source) {
      return last;
    }
    return _last = WidgetSample.read(source, AppScope.of(context));
  }

  String _spoken(WidgetSample sample) {
    if (widget.widget.style != WidgetStyle.graph ||
        _graphSummary.isEmpty ||
        sample.isUnavailable) {
      return sample.spoken;
    }
    return '${sample.spoken}, $_graphSummary';
  }

  void _tapped(WidgetSample sample) {
    if (widget.isEditing) {
      widget.actions.edit();
      return;
    }
    if (sample.isUnavailable) {
      unawaited(showDashboardMenu(
        context,
        title: '${sample.info.name} is not available on this vehicle',
        sections: [
          [
            DashboardMenuItem('Change data',
                onSelected: widget.actions.changeData),
            DashboardMenuItem('Remove',
                isDestructive: true, onSelected: widget.actions.remove),
          ],
        ],
      ));
      return;
    }
    final key = widget.widget.source.metricKey;
    if (key != null) widget.actions.select(key);
  }

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final sample = _sample(context);
    final actions = widget.actions;
    final fills =
        widget.fit != null && widget.widget.style == WidgetStyle.graph;
    final content = WidgetContent(
      widget: widget.widget,
      sample: sample,
      isActive: widget.isActive,
      isWide: widget.isWide,
      fit: widget.fit,
      onGraphSummary: (text) {
        if (mounted && _graphSummary != text) {
          setState(() => _graphSummary = text);
        }
      },
    );

    final card = Stack(
      fit: StackFit.passthrough,
      children: [
        hudCard(
          padding: EdgeInsets.all(_padding),
          severity: sample.severity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Room for the edit buttons, which reach into the card padding.
              if (widget.isEditing)
                SizedBox(height: HUDTheme.minTouch + 8 - _padding),
              if (fills) Expanded(child: content) else content,
            ],
          ),
        ),
        if (widget.isEditing) ..._editButtons(p),
        if (widget.isEditing)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(HUDTheme.cardRadius),
                  border: Border.all(
                      color: p.accent, width: widget.isLifted ? 2 : 1),
                ),
              ),
            ),
          ),
      ],
    );

    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      label: sample.info.name,
      value: _spoken(sample),
      hint: widget.isEditing ? 'Opens the widget editor' : 'Opens details',
      onTap: () => _tapped(sample),
      customSemanticsActions: <CustomSemanticsAction, VoidCallback>{
        const CustomSemanticsAction(label: 'Edit'): actions.edit,
        if (widget.canMoveEarlier)
          const CustomSemanticsAction(label: 'Move earlier'): () =>
              actions.move(-1),
        if (widget.canMoveLater)
          const CustomSemanticsAction(label: 'Move later'): () =>
              actions.move(1),
        CustomSemanticsAction(
            label: widget.widget.size == WidgetSize.full
                ? 'Make half width'
                : 'Make full width'): actions.toggleSize,
        const CustomSemanticsAction(label: 'Remove'): actions.remove,
      },
      child: Transform.scale(
        scale: widget.isLifted && !HUDTheme.reduceMotion(context) ? 1.03 : 1,
        child: HoldButton(
          onTap: () => _tapped(sample),
          onHold: widget.isEditing ? null : actions.beginEditing,
          child: card,
        ),
      ),
    );
  }

  /// 44 pt targets, 4 pt from the card edge.
  List<Widget> _editButtons(HUDPalette p) => [
        Positioned(
          left: 4,
          top: 4,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.actions.remove,
            child: SizedBox.square(
              dimension: HUDTheme.minTouch,
              child: Center(
                  child: HUDIcon(HUDIcons.minusCircleFill,
                      size: 22, color: p.crit)),
            ),
          ),
        ),
        Positioned(
          right: 4,
          top: 4,
          child: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            gestures: <Type, GestureRecognizerFactory>{
              _HandleDrag: GestureRecognizerFactoryWithHandlers<_HandleDrag>(
                _HandleDrag.new,
                (drag) {
                  drag.onUpdate =
                      (details) => widget.onDrag(details.globalPosition);
                  drag.onEnd = (_) => widget.onDragEnd();
                  drag.onCancel = widget.onDragEnd;
                },
              ),
            },
            child: SizedBox.square(
              dimension: HUDTheme.minTouch,
              child: Center(
                  child: HUDIcon(HUDIcons.dragHandle,
                      size: 18, color: p.textSecondary)),
            ),
          ),
        ),
      ];
}

/// Wins at the first touch, so the page does not scroll under the handle.
class _HandleDrag extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}
