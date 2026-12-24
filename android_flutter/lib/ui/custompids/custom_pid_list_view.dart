// List of the custom PIDs, with add, edit and swipe to delete.
import 'dart:async';

import '../../app/app_scope.dart';
import '../../core/interfaces.dart';
import '../components/hud_controls.dart';
import '../components/hud_list.dart';
import '../components/hud_page.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import '../trips/delete_row.dart';
import 'custom_pid_editor.dart';

class CustomPIDListView extends StatelessWidget {
  const CustomPIDListView({super.key});

  static void _store(AppController app, List<CustomPID> pids) =>
      app.settings = app.settings.copyWith(
        session: app.settings.session.copyWith(customPIDs: pids),
      );

  static void _save(AppController app, CustomPID pid) {
    final List<CustomPID> pids =
        List<CustomPID>.of(app.settings.session.customPIDs);
    final int index = pids.indexWhere((CustomPID p) => p.id == pid.id);
    if (index >= 0) {
      pids[index] = pid;
    } else {
      pids.add(pid);
    }
    _store(app, pids);
  }

  void _edit(BuildContext context, CustomPID? pid) {
    final AppController app = AppScope.read(context);
    unawaited(
      hudSheet(
        context,
        CustomPIDEditor(
          original: pid,
          onSave: (CustomPID saved) => _save(app, saved),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    final HUDPalette p = HUDThemeScope.of(context);
    final List<CustomPID> pids = app.settings.session.customPIDs;
    return HUDNavPage(
      title: 'Custom PIDs',
      children: <Widget>[
        HUDListSection(
          footer: const HUDListFooter(
            'Nissan-specific values are not standard PIDs. Enter only values '
            'from a source you trust.',
          ),
          children: <Widget>[
            for (final CustomPID pid in pids)
              HUDDeleteRow(
                key: ValueKey<String>(pid.id),
                id: pid.id,
                onDelete: () => _store(
                  app,
                  <CustomPID>[
                    for (final CustomPID other
                        in app.settings.session.customPIDs)
                      if (other.id != pid.id) other,
                  ],
                ),
                child: hudRow(
                  onTap: () => _edit(context, pid),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        pid.name,
                        style:
                            HUDFonts.bodyText.copyWith(color: p.textPrimary),
                      ),
                      Text(
                        _detail(pid),
                        style: HUDTheme.console.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            hudRow(
              onTap: () => _edit(context, null),
              child: HUDIconLabel(
                'Add custom PID',
                HUDIcons.plusCircle,
                color: p.accent,
              ),
            ),
          ],
        ),
      ],
    );
  }

  static String _detail(CustomPID pid) {
    final String? header = pid.header;
    return '${header == null ? '' : '$header '}${pid.command}'
        '${pid.enabled ? '' : '  (disabled)'}';
  }
}
