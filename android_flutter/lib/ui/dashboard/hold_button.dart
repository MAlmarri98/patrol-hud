import 'dart:async';

import '../kit/material.dart';

/// Tap area that also reports a 0.6 second hold. The tap after a hold is dropped.
class HoldButton extends StatefulWidget {
  const HoldButton({
    super.key,
    required this.onTap,
    this.onHold,
    required this.child,
  });

  static const Duration holdTime = Duration(milliseconds: 600);

  final VoidCallback onTap;
  final VoidCallback? onHold;
  final Widget child;

  @override
  State<HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<HoldButton> {
  Timer? _timer;
  bool _wasHeld = false;
  bool _isPressed = false;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _down() {
    _wasHeld = false;
    _timer?.cancel();
    _timer = null;
    if (widget.onHold != null) {
      _timer = Timer(HoldButton.holdTime, () {
        if (!mounted) return;
        _wasHeld = true;
        widget.onHold?.call();
      });
    }
    setState(() => _isPressed = true);
  }

  void _end() {
    _timer?.cancel();
    _timer = null;
    if (_isPressed) setState(() => _isPressed = false);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTapDown: (_) => _down(),
        onTapUp: (_) => _end(),
        onTapCancel: _end,
        onTap: () {
          if (!_wasHeld) widget.onTap();
        },
        child: Opacity(opacity: _isPressed ? 0.75 : 1, child: widget.child),
      );
}
