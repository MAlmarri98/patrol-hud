import '../kit/hud_fonts.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';

/// Asks before a destructive step. True only when [action] was tapped.
Future<bool> hudConfirm(
  BuildContext context, {
  required String title,
  required String action,
  String? message,
}) async {
  final HUDPalette p = HUDThemeScope.of(context);
  final bool? confirmed = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: p.surfaceHi,
    elevation: 0,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      side: BorderSide(color: p.hairline),
    ),
    builder: (BuildContext context) =>
        _ConfirmSheet(title: title, action: action, message: message),
  );
  return confirmed ?? false;
}

class _ConfirmSheet extends StatelessWidget {
  const _ConfirmSheet({
    required this.title,
    required this.action,
    required this.message,
  });

  final String title;
  final String action;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    final String? note = message;

    Widget button(String text, TextStyle style, bool result) => Semantics(
          button: true,
          child: InkWell(
            onTap: () => Navigator.of(context).pop(result),
            splashFactory: NoSplash.splashFactory,
            highlightColor: p.surface,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 54),
              child: Center(
                heightFactor: 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Text(text, textAlign: TextAlign.center, style: style),
                ),
              ),
            ),
          ),
        );

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 14),
              child: Column(
                children: <Widget>[
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: HUDFonts.headline.copyWith(color: p.textPrimary),
                  ),
                  if (note != null) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      note,
                      textAlign: TextAlign.center,
                      style:
                          HUDFonts.footnote.copyWith(color: p.textSecondary),
                    ),
                  ],
                ],
              ),
            ),
            Container(height: 0.5, color: p.hairline),
            button(action, HUDFonts.bodyText.copyWith(color: p.crit), true),
            Container(height: 0.5, color: p.hairline),
            button('Cancel', HUDFonts.headline.copyWith(color: p.accent), false),
          ],
        ),
      ),
    );
  }
}
