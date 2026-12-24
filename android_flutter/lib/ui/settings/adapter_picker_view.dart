import 'dart:async';

import '../../app/app_scope.dart';
import '../../core/interfaces.dart';
import '../components/hud_controls.dart';
import '../components/hud_list.dart';
import '../components/hud_page.dart';
import '../components/hud_spinner.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';

/// Finds and remembers the OBD adapter. Scans while it is on screen.
class AdapterPickerView extends StatefulWidget {
  const AdapterPickerView({super.key});

  @override
  State<AdapterPickerView> createState() => _AdapterPickerViewState();
}

class _AdapterPickerViewState extends State<AdapterPickerView>
    with WidgetsBindingObserver {
  AdapterScanner? _scanner;
  bool _openedSettings = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final AdapterScanner scanner = AppScope.read(context).scanner;
    _scanner = scanner;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(scanner.start());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the system settings: the permission may be there now.
    if (state == AppLifecycleState.resumed && _openedSettings) {
      _openedSettings = false;
      unawaited(_scanner?.start());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_scanner?.stop());
    super.dispose();
  }

  void _choose(DiscoveredAdapter device) {
    final AppController app = AppScope.read(context);
    app.settings = app.settings.copyWith(
      adapter: AdapterRecord(
        id: device.id,
        name: device.name ?? 'OBD adapter',
        kind: device.kind,
      ),
      transport: const BluetoothTransport(),
    );
    _leave();
  }

  void _useDemo() {
    final AppController app = AppScope.read(context);
    app.settings = app.settings
        .copyWith(transport: const DemoTransport(Scenario.driving));
    _leave();
  }

  void _leave() {
    unawaited(_scanner?.stop());
    unawaited(Navigator.of(context).maybePop<void>());
  }

  void _openSettings() {
    _openedSettings = true;
    unawaited(AppScope.read(context).services.system.openAppSettings());
  }

  static String _problemText(
    TransportUnavailable problem, {
    required bool needsLocation,
  }) =>
      switch (problem) {
        TransportUnavailable.bluetoothOff =>
          'Bluetooth is off. Switch it on, then tap Scan.',
        TransportUnavailable.unauthorized when needsLocation =>
          'Location permission is needed to find the adapter: this Android '
              'version asks for it before a Bluetooth scan. Allow it in the '
              'app settings, then come back.',
        TransportUnavailable.unauthorized =>
          'Bluetooth permission is needed to find the adapter. Allow it in '
              'the app settings, then come back.',
        TransportUnavailable.unsupported =>
          'Bluetooth is not available on this phone.',
        TransportUnavailable.noAdapterSelected => 'No adapter selected.',
      };

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    final AdapterScanner scanner = app.scanner;
    return ListenableBuilder(
      listenable: ObservableListenable(scanner),
      builder: (BuildContext context, Widget? child) => _page(app, scanner),
    );
  }

  Widget _page(AppController app, AdapterScanner scanner) {
    final HUDPalette palette = HUDThemeScope.of(context);
    final AdapterRecord? remembered = app.settings.adapter;
    final TransportUnavailable? problem = scanner.problem;
    final bool scanning = scanner.isScanning;
    final List<DiscoveredAdapter> nearby = <DiscoveredAdapter>[
      for (final DiscoveredAdapter a in scanner.adapters)
        if (a.kind == AdapterKind.ble) a,
    ];
    final List<DiscoveredAdapter> paired = <DiscoveredAdapter>[
      for (final DiscoveredAdapter a in scanner.adapters)
        if (a.kind == AdapterKind.classic) a,
    ];

    return HUDNavPage(
      title: 'Adapter',
      trailing: HUDBarButton(
        scanning ? 'Stop' : 'Scan',
        onPressed: () =>
            unawaited(scanning ? scanner.stop() : scanner.start()),
      ),
      children: <Widget>[
        if (problem != null)
          HUDListSection(
            children: <Widget>[
              hudRow(
                child: HUDNote(
                  _problemText(
                    problem,
                    needsLocation: scanner.scanNeedsLocation,
                  ),
                  symbol: HUDIcons.warningFill,
                  tint: palette.warn,
                ),
              ),
              if (problem == TransportUnavailable.unauthorized)
                hudRow(
                  child: HUDSecondaryButton(
                    onPressed: _openSettings,
                    child: const Text('Open app settings'),
                  ),
                ),
            ],
          ),
        if (remembered != null)
          HUDListSection(
            header: const HUDListHeader('Remembered adapter'),
            children: <Widget>[
              hudRow(
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        remembered.name,
                        style: HUDFonts.bodyText
                            .copyWith(color: palette.textPrimary),
                      ),
                    ),
                    const SizedBox(width: 12),
                    HUDSecondaryButton(
                      fillsWidth: false,
                      onPressed: () => app.settings =
                          app.settings.copyWith(forgetAdapter: true),
                      child:
                          const HUDDestructiveLabel('Forget', HUDIcons.trash),
                    ),
                  ],
                ),
              ),
            ],
          ),
        HUDListSection(
          header: Row(
            children: <Widget>[
              const Flexible(child: HUDListHeader('Nearby')),
              if (scanning) ...const <Widget>[
                SizedBox(width: 8),
                HUDSpinner(),
              ],
            ],
          ),
          children: <Widget>[
            if (nearby.isEmpty)
              hudRow(
                child: Text(
                  scanning
                      ? 'Scanning. Plug the adapter in and turn the ignition on.'
                      : 'No devices found.',
                  style:
                      HUDFonts.bodyText.copyWith(color: palette.textSecondary),
                ),
              ),
            if (nearby.isEmpty && scanner.scanNeedsLocation)
              hudRow(
                child: Text(
                  'Location must be on in the phone settings. Without it this '
                  'Android version finds no devices.',
                  style:
                      HUDFonts.bodyText.copyWith(color: palette.textSecondary),
                ),
              ),
            for (final DiscoveredAdapter device in nearby)
              _AdapterRow(device: device, onTap: () => _choose(device)),
          ],
        ),
        HUDListSection(
          header: const HUDListHeader('Paired devices'),
          footer: const HUDListFooter(
            'An adapter that is not in the Nearby list has to be paired in the '
            'phone\'s Bluetooth settings first. The PIN is usually 1234 or 0000.',
          ),
          children: <Widget>[
            if (paired.isEmpty)
              hudRow(
                child: Text(
                  'No paired devices.',
                  style:
                      HUDFonts.bodyText.copyWith(color: palette.textSecondary),
                ),
              ),
            for (final DiscoveredAdapter device in paired)
              _AdapterRow(device: device, onTap: () => _choose(device)),
          ],
        ),
        HUDListSection(
          header: const HUDListHeader('No adapter'),
          children: <Widget>[
            hudRow(
              child: HUDSecondaryButton(
                onPressed: _useDemo,
                child: const HUDIconLabel('Demo', HUDIcons.playFill),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _AdapterRow extends StatelessWidget {
  const _AdapterRow({required this.device, required this.onTap});

  final DiscoveredAdapter device;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final HUDPalette palette = HUDThemeScope.of(context);
    final int? rssi = device.rssi;
    return Semantics(
      button: true,
      hint: 'Remember this adapter and use Bluetooth',
      child: hudRow(
        onTap: onTap,
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    device.name ?? 'Unnamed device',
                    style:
                        HUDFonts.bodyText.copyWith(color: palette.textPrimary),
                  ),
                  if (device.looksLikeOBD) ...<Widget>[
                    const SizedBox(height: 4),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        HUDIcon(
                          HUDIcons.checkmarkCircle,
                          size: 13,
                          color: palette.accent,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            'Looks like an OBD adapter',
                            style: HUDTheme.label
                                .copyWith(color: palette.accent),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            if (rssi != null) ...<Widget>[
              const SizedBox(width: 12),
              Text(
                '$rssi dBm',
                style:
                    HUDTheme.console.copyWith(color: palette.textSecondary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
