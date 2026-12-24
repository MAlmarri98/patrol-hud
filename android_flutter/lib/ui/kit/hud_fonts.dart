import 'material.dart';

/// Font family names. They must match the `fonts:` section of pubspec.yaml.
abstract final class HUDFonts {
  static const String body = 'Inter';
  static const String numeral = 'RobotoFlex';
  static const String mono = 'monospace';

  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  /// Body text in one of the system sizes.
  static TextStyle text(double size, [FontWeight weight = FontWeight.w400]) =>
      TextStyle(
        fontFamily: body,
        fontSize: size,
        fontWeight: weight,
        fontVariations: [FontVariation('wght', weight.value.toDouble())],
      );

  /// Expanded tabular digits.
  static TextStyle digits(double size, [FontWeight weight = FontWeight.w600]) =>
      TextStyle(
        fontFamily: numeral,
        fontSize: size,
        fontWeight: weight,
        fontVariations: [
          FontVariation('wght', weight.value.toDouble()),
          const FontVariation('wdth', 125),
        ],
        fontFeatures: tabular,
      );

  static TextStyle code(double size, [FontWeight weight = FontWeight.w400]) =>
      TextStyle(fontFamily: mono, fontSize: size, fontWeight: weight);

  // iOS text styles at the standard size.
  static TextStyle get largeTitle => text(34, FontWeight.w700);
  static TextStyle get title => text(28);
  static TextStyle get title2 => text(22);
  static TextStyle get title3 => text(20);
  static TextStyle get headline => text(17, FontWeight.w600);
  static TextStyle get bodyText => text(17);
  static TextStyle get callout => text(16);
  static TextStyle get subheadline => text(15);
  static TextStyle get footnote => text(13);
  static TextStyle get caption => text(12);
  static TextStyle get caption2 => text(11);
}
