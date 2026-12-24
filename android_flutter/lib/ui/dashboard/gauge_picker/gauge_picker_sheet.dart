import '../../../app/app_scope.dart';
import '../../../core/interfaces.dart';
import '../../components/hud_controls.dart';
import '../../components/hud_list.dart';
import '../../kit/hud_icons.dart';
import '../../kit/material.dart';
import '../../layout/gauge_layout_editor.dart';

/// Gauge choice with the button for the second dashboard page under it.
class GaugePickerSheet extends StatelessWidget {
  const GaugePickerSheet({super.key, this.onOpenPage});

  /// Adds the second dashboard page if needed and shows it. Without it the
  /// button adds the page and closes the sheet.
  final VoidCallback? onOpenPage;

  void _openPage(BuildContext context) {
    final VoidCallback? open = onOpenPage;
    if (open != null) {
      open();
      return;
    }
    final AppController app = AppScope.read(context);
    if (app.extraPage == null) app.addExtraPage();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => Column(
        children: <Widget>[
          const Expanded(child: GaugeLayoutEditor()),
          hudPinnedBar(
            child: SafeArea(
              top: false,
              child: HUDSecondaryButton(
                onPressed: () => _openPage(context),
                child: HUDIconLabel(
                  AppScope.of(context).extraPage == null
                      ? 'Add a second page'
                      : 'Go to My page',
                  HUDIcons.plusRectangle,
                ),
              ),
            ),
          ),
        ],
      );
}
