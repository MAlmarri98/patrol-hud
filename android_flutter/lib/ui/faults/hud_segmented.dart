import '../kit/hud_fonts.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';

/// A small set of choices side by side, one of them selected.
class HUDSegmented<T extends Object> extends StatelessWidget {
  const HUDSegmented({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: p.hairline, width: 0.5),
      ),
      child: Row(
        children: <Widget>[
          for (final (T option, String name) in options)
            Expanded(
              child: Semantics(
                button: true,
                selected: option == value,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(option),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 38),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: option == value ? p.surfaceHi : null,
                      borderRadius: BorderRadius.circular(19),
                    ),
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: HUDFonts.text(
                        14,
                        option == value ? FontWeight.w600 : FontWeight.w500,
                      ).copyWith(color: p.textPrimary),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
