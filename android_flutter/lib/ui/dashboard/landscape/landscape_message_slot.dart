import '../../../app/app_scope.dart';
import '../../../core/interfaces.dart';
import '../../components/hud_list.dart';
import '../../kit/hud_fonts.dart';
import '../../kit/hud_theme.dart';
import '../../kit/material.dart';
import '../alert_banner.dart';
import '../connection_banner.dart';
import '../metric_info.dart';

/// What the sideways dashboard has to say; one message at a time.
sealed class LandscapeMessage {
  const LandscapeMessage();

  String get id;
}

final class LandscapeAlertMessage extends LandscapeMessage {
  const LandscapeAlertMessage(this.alert, this.info);

  final ActiveAlert alert;
  final MetricInfo info;

  @override
  String get id => 'alert';
}

/// The connection words that did not fit the corner.
final class LandscapeConnectionMessage extends LandscapeMessage {
  const LandscapeConnectionMessage(this.desc);

  final ConnectionDesc desc;

  @override
  String get id => 'connection';
}

/// The screen may have come up upside down.
final class LandscapeTurnRoundMessage extends LandscapeMessage {
  const LandscapeTurnRoundMessage();

  @override
  String get id => 'turnRound';
}

/// The system did not turn the screen.
final class LandscapeRefusedMessage extends LandscapeMessage {
  const LandscapeRefusedMessage();

  @override
  String get id => 'refused';
}

const String _turnRoundHint = 'Use if the screen is upside down';

/// Shows one [LandscapeMessage]: [compact] under the leading gauge, otherwise as a strip above page 2.
class LandscapeMessageSlot extends StatelessWidget {
  const LandscapeMessageSlot({
    super.key,
    required this.message,
    required this.onMute,
    this.compact = false,
  });

  final LandscapeMessage message;
  final ValueChanged<ActiveAlert> onMute;
  final bool compact;

  @override
  Widget build(BuildContext context) => hudTextCap(
        child: Builder(
          builder: (context) => compact ? _compact(context) : _wide(context),
        ),
      );

  void _turnRound(BuildContext context) =>
      AppScope.read(context).orientation.turnRound();

  Widget _compact(BuildContext context) {
    final p = HUDThemeScope.of(context);
    switch (message) {
      case LandscapeAlertMessage(:final alert, :final info):
        return AlertBanner(
          alert: alert,
          info: info,
          onAcknowledge: () => onMute(alert),
          compact: true,
        );
      case LandscapeConnectionMessage(:final desc):
        return _strip(p, [(desc.text, desc.tint(p))]);
      case LandscapeTurnRoundMessage():
        return Semantics(
          button: true,
          label: 'Turn round',
          hint: _turnRoundHint,
          onTap: () => _turnRound(context),
          child: ExcludeSemantics(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _turnRound(context),
              child: _strip(p, [
                ('Upside down?', p.textPrimary),
                ('Turn round', p.accent),
              ]),
            ),
          ),
        );
      case LandscapeRefusedMessage():
        return _strip(p, [('Could not turn the screen', p.textPrimary)]);
    }
  }

  Widget _strip(HUDPalette p, List<(String, Color)> lines) {
    final style = HUDFonts.text(14, FontWeight.w600)
        .copyWith(fontFeatures: HUDFonts.tabular, height: 1.15);
    return Container(
      constraints: const BoxConstraints.expand(),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: p.surfaceHi,
        borderRadius: BorderRadius.circular(HUDTheme.innerRadius),
      ),
      child: LayoutBuilder(
        builder: (context, box) => FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxWidth),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (words, color) in lines)
                  Text(words,
                      maxLines: lines.length == 1 ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: style.copyWith(color: color)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _wide(BuildContext context) {
    final p = HUDThemeScope.of(context);
    switch (message) {
      case LandscapeAlertMessage(:final alert, :final info):
        return AlertBanner(
          alert: alert,
          info: info,
          onAcknowledge: () => onMute(alert),
        );
      case LandscapeConnectionMessage(:final desc):
        return MessageStrip(
          child: Text(desc.text,
              style: _footnote.copyWith(
                  color: desc.tint(p), fontFeatures: HUDFonts.tabular)),
        );
      case LandscapeTurnRoundMessage():
        return MessageStrip(
          minHeight: 44,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text('Upside down?',
                  style: _footnote.copyWith(color: p.textPrimary)),
              Semantics(
                button: true,
                label: 'Turn round',
                hint: _turnRoundHint,
                onTap: () => _turnRound(context),
                child: ExcludeSemantics(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _turnRound(context),
                    child: ConstrainedBox(
                      constraints:
                          const BoxConstraints(minHeight: HUDTheme.minTouch),
                      child: Align(
                        widthFactor: 1,
                        heightFactor: 1,
                        child: Text('Turn round',
                            style: _footnote.copyWith(color: p.accent)),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      case LandscapeRefusedMessage():
        return const TurnRefusedStrip();
    }
  }
}

final TextStyle _footnote =
    HUDFonts.footnote.copyWith(fontWeight: FontWeight.w600);

/// A quiet line of text on a raised strip.
class MessageStrip extends StatelessWidget {
  const MessageStrip({super.key, required this.child, this.minHeight = 32});

  final Widget child;
  final double minHeight;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        constraints: BoxConstraints(minHeight: minHeight),
        padding: EdgeInsets.symmetric(
          horizontal: 10,
          vertical: minHeight >= 44 ? 0 : 5,
        ),
        decoration: BoxDecoration(
          color: HUDThemeScope.of(context).surfaceHi,
          borderRadius: BorderRadius.circular(HUDTheme.innerRadius),
        ),
        child: Align(
          alignment: Alignment.centerLeft,
          heightFactor: 1,
          child: child,
        ),
      );
}

/// Said when the system did not turn the screen.
class TurnRefusedStrip extends StatelessWidget {
  const TurnRefusedStrip({super.key});

  @override
  Widget build(BuildContext context) => MessageStrip(
        child: Text(
          'Could not turn the screen',
          style:
              _footnote.copyWith(color: HUDThemeScope.of(context).textPrimary),
        ),
      );
}
