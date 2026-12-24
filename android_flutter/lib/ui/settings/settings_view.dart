import 'dart:async';

import '../../app/app_scope.dart';
import '../../core/interfaces.dart';
import '../../core/vehicle/app_settings.dart';
import '../components/hud_controls.dart';
import '../components/hud_form.dart';
import '../components/hud_format.dart';
import '../components/hud_list.dart';
import '../components/hud_page.dart';
import '../custompids/custom_pid_list_view.dart';
import '../dashboard/fuel_range_card.dart';
import '../display_preferences.dart';
import '../engineprofile/engine_profile_view.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import '../layout/gauge_layout_editor.dart';
import '../thresholds/thresholds_view.dart';
import 'adapter_picker_view.dart';
import 'demo_scenario_picker.dart';
import 'licences_view.dart';

/// Set by the CI build from pubspec.yaml.
const String _version =
    String.fromEnvironment('APP_VERSION', defaultValue: '0.2.0');

class SettingsView extends StatefulWidget {
  const SettingsView({super.key});

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  final TextEditingController _liters = TextEditingController();
  final TextEditingController _km = TextEditingController();
  final TextEditingController _tank = TextEditingController();

  @override
  void initState() {
    super.initState();
    final AppSettings settings = AppScope.read(context).settings;
    _liters.text = _plain(settings.fuelCalibrationLiters);
    _km.text = _plain(settings.fuelCalibrationKm);
    _tank.text = _plain(settings.fuelTankCapacityLiters);
  }

  @override
  void dispose() {
    _liters.dispose();
    _km.dispose();
    _tank.dispose();
    super.dispose();
  }

  /// No thousands separator: the text goes back through the parser.
  static String _plain(double value) => hudNumber(value).replaceAll(',', '');

  static void _number(String text, void Function(double value) apply) {
    final double? value = hudParsePositive(text);
    if (value != null && value >= 1) apply(value);
  }

  static String _directionTitle(DashboardOrientationMode mode) =>
      switch (mode) {
        DashboardOrientationMode.automatic => 'Automatic',
        DashboardOrientationMode.upright => 'Upright',
        DashboardOrientationMode.sideways => 'Sideways',
      };

  static String _nightTitle(NightMode mode) => switch (mode) {
        NightMode.auto => 'Auto',
        NightMode.on => 'On',
        NightMode.off => 'Off',
      };

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    final AppSettings settings = app.settings;
    final HUDPalette palette = HUDThemeScope.of(context);
    final HUDDisplayPreferences display = HUDDisplayScope.of(context);
    final TransportChoice transport = settings.transport;
    final AlertSettings alerts = settings.alerts;
    final List<FillUpSample> fillUps = List<FillUpSample>.of(settings.fillUps)
      ..sort((FillUpSample a, FillUpSample b) => b.date.compareTo(a.date));

    Widget text(String value) => hudRow(
          child: Text(
            value,
            style: HUDFonts.footnote.copyWith(color: palette.textSecondary),
          ),
        );

