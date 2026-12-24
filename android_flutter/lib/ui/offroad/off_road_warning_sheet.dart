// The angle at which the off-road screen warns.
import '../../app/app_scope.dart';
import '../../core/interfaces.dart';
import '../components/hud_form.dart';
import '../components/hud_list.dart';
import '../components/hud_page.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';

class OffRoadWarningSheet extends StatelessWidget {
  const OffRoadWarningSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final PhoneSensorsController phone = AppScope.read(context).phone;
    return ListenableBuilder(
      listenable: ObservableListenable(phone),
      builder: (BuildContext context, Widget? child) {
        final TiltWarning warning = phone.warning;
        return HUDNavPage(
          title: 'Warning angle',
          trailing: HUDBarButton(
            'Done',
            onPressed: () => Navigator.of(context).pop(),
          ),
          children: <Widget>[
            HUDListSection(
              footer: const HUDListFooter(
                "You choose this number. It is not your vehicle's safe limit.",
              ),
              children: <Widget>[
                HUDToggleRow(
                  'Warn at an angle',
                  value: warning.enabled,
                  onChanged: (bool value) => phone.warning = TiltWarning(
                    enabled: value,
                    roll: warning.roll,
                    pitch: warning.pitch,
                  ),
                ),
                if (warning.enabled) ...<Widget>[
                  _DegreeStepper(
                    'Roll',
                    value: warning.roll,
                    onChanged: (double value) => phone.warning = TiltWarning(
                      enabled: warning.enabled,
                      roll: value,
                      pitch: warning.pitch,
                    ),
                  ),
                  _DegreeStepper(
                    'Pitch',
                    value: warning.pitch,
                    onChanged: (double value) => phone.warning = TiltWarning(
                      enabled: warning.enabled,
                      roll: warning.roll,
                      pitch: value,
                    ),
                  ),
                ],
              ],
            ),
          ],
        );
      },
    );
  }
}

/// Steps of five degrees.
class _DegreeStepper extends StatelessWidget {
  const _DegreeStepper(this.title,
      {required this.value, required this.onChanged});

  final String title;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    final bool canLess = value > TiltWarning.minDegrees;
    final bool canMore = value < TiltWarning.maxDegrees;
    void change(double by) => onChanged((value + by)
        .clamp(TiltWarning.minDegrees, TiltWarning.maxDegrees)
        .toDouble());
    Widget button(String sign, bool enabled, double by) => Expanded(
          child: InkWell(
            onTap: enabled ? () => change(by) : null,
            child: Center(
              child: Text(
                sign,
                textScaler: TextScaler.noScaling,
                style: HUDFonts.title2.copyWith(
                  color: enabled ? p.textPrimary : p.stale,
                ),
              ),
            ),
          ),
        );
    final String degrees = value.toStringAsFixed(0);
    return Semantics(
      container: true,
      label: title,
      value: '$degrees degrees',
      increasedValue: canMore
          ? '${(value + TiltWarning.step).toStringAsFixed(0)} degrees'
          : null,
      decreasedValue: canLess
          ? '${(value - TiltWarning.step).toStringAsFixed(0)} degrees'
          : null,
      onIncrease: canMore ? () => change(TiltWarning.step) : null,
      onDecrease: canLess ? () => change(-TiltWarning.step) : null,
      excludeSemantics: true,
      child: hudRow(
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                title,
                style: HUDFonts.bodyText.copyWith(color: p.textPrimary),
              ),
            ),
            Text(
              '$degrees°',
              style: HUDFonts.bodyText.copyWith(color: p.textSecondary),
            ),
            const SizedBox(width: 12),
            Container(
              width: 100,
              height: 44,
              decoration: BoxDecoration(
                color: p.segOff,
                borderRadius: BorderRadius.circular(10),
              ),
              clipBehavior: Clip.antiAlias,
              child: Material(
                type: MaterialType.transparency,
                child: Row(
                  children: <Widget>[
                    button('−', canLess, -TiltWarning.step),
                    Container(width: 1, height: 20, color: p.hairline),
                    button('+', canMore, TiltWarning.step),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
