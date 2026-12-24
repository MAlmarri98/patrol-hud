import 'dart:async';

import 'package:flutter/services.dart';

import '../app/app_scope.dart';
import '../app/services/screen_channel.dart';
import '../core/interfaces.dart';
import 'app_tab.dart';
import 'components/hud_page.dart';
import 'dashboard/dashboard_view.dart';
import 'diagnostics/diagnostics_view.dart';
import 'display_preferences.dart';
import 'faults/fault_codes_view.dart';
import 'kit/hud_fonts.dart';
import 'kit/hud_icons.dart';
import 'kit/hud_theme.dart';
import 'kit/material.dart';
import 'settings/settings_view.dart';
import 'trips/trip_list_view.dart';

/// The app under [AppScope]: theme, dimming and the five tabs.
class RootView extends StatefulWidget {
  const RootView({super.key});

  @override
  State<RootView> createState() => _RootViewState();
}

class _RootViewState extends State<RootView> with WidgetsBindingObserver {
  HUDDisplayPreferences? _display;
  AppController? _app;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final AppController app = AppScope.read(context);
    _app = app;
    _display = HUDDisplayPreferences(app.preferences);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _app?.setForeground(true);
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _app?.setForeground(false);
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _display?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final HUDDisplayPreferences? display = _display;
    if (display == null) return const SizedBox.shrink();
    const HUDPalette base = HUDPalette.standard;
    return MaterialApp(
      title: 'PATROL HUD',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        fontFamily: 'Inter',
        scaffoldBackgroundColor: base.bg,
        splashFactory: NoSplash.splashFactory,
        colorScheme: ColorScheme.dark(
          primary: base.accent,
          onPrimary: base.onAccent,
          surface: base.surface,
          onSurface: base.textPrimary,
        ),
      ),
      builder: (BuildContext context, Widget? child) => HUDDisplayScope(
        preferences: display,
        child: _Themed(child: child ?? const SizedBox.shrink()),
      ),
      home: const _TabShell(),
    );
  }
}

/// Palette and dimming for everything, sheets included.
class _Themed extends StatelessWidget {
  const _Themed({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final HUDDisplayPreferences display = HUDDisplayScope.of(context);
    final NightMode night = AppScope.of(context).settings.nightMode;
    final HUDPalette palette = HUDPalette.make(
      // Automatic needs the screen brightness, which this version does not read.
      night: night == NightMode.on,
      highContrast:
          display.highContrast || MediaQuery.highContrastOf(context),
      reduceTransparency: false,
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: const Color(0x00000000),
        systemNavigationBarColor: palette.surfaceHi,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: HUDThemeScope(
        palette: palette,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            child,
            if (display.dim < 1)
              IgnorePointer(
                child: ColoredBox(
                  color: const Color(0xFF000000)
                      .withValues(alpha: 1 - display.dim),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TabShell extends StatefulWidget {
  const _TabShell();

  @override
  State<_TabShell> createState() => _TabShellState();
}

class _TabShellState extends State<_TabShell> {
  final Map<AppTab, GlobalKey<NavigatorState>> _navigators =
      <AppTab, GlobalKey<NavigatorState>>{
    for (final AppTab tab in AppTab.values) tab: GlobalKey<NavigatorState>(),
  };
  final Set<AppTab> _opened = <AppTab>{AppTab.dashboard};
  AppTab _tab = AppTab.dashboard;
  bool? _barsHidden;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      AppScope.read(context)
          .orientation
          .setDashboardActive(_tab == AppTab.dashboard);
    });
  }

  /// The sideways dashboard uses the whole screen.
  void _hideSystemBars(bool hidden) {
    if (hidden == _barsHidden) return;
    final bool first = _barsHidden == null;
    _barsHidden = hidden;
    if (first && !hidden) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        SystemChrome.setEnabledSystemUIMode(
          hidden ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
        ),
      );
    });
  }

  void _open(AppTab tab) {
    if (tab == _tab) {
      _navigators[tab]
          ?.currentState
          ?.popUntil((Route<Object?> route) => route.isFirst);
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _tab = tab;
      _opened.add(tab);
    });
    AppScope.read(context)
        .orientation
        .setDashboardActive(tab == AppTab.dashboard);
  }

  Future<void> _back() async {
    final bool handled =
        await _navigators[_tab]?.currentState?.maybePop<Object?>() ?? false;
    // Closing the app would end the connection.
    if (!handled) await ScreenChannel.moveToBack();
  }

  Widget _root(AppTab tab) => switch (tab) {
        AppTab.dashboard => DashboardView(openTab: _open),
        AppTab.trips => const TripListView(),
        AppTab.faults => const FaultCodesView(),
        AppTab.diagnostics => const DiagnosticsView(),
        AppTab.settings => const SettingsView(),
      };

  Widget _page(AppTab tab) {
    if (!_opened.contains(tab)) return const SizedBox.shrink();
    final bool active = tab == _tab;
    return HUDTabScope(
      isActive: active,
      child: TickerMode(
        enabled: active,
        child: Navigator(
          key: _navigators[tab],
          onGenerateRoute: (RouteSettings settings) => PageRouteBuilder<void>(
            settings: settings,
            pageBuilder: (BuildContext context, Animation<double> animation,
                    Animation<double> secondary) =>
                _root(tab),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final HUDPalette palette = HUDThemeScope.of(context);
    final bool sideways =
        _tab == AppTab.dashboard && dashboardIsSideways(context);
    _hideSystemBars(sideways);
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) unawaited(_back());
      },
      child: Scaffold(
        backgroundColor: palette.bg,
        // A keyboard in a sheet must not squeeze the dashboard.
        resizeToAvoidBottomInset: _tab != AppTab.dashboard,
        body: IndexedStack(
          index: _tab.index,
          sizing: StackFit.expand,
          children: <Widget>[for (final AppTab tab in AppTab.values) _page(tab)],
        ),
        bottomNavigationBar:
            sideways ? null : _TabBar(selected: _tab, onSelect: _open),
      ),
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.selected, required this.onSelect});

  final AppTab selected;
  final ValueChanged<AppTab> onSelect;

  static (String, HUDIcons) _item(AppTab tab) => switch (tab) {
        AppTab.dashboard => ('Dashboard', HUDIcons.gauge),
        AppTab.trips => ('Trips', HUDIcons.roadLanes),
        AppTab.faults => ('Faults', HUDIcons.warning),
        AppTab.diagnostics => ('Diagnostics', HUDIcons.waveform),
        AppTab.settings => ('Settings', HUDIcons.gearshape),
      };

  Widget _button(HUDPalette palette, AppTab tab) {
    final (String title, HUDIcons symbol) = _item(tab);
    final Color color =
        tab == selected ? palette.accent : palette.textSecondary;
    return Semantics(
      button: true,
      selected: tab == selected,
      label: title,
      excludeSemantics: true,
      onTap: () => onSelect(tab),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onSelect(tab),
        child: SizedBox(
          height: 52,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              HUDIcon(symbol, size: 24, color: color),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  title,
                  maxLines: 1,
                  textScaler: TextScaler.noScaling,
                  style: HUDFonts.text(10, FontWeight.w500)
                      .copyWith(color: color),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final HUDPalette palette = HUDThemeScope.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.surfaceHi,
        border: Border(top: BorderSide(color: palette.hairline, width: 0.5)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: <Widget>[
            for (final AppTab tab in AppTab.values)
              Expanded(child: _button(palette, tab)),
          ],
        ),
      ),
    );
  }
}
