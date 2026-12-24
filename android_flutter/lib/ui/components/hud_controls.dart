import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';

enum HUDButtonKind { primary, secondary, plain }

/// Shared button: it dims while pressed and fades when disabled.
class HUDButton extends StatefulWidget {
  const HUDButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.kind = HUDButtonKind.primary,
    this.fillsWidth = true,
    this.semanticLabel,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final HUDButtonKind kind;
  final bool fillsWidth;
  final String? semanticLabel;

  @override
  State<HUDButton> createState() => _HUDButtonState();
}

class _HUDButtonState extends State<HUDButton> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final enabled = widget.onPressed != null;
    final primary = widget.kind == HUDButtonKind.primary;
    final plain = widget.kind == HUDButtonKind.plain;
    final foreground = primary ? p.onAccent : p.textPrimary;
    final Widget face = plain
        ? widget.child
        : DecoratedBox(
            decoration: ShapeDecoration(
              color: primary ? p.accent : p.surfaceHi,
              shape: StadiumBorder(
                side: primary ? BorderSide.none : BorderSide(color: p.hairline),
              ),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                  minHeight: primary ? 50 : HUDTheme.minTouch),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Center(
                  widthFactor: widget.fillsWidth ? null : 1,
                  heightFactor: 1,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: IconTheme.merge(
                      data: IconThemeData(color: foreground, size: 19),
                      child: DefaultTextStyle.merge(
                        style: HUDFonts.headline.copyWith(color: foreground),
                        maxLines: 1,
                        softWrap: false,
                        child: widget.child,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      excludeSemantics: widget.semanticLabel != null,
      onTap: widget.semanticLabel != null ? widget.onPressed : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onPressed,
        onTapDown: enabled ? (_) => _setPressed(true) : null,
        onTapUp: enabled ? (_) => _setPressed(false) : null,
        onTapCancel: enabled ? () => _setPressed(false) : null,
        child: Opacity(
          opacity: enabled ? (_pressed ? 0.8 : 1) : 0.45,
          child: face,
        ),
      ),
    );
  }
}

/// Accent capsule. One per screen.
class HUDPrimaryButton extends StatelessWidget {
  const HUDPrimaryButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.fillsWidth = true,
    this.semanticLabel,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final bool fillsWidth;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => HUDButton(
        onPressed: onPressed,
        fillsWidth: fillsWidth,
        semanticLabel: semanticLabel,
        child: child,
      );
}

/// Raised capsule with an edge line.
class HUDSecondaryButton extends StatelessWidget {
  const HUDSecondaryButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.fillsWidth = true,
    this.semanticLabel,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final bool fillsWidth;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => HUDButton(
        kind: HUDButtonKind.secondary,
        onPressed: onPressed,
        fillsWidth: fillsWidth,
        semanticLabel: semanticLabel,
        child: child,
      );
}

/// Raised surface behind floating controls; the iPhone app uses glass here.
Widget hudGlassControl({required Widget child, ShapeBorder? shape}) =>
    _GlassControl(shape: shape, child: child);

class _GlassControl extends StatelessWidget {
  const _GlassControl({required this.child, this.shape});

  final Widget child;
  final ShapeBorder? shape;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: p.surfaceHi,
        shape: shape ?? StadiumBorder(side: BorderSide(color: p.hairline)),
      ),
      child: child,
    );
  }
}

/// A label with an icon in front.
class HUDIconLabel extends StatelessWidget {
  const HUDIconLabel(this.title, this.symbol,
      {super.key, this.color, this.iconColor});

  final String title;
  final HUDIcons symbol;
  final Color? color;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          HUDIcon(symbol, color: iconColor),
          const SizedBox(width: 8),
          Text(title, maxLines: 1, style: TextStyle(color: color)),
        ],
      );
}

/// Red icon, normal text: red text would be hard to read.
class HUDDestructiveLabel extends StatelessWidget {
  const HUDDestructiveLabel(this.title, this.symbol, {super.key});

  final String title;
  final HUDIcons symbol;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    return HUDIconLabel(title, symbol,
        color: p.textPrimary, iconColor: p.crit);
  }
}
