import 'dart:math' as math;

import '../kit/hud_fonts.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import 'hud_list.dart';

/// Decimal text field at the end of a list row.
class HUDNumberField extends StatelessWidget {
  const HUDNumberField({
    super.key,
    required this.controller,
    required this.placeholder,
    this.onChanged,
    this.decimal = true,
  });

  final TextEditingController controller;
  final String placeholder;
  final ValueChanged<String>? onChanged;

  /// False = number pad without a decimal separator.
  final bool decimal;

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    return TextField(
      controller: controller,
      onChanged: onChanged,
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      textAlign: TextAlign.end,
      cursorColor: p.accent,
      style: HUDFonts.bodyText.copyWith(color: p.textPrimary),
      decoration: InputDecoration.collapsed(
        hintText: placeholder,
        hintStyle: HUDFonts.bodyText.copyWith(color: p.stale),
      ),
    );
  }
}

/// The switch itself; the row around it handles the touch.
class HUDSwitch extends StatelessWidget {
  const HUDSwitch({super.key, required this.value});

  final bool value;

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    return AnimatedContainer(
      duration:
          Duration(milliseconds: HUDTheme.reduceMotion(context) ? 0 : 200),
      width: 51,
      height: 31,
      padding: const EdgeInsets.all(2),
      alignment: value ? Alignment.centerRight : Alignment.centerLeft,
      decoration: BoxDecoration(
        color: value ? p.accent : p.segOff,
        borderRadius: BorderRadius.circular(15.5),
        border: Border.all(color: p.hairline, width: 0.5),
      ),
      child: Container(
        width: 26,
        height: 26,
        decoration: const BoxDecoration(
          color: Color(0xFFFFFFFF),
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

/// List row with a switch.
class HUDToggleRow extends StatelessWidget {
  const HUDToggleRow(
    this.title, {
    super.key,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    return MergeSemantics(
      child: Semantics(
        toggled: value,
        child: hudRow(
          onTap: () => onChanged(!value),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  title,
                  style: HUDFonts.bodyText.copyWith(color: p.textPrimary),
                ),
              ),
              const SizedBox(width: 12),
              HUDSwitch(value: value),
            ],
          ),
        ),
      ),
    );
  }
}

/// List row whose value is picked from a small menu.
class HUDPickerRow<T extends Object> extends StatelessWidget {
  const HUDPickerRow(
    this.title, {
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.enabled = true,
  });

  final String title;
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    String current = '';
    for (final (T option, String name) in options) {
      if (option == value) current = name;
    }
    return PopupMenuButton<T>(
      enabled: enabled,
      tooltip: '',
      initialValue: value,
      onSelected: onChanged,
      color: p.surfaceHi,
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: p.hairline),
      ),
      itemBuilder: (BuildContext context) => <PopupMenuEntry<T>>[
        for (final (T option, String name) in options)
          PopupMenuItem<T>(
            value: option,
            child: Text(
              name,
              style: HUDFonts.bodyText.copyWith(
                color: option == value ? p.accent : p.textPrimary,
              ),
            ),
          ),
      ],
      child: hudRow(
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                title,
                style: HUDFonts.bodyText.copyWith(
                  color: enabled ? p.textPrimary : p.textSecondary,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                current,
                textAlign: TextAlign.end,
                style: HUDFonts.bodyText.copyWith(
                  color: enabled ? p.accent : p.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// List row with minus and plus.
class HUDStepperRow extends StatelessWidget {
  const HUDStepperRow(
    this.title, {
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String title;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);

    Widget button(String sign, String name, int next) {
      final bool enabled = next >= min && next <= max;
      return Semantics(
        button: true,
        enabled: enabled,
        label: name,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled
              ? () => onChanged(math.min(math.max(next, min), max))
              : null,
          child: SizedBox(
            width: 47,
            height: 44,
            child: Center(
              child: Text(
                sign,
                textScaler: TextScaler.noScaling,
                style: HUDFonts.text(22, FontWeight.w400)
                    .copyWith(color: enabled ? p.textPrimary : p.stale),
              ),
            ),
          ),
        ),
      );
    }

    return hudRow(
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              title,
              style: HUDFonts.bodyText.copyWith(color: p.textPrimary),
            ),
          ),
          const SizedBox(width: 12),
          DecoratedBox(
            decoration: BoxDecoration(
              color: p.surfaceHi,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: p.hairline),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                button('\u2212', 'Decrease', value - 1),
                button('+', 'Increase', value + 1),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
