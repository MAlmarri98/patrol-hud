import '../../app/app_scope.dart';
import '../../core/interfaces.dart';
import '../components/hud_list.dart';
import '../components/hud_page.dart';
import '../kit/material.dart';

/// Real adapter or one of the simulated drives.
class DemoScenarioPicker extends StatelessWidget {
  const DemoScenarioPicker({super.key});

  static String title(Scenario scenario) => switch (scenario) {
        Scenario.coldStart => 'Cold start',
        Scenario.idle => 'Idle',
        Scenario.driving => 'Driving',
        Scenario.overheating => 'Overheating',
        Scenario.lowVoltage => 'Low voltage',
        Scenario.disconnection => 'Disconnection',
      };

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    final TransportChoice transport = app.settings.transport;
    void choose(TransportChoice next) =>
        app.settings = app.settings.copyWith(transport: next);

    return HUDNavPage(
      title: 'Data source',
      children: <Widget>[
        HUDListSection(
          children: <Widget>[
            HUDSelectRow(
              'Bluetooth adapter (real car)',
              isSelected: transport is BluetoothTransport,
              action: () => choose(const BluetoothTransport()),
            ),
          ],
        ),
        HUDListSection(
          header: const HUDListHeader('Demo scenarios'),
          footer: const HUDListFooter(
            'Demo uses a simulated adapter. Values are not from a real car '
            'and the dashboard shows a DEMO chip.',
          ),
          children: <Widget>[
            for (final Scenario scenario in Scenario.values)
              HUDSelectRow(
                title(scenario),
                isSelected: transport is DemoTransport &&
                    transport.scenario == scenario,
                action: () => choose(DemoTransport(scenario)),
              ),
          ],
        ),
      ],
    );
  }
}