    return HUDNavPage(
      title: 'Settings',
      large: true,
      children: <Widget>[
        HUDListSection(
          header: const HUDListHeader('Data source'),
          children: <Widget>[
            HUDNavRow(
              onTap: () =>
                  unawaited(hudPush(context, const DemoScenarioPicker())),
              child: HUDValueRow(
                'Mode',
                switch (transport) {
                  DemoTransport(:final Scenario scenario) =>
                    'Demo: ${DemoScenarioPicker.title(scenario)}',
                  BluetoothTransport() => 'Bluetooth',
                },
              ),
            ),
            HUDNavRow(
              onTap: () =>
                  unawaited(hudPush(context, const AdapterPickerView())),
              child: const HUDRowLabel(
                'Bluetooth adapter',
                HUDIcons.radioWaves,
              ),
            ),
          ],
        ),
        HUDListSection(
          footer: const HUDListFooter(
            'The app finds the protocol itself: Nissan Consult II first, then '
            'standard OBD-II. It remembers the one that answered. The E63 uses '
            'standard OBD-II only. Consult II runs on the Dashboard; '
            'Diagnostics > Nissan Consult II live is a read-only live view.',
          ),
          children: <Widget>[
            HUDPickerRow<VehicleProtocol>(
              'Vehicle protocol',
              value: settings.vehicleProtocol,
              options: <(VehicleProtocol, String)>[
                for (final VehicleProtocol protocol in VehicleProtocol.values)
                  (protocol, protocol.displayName),
              ],
              onChanged: (VehicleProtocol value) => app.settings =
                  app.settings.copyWith(vehicleProtocol: value),
            ),
          ],
        ),
        HUDListSection(
          header: const HUDListHeader('Alerts'),
          footer: const HUDListFooter(
            'Defaults are generic, not Nissan specifications. Adjust for your '
            'vehicle.',
          ),
          children: <Widget>[
            HUDNavRow(
              onTap: () => unawaited(
                hudPush(context, const ThresholdsView()),
              ),
              child: const HUDRowLabel('Thresholds', HUDIcons.sliders),
            ),
            HUDStepperRow(
              'Consecutive samples: ${alerts.consecutiveSamples}',
              value: alerts.consecutiveSamples,
              min: 2,
              max: 10,
              onChanged: (int value) => app.settings = app.settings.copyWith(
                alerts: AlertSettings(
                  rules: alerts.rules,
                  consecutiveSamples: value,
                  renotifyAfter: alerts.renotifyAfter,
                ),
              ),
            ),
          ],
        ),
        HUDListSection(
          header: const HUDListHeader('Display'),
          footer: const HUDListFooter(
            'Screen direction applies to the Dashboard. Automatic follows the '
            'phone. Upright and Sideways stay fixed, even with auto-rotate '
            'off. If Automatic does not turn, turn on auto-rotate in quick '
            'settings.\n\nNight mode: Auto acts as Off on Android, because '
            'the app does not read the screen brightness. Choose On for '
            'night driving.',
          ),
          children: <Widget>[
            HUDPickerRow<DashboardOrientationMode>(
              'Screen direction',
              value: settings.dashboardOrientation.mode,
              options: <(DashboardOrientationMode, String)>[
                for (final DashboardOrientationMode mode
                    in DashboardOrientationMode.values)
                  (mode, _directionTitle(mode)),
              ],
              onChanged: app.orientation.choose,
            ),
            if (settings.dashboardOrientation.mode ==
                DashboardOrientationMode.sideways)
              hudRow(
                onTap: app.orientation.turnRound,
                child: const HUDRowLabel(
                  'Turn the other way round',
                  HUDIcons.rotateRight,
                ),
              ),
            HUDPickerRow<NightMode>(
              'Night mode',
              value: settings.nightMode,
              options: <(NightMode, String)>[
                for (final NightMode mode in NightMode.values)
                  (mode, _nightTitle(mode)),
              ],
              onChanged: (NightMode value) =>
                  app.settings = app.settings.copyWith(nightMode: value),
            ),
            hudRow(child: _DimmingControl(display: display)),
            HUDToggleRow(
              'High contrast',
              value: display.highContrast,
              onChanged: (bool value) => display.highContrast = value,
            ),
            HUDToggleRow(
              'Keep screen awake while driving',
              value: settings.keepAwake,
              onChanged: (bool value) =>
                  app.settings = app.settings.copyWith(keepAwake: value),
            ),
          ],
        ),
        HUDListSection(
          header: const HUDListHeader('Speed limit warning'),
          footer: const HUDListFooter(
            'Speed limits come from OpenStreetMap and may be missing or wrong. '
            'Verify with road signs.\n'
            'Speed limits \u00A9 OpenStreetMap contributors (ODbL).',
          ),
          children: <Widget>[
            HUDToggleRow(
              'Speed limit warning',
              value: settings.speedLimitWarningEnabled,
              onChanged: (bool value) => app.settings =
                  app.settings.copyWith(speedLimitWarningEnabled: value),
            ),
            HUDPickerRow<int>(
              'Tolerance',
              value: settings.speedLimitToleranceKmh,
              enabled: settings.speedLimitWarningEnabled,
              options: <(int, String)>[
                for (final int option in AppSettings.speedLimitToleranceOptions)
                  (option, '$option km/h'),
              ],
              onChanged: (int value) => app.settings =
                  app.settings.copyWith(speedLimitToleranceKmh: value),
            ),
          ],
        ),
        HUDListSection(
          header: const HUDListHeader('Fuel economy calibration'),
          footer: const HUDListFooter(
            'Fuel economy is approximate. It is estimated from injector pulse '
            'width (airflow as fallback), then scaled so your long-term '
            'average matches this fill-up and the recorded ones below (after '
            '20 km of driving). Reset learning forgets the collected data.',
          ),
          children: <Widget>[
            hudRow(
              child: HUDFieldRow(
                'Fill-up fuel (L)',
                field: HUDNumberField(
                  controller: _liters,
                  placeholder: '125',
                  onChanged: (String value) => _number(
                    value,
                    (double v) => app.settings =
                        app.settings.copyWith(fuelCalibrationLiters: v),
                  ),
                ),
              ),
            ),
            hudRow(
              child: HUDFieldRow(
                'Typical range (km)',
                field: HUDNumberField(
                  controller: _km,
                  placeholder: '620',
                  onChanged: (String value) => _number(
                    value,
                    (double v) => app.settings =
                        app.settings.copyWith(fuelCalibrationKm: v),
                  ),
                ),
              ),
            ),
            hudRow(
              onTap: app.resetFuelLearning,
              child: const HUDDestructiveLabel(
                'Reset learning',
                HUDIcons.arrowCounterclockwise,
              ),
            ),
          ],
        ),
        HUDListSection(
          header: const HUDListHeader('Fuel range and fill-ups'),
          footer: const HUDListFooter(
            'Each full refuel after the first adds a fill-up here (liters '
            'added and km since the previous full tank). They are averaged '
            'with the calibration fill-up above. Results outside 5 to 50 '
            'L/100 km are skipped. Swipe to delete.',
          ),
          children: <Widget>[
            hudRow(
              child: HUDFieldRow(
                'Tank capacity (L)',
                field: HUDNumberField(
                  controller: _tank,
                  placeholder: '125',
                  onChanged: (String value) => _number(
                    value,
                    (double v) => app.settings =
                        app.settings.copyWith(fuelTankCapacityLiters: v),
                  ),
                ),
              ),
            ),
            hudRow(
              child: HUDSecondaryButton(
                onPressed: () => unawaited(
                  hudSheet(context, const RefuelSheet(), heightFactor: 0.6),
                ),
                child: const HUDIconLabel('Refuel', HUDIcons.fuelPumpFill),
              ),
            ),
            for (final FillUpSample sample in fillUps)
              Dismissible(
                key: ValueKey<String>(sample.id),
                direction: DismissDirection.endToStart,
                background: Container(
                  color: palette.critFill,
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: const HUDIcon(
                    HUDIcons.trash,
                    size: 18,
                    color: Color(0xFFFFFFFF),
                  ),
                ),
                onDismissed: (_) => app.settings = app.settings.copyWith(
                  fillUps: <FillUpSample>[
                    for (final FillUpSample other in app.settings.fillUps)
                      if (other.id != sample.id) other,
                  ],
                ),
                child: hudRow(
                  child: HUDValueRow(
                    hudDate(sample.date),
                    '${sample.liters.toStringAsFixed(1)} L / '
                    '${sample.km.toStringAsFixed(0)} km = '
                    '${sample.litersPer100.toStringAsFixed(1)} L/100',
                  ),
                ),
              ),
          ],
        ),
        HUDListSection(
          header: const HUDListHeader('Vehicle'),
          children: <Widget>[
            HUDNavRow(
              onTap: () =>
                  unawaited(hudPush(context, const EngineProfileView())),
              child: HUDValueRow('Engine profile', settings.engine.name),
            ),
            HUDNavRow(
              onTap: () =>
                  unawaited(hudPush(context, const GaugeLayoutEditor())),
              child: const HUDRowLabel('Gauge layout', HUDIcons.grid),
            ),
            HUDNavRow(
              onTap: () => unawaited(
                hudPush(context, const CustomPIDListView()),
              ),
              child: const HUDRowLabel('Custom PIDs', HUDIcons.function),
            ),
          ],
        ),
        HUDListSection(
          header: const HUDListHeader('About'),
          children: <Widget>[
            hudRow(child: const HUDValueRow('App', 'PATROL HUD')),
            hudRow(child: const HUDValueRow('Version', _version)),
            text(
              'Read-only OBD-II. Nothing is written to the car. No accounts or '
              'analytics. UAE speed limits are built in; the only network use '
              'is the optional speed limit lookup outside that data.',
            ),
            text('Speed limits \u00A9 OpenStreetMap contributors (ODbL).'),
            HUDNavRow(
              onTap: () => unawaited(hudPush(context, const LicencesView())),
              child: const HUDRowLabel('Licences', HUDIcons.info),
            ),
          ],
        ),
      ],
    );
  }
}

class _DimmingControl extends StatelessWidget {
  const _DimmingControl({required this.display});

  final HUDDisplayPreferences display;

  @override
  Widget build(BuildContext context) {
    final HUDPalette palette = HUDThemeScope.of(context);
    const double low = HUDDisplayPreferences.minimumDim;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          // The small term keeps 0.7 from showing as 30.000000000000004 or 29.
          'Dimming: ${((1 - display.dim) * 100 + 0.0001).truncate()}%',
          style: HUDFonts.bodyText.copyWith(color: palette.textPrimary),
        ),
        SliderTheme(
          data: SliderThemeData(
            trackHeight: 4,
            activeTrackColor: palette.accent,
            inactiveTrackColor: palette.segOff,
            thumbColor: const Color(0xFFFFFFFF),
            overlayShape: SliderComponentShape.noOverlay,
          ),
          child: SizedBox(
            height: 44,
            child: Semantics(
              label: 'Brightness',
              child: Slider(
                min: low,
                value: display.dim.clamp(low, 1.0).toDouble(),
                semanticFormatterCallback: (double value) =>
                    '${(value * 100).round()} percent',
                onChanged: (double value) => display.dim = value,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
