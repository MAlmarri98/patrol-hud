// List row that is deleted by a swipe to the left, or in edit mode by the minus button and Delete.
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';

class HUDDeleteRow extends StatefulWidget {
  const HUDDeleteRow({
    super.key,
    required this.id,
    this.isEditing = false,
    required this.onDelete,
    required this.child,
  });

  final String id;
  final bool isEditing;

  /// Must remove the row from the list at once, in the same call.
  final VoidCallback onDelete;
  final Widget child;

  @override
  State<HUDDeleteRow> createState() => _HUDDeleteRowState();
}

class _HUDDeleteRowState extends State<HUDDeleteRow> {
  bool _armed = false;

  @override
  void didUpdateWidget(HUDDeleteRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isEditing) _armed = false;
  }

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    if (widget.isEditing) {
      return Row(
        children: <Widget>[
          Semantics(
            button: true,
            label: 'Remove',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _armed = !_armed),
              child: SizedBox(
                width: 52,
                height: 52,
                child: Center(
                  child:
                      HUDIcon(HUDIcons.minusCircleFill, size: 22, color: p.crit),
                ),
              ),
            ),
          ),
          Expanded(child: IgnorePointer(child: widget.child)),
          if (_armed)
            Semantics(
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onDelete,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 52),
                  color: p.critFill,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.center,
                  child: Text(
                    'Delete',
                    style: HUDFonts.bodyText
                        .copyWith(color: const Color(0xFFFFFFFF)),
                  ),
                ),
              ),
            ),
        ],
      );
    }
    return Dismissible(
      key: ValueKey<String>('delete-${widget.id}'),
      direction: DismissDirection.endToStart,
      onDismissed: (DismissDirection _) => widget.onDelete(),
      background: Container(
        color: p.critFill,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Text(
          'Delete',
          style: HUDFonts.bodyText.copyWith(color: const Color(0xFFFFFFFF)),
        ),
      ),
      child: widget.child,
    );
  }
}
