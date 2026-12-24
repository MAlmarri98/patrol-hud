// The model behind every screen (Swift: AppModel.swift).
//
// Android additions, asked for by the client:
//  - A Bluetooth session finds the protocol by itself: Nissan Consult II first, then standard
//    OBD-II (the other way round when standard OBD-II worked before or was chosen by hand).
//  - A car that answers nothing ends the session with a clear message in diagnostics.lastError.
//  - The log keeps the raw traffic of both sessions; a VIN is never written into it.

import 'dart:async';
import 'dart:io' show Directory;

import 'package:flutter/foundation.dart';

import '../core/elm/consult_ii_live.dart';
import '../core/elm/consult_ii_metrics.dart';
import '../core/elm/obd_session.dart';
import '../core/interfaces.dart';
import '../core/pid/core_types.dart';
import '../core/sim/simulated_elm327.dart';
import '../core/vehicle/acceleration_test.dart';
import '../core/vehicle/alerts.dart';
import '../core/vehicle/app_settings.dart';
import '../core/vehicle/dashboard_poll_planner.dart';
import '../core/vehicle/fuel_economy.dart';
import '../core/vehicle/fuel_tank.dart';
import '../core/vehicle/layout_repair.dart';
import '../core/vehicle/trips.dart';
import '../core/vehicle/vehicle_snapshot.dart';
import 'app_model_pages.dart';
import 'logging_transport.dart';
import 'services/acceleration_gps.dart';
import 'services/orientation_controller.dart';
import 'services/phone_sensors.dart';
import 'session_log.dart';
import 'speed_limit/speed_limit_service.dart';

enum _Protocol { consult, standard }

/// One press of Start, over all protocols it tries.
class _Run {
  _Run(this.attempts);

  final List<_Protocol> attempts;
  final CancelToken cancel = CancelToken();
  int index = 0;
  int silentRounds = 0;
  bool live = false;

  bool get hasNext => index + 1 < attempts.length;
}

sealed class _Active {
  Future<void> stop();
}

class _ObdActive extends _Active {
  _ObdActive(this.session, {this.simulator});

  final OBDSession session;
  final SimulatedELM327? simulator;

  @override
  Future<void> stop() => session.stop();
}

class _ConsultActive extends _Active {
  _ConsultActive(this.session, this.transport);

  final ConsultIISession session;
  final LoggingTransport transport;

  @override
  Future<void> stop() => session.stop();
}

class AppModel extends ChangeNotifier implements AppController {
  AppModel(this.services, {required AppSettings settings})
      : _settings = settings.reconcilingLayout(),
        _time = services.time {
    _fuelTank = _settings.fuelTank;
    _alerts = AlertEngine(settings: _settings.alerts);
    _snapshot = VehicleSnapshot(updated: _time.now());
    _speedLimit = SpeedLimitService(
      location: services.location,
      time: services.time,
      httpPost: services.httpPost,
      cacheDirectory: Directory('${services.folders.cache}/SpeedLimitRoads'),
      bundledSpeedLimits: services.bundledSpeedLimits,
    );
    _accelerationGps = AccelerationGps(location: services.location);
    _phone = PhoneSensors(
      motion: services.motion,
      location: services.location,
      compass: services.compass,
      preferences: services.preferences,
      time: services.time,
    );
    _phone.setOrientation(_mount(services.rotation.actual));
    _rotationChanges = services.rotation.changes.listen(
      (ScreenOrientation value) => _phone.setOrientation(_mount(value)),
    );
    orientation = OrientationController(
      rotation: services.rotation,
      time: services.time,
      read: () => _settings.dashboardOrientation,
      write: (DashboardOrientation value) =>
          this.settings = _settings.copyWith(dashboardOrientation: value),
    );
    _pages = DashboardPagesModel(_PagesHost(this));
    _pages.trackHistory();
    if (_settings != settings) _save();
  }

  static MountOrientation _mount(ScreenOrientation value) => switch (value.side) {
        null => MountOrientation.portrait,
        ScreenSide.left => MountOrientation.landscapeLeft,
        ScreenSide.right => MountOrientation.landscapeRight,
      };

  static const Duration _tickInterval = Duration(milliseconds: 500);
  static const Duration _notifyInterval = Duration(milliseconds: 50);
  static const double _fuelSaveSeconds = 30;
  static const int _maxSilentRounds = 3;
  static const int _injectorPulseID = 0x1206;

  @override
  final AppServices services;
  late final SpeedLimitService _speedLimit;
  late final PhoneSensors _phone;
  late final StreamSubscription<ScreenOrientation> _rotationChanges;
  @override
  SpeedLimitController get speedLimit => _speedLimit;
  @override
  PhoneSensorsController get phone => _phone;
  @override
  late final OrientationController orientation;

  final TimeSource _time;
  final CancelToken _life = CancelToken();
  final List<StreamSubscription<Object?>> _subscriptions = <StreamSubscription<Object?>>[];

  AppSettings _settings;
  late AlertEngine _alerts;
  late final DashboardPagesModel _pages;
  final SessionLog _log = SessionLog();

  VehicleStateReducer _reducer = VehicleStateReducer();
  FuelTracker _fuel = FuelTracker();
  TripRecorder _trips = TripRecorder();
  late FuelTank _fuelTank;
  late VehicleSnapshot _snapshot;
  SessionState _sessionState = const SessionIdle();
  Diagnostics _diagnostics = const Diagnostics();
  DateTime? _tripStartedAt;
  DateTime? _lastFuelSave;
  EngineStatus _lastEngine = EngineStatus.unknown;

  _Run? _run;
  _Active? _active;
  Future<void>? _pendingStop;
  int _diagnosticsOwners = 0;
  bool _foreground = true;
  bool _awake = false;
  bool _permissionAsked = false;

  /// Standard OBD-II was chosen by hand in this run of the app.
  bool _standardFirst = false;

  Set<int> _refusedConsultIDs = const <int>{};
  double? _consultRequestRate;
  ConsultPollPlan? _consultPlan;
  int _ticks = 0;
  bool _notifyPending = false;
  bool _disposed = false;
  late final AccelerationGps _accelerationGps;
  AccelerationTest? _acceleration;

  /// RPM is not read during an acceleration test, so an unknown engine state keeps the last one.
  DateTime? _engineHoldUntil;
  List<AccelerationRun> _accelerationHistory = const <AccelerationRun>[];

  // State

  @override
  VehicleSnapshot get snapshot => _snapshot;
  @override
  FuelView get fuel => _fuel;
  @override
  FuelTank get fuelTank => _fuelTank;
  @override
  SessionState get sessionState => _sessionState;
  @override
  Diagnostics get diagnostics => _diagnostics;
  @override
  List<LogEntry> get log => _log.entries;
  @override
  DateTime? get tripStartedAt => _tripStartedAt;
  @override
  bool get hasSession => _run != null;
  @override
  bool get isConsultSession => _active is _ConsultActive;
  @override
  bool get canStartNormalSession =>
      _settings.allowsNormalSession(diagnosticsOwnsAdapter: diagnosticsOwnsAdapter);
  @override
  AdapterScanner get scanner => services.scanner;
  @override
  TripStore get trips => services.trips;
  @override
  PreferenceStorage get preferences => services.preferences;

  bool get _isPolling => _sessionState is SessionPolling;

  /// Horsepower and fuel are Patrol estimates from the Consult II airflow. On standard OBD-II they
  /// have no checked basis there, so they are left out. The Mercedes profile stays as on the iPhone.
  bool get _derivedAllowed =>
      _settings.vehicleProtocol == VehicleProtocol.mercedesE63W213 ||
      (_run == null && _settings.vehicleProtocol == VehicleProtocol.nissanConsultII) ||
      ConsultIIMetrics.estimatesValid(
        isDemo: _reducer.isDemo,
        consultRunning: _active is _ConsultActive,
      );

  // Settings

  @override
  AppSettings get settings => _settings;

  @override
  set settings(AppSettings value) {
    final AppSettings old = _settings;
    final AppSettings adjusted = value.reconcilingLayout(from: old);
    if (adjusted == old) return;
    _settings = adjusted;
    if (adjusted.vehicleProtocol != old.vehicleProtocol) {
      _standardFirst = adjusted.vehicleProtocol == VehicleProtocol.standardOBD2;
    }
    _settingsDidChange(old, adjusted);
    _notifyNow();
  }

  void _settingsDidChange(AppSettings old, AppSettings now) {
    _save();
    if (now.alerts != old.alerts) {
      final List<AlertTransition> transitions = _alerts.update(settings: now.alerts);
      services.notifications.configure(cooldown: now.alerts.renotifyAfter);
      _publish(transitions);
    }
    if (now.session.customPIDs != old.session.customPIDs) {
      _reducer.update(customPIDs: now.session.customPIDs);
    }
    final _Active? active = _active;
    if (now.session != old.session && active is _ObdActive) {
      active.session.update(_sessionSettings(now));
    }
    if (now.keepAwake != old.keepAwake) _updateScreenAwake();
    if (now.extraPages != old.extraPages) _pages.trackHistory();
    if (now.layout != old.layout ||
        now.alerts.rules != old.alerts.rules ||
        now.extraPages != old.extraPages) {
      if (active is _ConsultActive) _applyPollPlan();
    }

    if (_run == null) return;
    if (!canStartNormalSession) {
      _beginStop();
      return;
    }
    final TransportChoice transport = now.transport;
    final bool bluetooth = transport is BluetoothTransport;
    final bool restart = transport != old.transport ||
        (bluetooth && now.adapter?.id != old.adapter?.id) ||
        now.usesConsultSession != old.usesConsultSession ||
        (bluetooth && now.vehicleProtocol != old.vehicleProtocol);
    if (!restart) return;
    final SimulatedELM327? simulator = active is _ObdActive ? active.simulator : null;
    if (simulator != null && transport is DemoTransport) {
      simulator.setScenario(transport.scenario);
      return;
    }
    _beginStop();
    startSession();
  }

  static SessionSettings _sessionSettings(AppSettings settings) {
    final OBDProtocol? preferred = settings.vehicleProtocol.preferredELMProtocol;
    return settings.session.copyWith(preferredProtocol: preferred, clearPreferred: preferred == null);
  }

  /// Changes settings the session itself produced: saved, but nothing restarts.
  void _store(AppSettings value) {
    if (value == _settings) return;
    _settings = value;
    _save();
  }

  void _save() => _background(services.settings.save(_settings), 'Could not save settings');

  /// Runs work nobody waits for; an error goes to the log.
  void _background(Future<void> work, String failure) {
    unawaited(work.then<void>((_) {}, onError: (Object error) {
      if (!_disposed) _note(LogCategory.session, '$failure: $error', level: LogLevel.error);
    }));
  }

  // Session

  @override
  void startSession() {
    if (_run != null || _disposed) return;
    if (!canStartNormalSession) {
      _note(LogCategory.session, 'Session not started: a diagnostics screen is using the adapter');
      return;
    }
    final bool demo = _settings.transport is DemoTransport;
    final _Run run = _Run(demo ? const <_Protocol>[_Protocol.standard] : _attemptOrder());
    _run = run;
    _log.beginSession();
    _fuel = FuelTracker(totals: _settings.fuelTotals);
    _fuelTank = _settings.fuelTank;
    _trips = TripRecorder();
    _tripStartedAt = null;
    _alerts = AlertEngine(settings: _settings.alerts);
    _lastEngine = EngineStatus.unknown;
    _ticks = 0;
    _diagnostics = const Diagnostics();
    _pages.markGapAll();
    _prepareReducer(isDemo: demo, holdsLastValue: false);
    _phone.isDemo = demo;
    _engineHoldUntil = null;
    services.notifications.configure(cooldown: _settings.alerts.renotifyAfter);
    if (!demo) {
      if (!_permissionAsked) {
        _permissionAsked = true;
        _background(services.notifications.requestPermission(), 'Notification permission');
      }
      _background(services.background.start(), 'Background service');
    }
    _setState(const SessionConnecting());
    unawaited(_tickLoop(run.cancel));
    unawaited(_open(run));
    _notifyNow();
  }

  List<_Protocol> _attemptOrder() {
    switch (_settings.vehicleProtocol) {
      case VehicleProtocol.mercedesE63W213:
        return const <_Protocol>[_Protocol.standard];
      case VehicleProtocol.nissanConsultII:
        return const <_Protocol>[_Protocol.consult, _Protocol.standard];
      case VehicleProtocol.standardOBD2:
        return _standardFirst || _settings.session.rememberedProtocol != null
            ? const <_Protocol>[_Protocol.standard, _Protocol.consult]
            : const <_Protocol>[_Protocol.consult, _Protocol.standard];
    }
  }

  void _prepareReducer({required bool isDemo, required bool holdsLastValue}) {
    _reducer = VehicleStateReducer()
      ..isDemo = isDemo
      ..holdsLastValue = holdsLastValue
      ..update(customPIDs: _settings.session.customPIDs)
      ..apply(StateEvent(_sessionState));
    _refusedConsultIDs = const <int>{};
    _consultRequestRate = null;
    _consultPlan = null;
  }

  /// Opens the current attempt, after the previous link was closed.
  Future<void> _open(_Run run) async {
    final Future<void>? pending = _pendingStop;
    if (pending != null) await pending;
    if (!identical(_run, run)) return;
    run.silentRounds = 0;
    try {
      final TransportChoice transport = _settings.transport;
      switch (transport) {
        case DemoTransport(:final Scenario scenario):
          final SimulatedELM327 simulator = SimulatedELM327(scenario: scenario, time: _time);
          _note(LogCategory.session, 'Demo session started (${scenario.name})');
          _startOBD(run, simulator, simulator: simulator);
        case BluetoothTransport():
          final OBDTransport link =
              services.transports.create(_settings.adapter, onResolved: _adapterResolved);
          switch (run.attempts[run.index]) {
            case _Protocol.consult:
              _startConsult(run, link);
            case _Protocol.standard:
              _note(LogCategory.session, 'Bluetooth session started (standard OBD-II)');
              _startOBD(run, link);
          }
      }
    } on Object catch (error) {
      _failRun(run, '$error');
    }
  }

  void _startOBD(_Run run, OBDTransport transport, {SimulatedELM327? simulator}) {
    _prepareReducer(isDemo: simulator != null, holdsLastValue: false);
    final LiveOBDSession session = LiveOBDSession(
      transport: transport,
      settings: _sessionSettings(_settings),
      time: _time,
    );
    _active = _ObdActive(session, simulator: simulator);
    _subscriptions.add(session.events.listen((SessionEvent event) {
      if (identical(_run, run)) _handleSessionEvent(run, event);
    }));
    session.start();
  }

  void _startConsult(_Run run, OBDTransport link) {
    _prepareReducer(isDemo: false, holdsLastValue: true);
    final LoggingTransport transport = LoggingTransport(
      link,
      onLine: (String line) => _note(LogCategory.elm, line, level: LogLevel.debug),
    );
    final ConsultPollPlan plan = _currentConsultPlan();
    final ConsultIISession session = ConsultIISession(
      transport: transport,
      time: _time,
      fastIDs: plan.fast,
      slowIDs: plan.slow,
      onceIDs: const <int>[],
    );
    _active = _ConsultActive(session, transport);
    _applyPollPlan();
    _note(LogCategory.session, 'Consult II session started (read-only)');
    _handle(DiagnosticsEvent(_consultDiagnostics()));
    final Map<int, DateTime> lastSeen = <int, DateTime>{};
    _subscriptions
      ..add(session.updates.listen((List<ConsultIIRow> rows) {
        if (!identical(_run, run)) return;
        for (final Sample sample in ConsultIIMetrics.samples(rows, lastSeen: lastSeen)) {
          _handle(SampleEvent(sample));
        }
      }))
      ..add(session.stateStream.listen((ConsultIIState state) {
        if (identical(_run, run)) _handleConsultState(run, transport, state);
      }));
    session.start();
  }

  Diagnostics _consultDiagnostics({String? lastError}) => Diagnostics(
        adapterName: _settings.adapter?.name,
        protocolDescription: ConsultIIMetrics.protocolDescription,
        supported: <PID>{for (final int code in ConsultIIMetrics.supported.allCodes) PID(1, code)},
        lastError: lastError,
      );

  void _handleConsultState(_Run run, LoggingTransport transport, ConsultIIState state) {
    switch (state) {
      case ConsultIdle():
        return; // Only after a stop, which has its own path.
      case ConsultFailed(:final String why):
        if (run.live || !transport.hasReceived) {
          _failRun(run, why, consult: true);
        } else {
          _attemptFailed(run, why);
        }
      case ConsultConnecting():
        _handle(StateEvent(ConsultIIMetrics.sessionState(state)));
      case ConsultRunning():
        run.live = true;
        _note(LogCategory.session, 'protocol found: ${ConsultIIMetrics.protocolDescription}');
        _adoptProtocol(VehicleProtocol.nissanConsultII);
        _handle(StateEvent(ConsultIIMetrics.sessionState(state)));
    }
  }

  void _handleSessionEvent(_Run run, SessionEvent event) {
    if (event is StateEvent && !_reducer.isDemo) {
      final SessionState state = event.state;
      if (state is SessionPolling && !run.live) {
        run.live = true;
        _adoptProtocol(VehicleProtocol.standardOBD2);
      } else if (state is SessionWaitingForECU && !run.live) {
        run.silentRounds += 1;
        if (run.silentRounds >= _maxSilentRounds) {
          _attemptFailed(run, _diagnostics.lastError ?? 'no answer on standard OBD-II');
          return;
        }
      }
    }
    _handle(event);
  }

  /// The adapter works but the car did not answer on this protocol.
  void _attemptFailed(_Run run, String why) {
    if (!run.hasNext) {
      _failRun(run, _noAnswerText(run));
      return;
    }
    final String next =
        run.attempts[run.index + 1] == _Protocol.consult ? 'Nissan Consult II' : 'standard OBD-II';
    _note(LogCategory.session, 'No answer ($why). Trying $next',
        level: LogLevel.warning);
    run.index += 1;
    _detach();
    _setState(const SessionNegotiating());
    unawaited(_open(run));
    _changed();
  }

  static String _noAnswerText(_Run run) {
    final String tried =
        run.attempts.length > 1 ? 'Nissan Consult II or standard OBD-II' : 'standard OBD-II';
    return 'The car did not answer on $tried. Turn the ignition on, check that the adapter is '
        'fully plugged in, then press Start.';
  }

  /// Ends the session and keeps the reason on screen.
  void _failRun(_Run run, String why, {bool consult = false}) {
    if (!identical(_run, run)) return;
    final String? name = _settings.adapter?.name;
    _note(LogCategory.session, consult ? 'Consult II session failed: $why' : 'Session failed: $why',
        level: LogLevel.error);
    _beginStop();
    _diagnostics = Diagnostics(
      adapterName: name,
      protocolDescription: consult ? ConsultIIMetrics.protocolDescription : null,
      lastError: _log.masked(why),
    );
    _notifyNow();
  }

  /// Keeps what was found, with its own dashboard layout. Nothing restarts.
  void _adoptProtocol(VehicleProtocol found) {
    final AppSettings old = _settings;
    if (old.vehicleProtocol == found || old.vehicleProtocol == VehicleProtocol.mercedesE63W213) {
      return;
    }
    _store(old.copyWith(vehicleProtocol: found).reconcilingLayout(from: old));
    _pages.trackHistory();
    _note(LogCategory.session, 'Vehicle protocol set to ${found.displayName}');
    if (_active is _ConsultActive) _applyPollPlan();
  }

  void _adapterResolved(AdapterRecord record) {
    if (_disposed) return;
    _store(_settings.copyWith(adapter: record));
    _changed();
  }

  @override
  void stopSession() {
    _beginStop();
    _notifyNow();
  }

  @override
  Future<void> stopSessionAndWait() async {
    stopSession();
    final Future<void>? pending = _pendingStop;
    if (pending != null) await pending;
  }

  /// Leaves the current link; it closes in the background, in order.
  void _detach() {
    final _Active? old = _active;
    _active = null;
    for (final StreamSubscription<Object?> subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    if (old == null) return;
    final Future<void> stopping = _stopAfter(_pendingStop, old);
    _pendingStop = stopping;
    unawaited(stopping.whenComplete(() {
      if (identical(_pendingStop, stopping)) _pendingStop = null;
    }));
  }

  Future<void> _stopAfter(Future<void>? previous, _Active old) async {
    if (previous != null) await previous;
    try {
      await old.stop();
    } on Object catch (error) {
      if (!_disposed) {
        _note(LogCategory.session, 'Closing the link failed: $error', level: LogLevel.warning);
      }
    }
  }

  void _beginStop() {
    final _Run? run = _run;
    if (run == null) return;
    _cancelAcceleration(AccelerationCancelReason.signalLost);
    _run = null;
    run.cancel.cancel();
    _detach();
    final Trip? trip = _trips.forceEnd(now: _time.now());
    if (trip != null) _persist(trip);
    _tripStartedAt = null;
    _pages.markGapAll();
    _saveFuelTotals();
    _fuelTank = _settings.fuelTank;
    _setState(const SessionIdle());
    _diagnostics = const Diagnostics();
    _publish(const <AlertTransition>[]);
    if (!_reducer.isDemo) _background(services.background.stop(), 'Background service');
    _phone.isDemo = false;
    _note(LogCategory.session, 'Session stopped');
  }

  @override
  void setForeground(bool foreground) {
    if (_foreground == foreground) return;
    _foreground = foreground;
    _phone.setForeground(foreground);
    if (_active is _ConsultActive) _applyPollPlan();
    _updateScreenAwake();
  }

  void _updateScreenAwake() {
    final bool awake = _settings.keepAwake && _isPolling && _foreground;
    if (awake == _awake) return;
    _awake = awake;
    _background(services.screenAwake.setAwake(awake), 'Screen awake');
  }

  // Diagnostics screens that open their own link

  @override
  bool get diagnosticsOwnsAdapter => _diagnosticsOwners > 0;

  @override
  void beginDiagnosticsOwnership() {
    _diagnosticsOwners += 1;
    _changed();
  }

  @override
  void endDiagnosticsOwnership() {
    if (_diagnosticsOwners > 0) _diagnosticsOwners -= 1;
    _changed();
  }

  // Events

  void _setState(SessionState state) {
    if (state is! SessionPolling) _cancelAcceleration(AccelerationCancelReason.signalLost);
    _reducer.apply(StateEvent(state));
    _sessionState = state;
    _updateScreenAwake();
    if (state is! SessionPolling) _pages.markGapAll();
  }

  void _handle(SessionEvent event) {
    switch (event) {
      case StateEvent(:final SessionState state):
        _setState(state);
        _publish(const <AlertTransition>[]);
      case SampleEvent(:final Sample sample):
        _reducer.apply(event);
        _handleSample(sample);
      case UnsupportedEvent():
        _reducer.apply(event);
        _publish(const <AlertTransition>[]);
      case DiagnosticsEvent(:final Diagnostics diagnostics):
        _reducer.apply(event);
        _diagnostics = _maskedDiagnostics(diagnostics);
        _changed();
      case ProtocolLearnedEvent(:final OBDProtocol protocol):
        _reducer.apply(event);
        if (_reducer.isDemo || _settings.session.rememberedProtocol == protocol) return;
        _store(_settings.copyWith(
          session: _settings.session.copyWith(rememberedProtocol: protocol),
        ));
        _changed();
      case LogEvent(:final LogEntry entry):
        _append(entry);
    }
  }

  void _handleSample(Sample sample) {
    final DateTime now = _time.now();
    if (sample.key == const StandardMetric(MetricID.speed)) {
      _updateAcceleration((AccelerationTest test) => test.add(AccelerationPoint(
            time: sample.date,
            kmh: sample.value,
            source: AccelerationSource.car,
          )));
    }
    final EngineStatus engine = _engine(now);
    final List<AlertTransition> transitions = <AlertTransition>[];
    if (engine != _lastEngine) {
      _lastEngine = engine;
      transitions.addAll(_alerts.engineChanged(engine));
    }
    transitions.addAll(_alerts.evaluate(sample, engine: engine));
    _handleTrip(_trips.apply(sample, engine: engine, now: now));
    _publish(transitions);
    _pages.recordSample(sample);
  }

  EngineStatus _engine(DateTime now) {
    final EngineStatus engine =
        _reducer.snapshot(now: now, alerts: const <ActiveAlert>[]).engine;
    final DateTime? hold = _engineHoldUntil;
    if (engine == EngineStatus.unknown && hold != null && now.isBefore(hold)) return _lastEngine;
    return engine;
  }

  Diagnostics _maskedDiagnostics(Diagnostics value) {
    final String? error = value.lastError;
    if (error == null) return value;
    final String masked = _log.masked(error);
    if (masked == error) return value;
    return Diagnostics(
      adapterName: value.adapterName,
      elmVersion: value.elmVersion,
      protocolDescription: value.protocolDescription,
      voltageSource: value.voltageSource,
      totalRateHz: value.totalRateHz,
      rateHz: value.rateHz,
      supported: value.supported,
      timeouts: value.timeouts,
      noData: value.noData,
      lastError: masked,
    );
  }

  Future<void> _tickLoop(CancelToken token) async {
    try {
      while (!token.isCancelled) {
        await _time.sleep(_tickInterval, cancel: token);
        if (token.isCancelled) return;
        _tick();
      }
    } on CancelledException {
      return;
    }
  }

  void _tick() {
    final DateTime now = _time.now();
    final EngineStatus engine = _engine(now);
    List<AlertTransition> transitions = const <AlertTransition>[];
    if (engine != _lastEngine) {
      _lastEngine = engine;
      transitions = _alerts.engineChanged(engine);
    }
    _handleTrip(_trips.tick(engine: engine, now: now));
    _advanceFuel(now);
    _updateAcceleration((AccelerationTest test) => test.tick(now: now));
    _publish(transitions);
    _pages.recordComputed(now);
    _ticks += 1;
    if (_ticks % 4 == 0) _refreshConsultStatus();
  }

  // Poll plan

  void _refreshConsultStatus() {
    final _Active? active = _active;
    if (active is! _ConsultActive) return;
    _consultRequestRate = active.session.requestRate();
    final Set<int> refused = active.session.refusedIDs();
    if (setEquals(refused, _refusedConsultIDs)) return;
    _refusedConsultIDs = Set<int>.unmodifiable(refused);
    final List<int> sorted = refused.toList()..sort();
    _note(LogCategory.session,
        'Consult II ids refused by the car: ${sorted.map(ConsultIIHex.id).join(', ')}');
    _applyPollPlan();
  }

  /// Speed plus coolant every 5 s during an acceleration test (the overheat alert must keep
  /// working), otherwise the lists for the visible dashboard page.
  void _applyPollPlan() {
    final bool testing = _accelerationActive;
    _reducer.coolantStaleAfter = testing ? const Duration(seconds: 15) : null;
    final _Active? active = _active;
    if (active is _ObdActive) {
      active.session.setPollFocus(testing ? const StandardMetric(MetricID.speed) : null);
      return;
    }
    if (active is! _ConsultActive) return;
    final ConsultPollPlan plan = _currentConsultPlan();
    if (plan == _consultPlan) return;
    _consultPlan = plan;
    active.session.setPollIDs(
      fast: plan.fast,
      slow: plan.slow,
      timed: plan.timed,
      background: plan.background,
    );
  }

  ConsultPollPlan _currentConsultPlan() => DashboardPollPlanner.consult(
        _pages.pollContext,
        layoutKeys: _layoutKeys,
        alertKeys: _alwaysPolledKeys,
        widgets: extraPage?.widgets ?? const <DashboardWidget>[],
        refused: _refusedConsultIDs,
      );

  List<MetricKey> get _layoutKeys =>
      <MetricKey>[_settings.layout.left, _settings.layout.right, ..._settings.layout.strip];

  List<MetricKey> get _alwaysPolledKeys {
    final MetricKey? pulse = ConsultIIMetrics.key(_injectorPulseID);
    return <MetricKey>[
      for (final ThresholdRule rule in _settings.alerts.rules) rule.metric,
      const StandardMetric(MetricID.maf),
      if (pulse != null) pulse,
    ];
  }

  // Fuel

  double? _fresh(MetricKey? key) {
    if (key == null) return null;
    final Reading reading = _snapshot.reading(key);
    return reading.status == ReadingStatus.fresh ? reading.value : null;
  }

  double? _freshStandard(MetricID id) => _fresh(StandardMetric(id));

  void _advanceFuel(DateTime now) {
    if (!_derivedAllowed) return;
    final bool isPatrol = _settings.vehicleProtocol != VehicleProtocol.mercedesE63W213;
    if (!isPatrol) {
      final Set<MetricKey> wanted = <MetricKey>{
        ConsultIIMetrics.horsepower.key,
        ConsultIIMetrics.fuelEconomy.key,
        ConsultIIMetrics.instFuel.key,
        ConsultIIMetrics.fuelUsed.key,
      };
      final List<DashboardWidget> widgets = extraPage?.widgets ?? const <DashboardWidget>[];
      final Iterable<MetricKey> shown =
          _layoutKeys.followedBy(DashboardPollPlanner.keys(of: widgets));
      if (!shown.any(wanted.contains)) return;
    }
    _fuel.advance(
      maf: _freshStandard(MetricID.maf),
      speed: _freshStandard(MetricID.speed),
      rpm: _freshStandard(MetricID.rpm),
      pulseMs: _fresh(ConsultIIMetrics.key(_injectorPulseID)),
      stft: _freshStandard(MetricID.stft1),
      ltft: _freshStandard(MetricID.ltft1),
      now: now,
      target: _settings.fuelTargetLitersPer100,
    );
    final double? liters = _fuel.lastStep.liters;
    final double km = _fuel.lastStep.km;
    if (liters != null) _trips.addFuel(liters: liters, km: km);
    if (isPatrol && (km > 0 || (liters ?? 0) > 0)) {
      _fuelTank = _fuelTank.advance(liters: liters ?? 0, km: km);
    }
    final DateTime? saved = _lastFuelSave;
    if (saved == null || now.timeIntervalSince(saved) > _fuelSaveSeconds) _saveFuelTotals();
  }

  void _saveFuelTotals() {
    if (_reducer.isDemo) return;
    if (_fuel.totals == _settings.fuelTotals && _fuelTank == _settings.fuelTank) return;
    _lastFuelSave = _time.now();
    _store(_settings.copyWith(fuelTotals: _fuel.totals, fuelTank: _fuelTank));
  }

  @override
  void resetFuelLearning() {
    _fuel.resetLearning();
    _store(_settings.copyWith(fuelTotals: _fuel.totals));
    _notifyNow();
  }

  @override
  void refuel({required double liters, required bool full, double? odometerKm}) {
    final ({FuelTank tank, FillUpSample? sample}) result = _fuelTank.refuel(
      liters: liters,
      full: full,
      odometerKm: odometerKm,
      capacity: _settings.fuelTankCapacityLiters,
      date: _time.now(),
    );
    _fuelTank = result.tank;
    final bool isDemo = _run != null ? _reducer.isDemo : _settings.transport is DemoTransport;
    if (!isDemo) {
      final FillUpSample? sample = result.sample;
      _store(_settings.copyWith(
        fuelTank: result.tank,
        fillUps: <FillUpSample>[..._settings.fillUps, if (sample != null) sample],
      ));
    }
    _publish(const <AlertTransition>[]);
    _notifyNow();
  }

  // Trips

  void _handleTrip(TripEvent? event) {
    switch (event) {
      case null:
        return;
      case TripStarted():
        _tripStartedAt = _time.now();
        _note(LogCategory.trip, 'Trip started');
      case TripEnded(:final Trip trip):
        _tripStartedAt = null;
        _persist(trip);
    }
  }

  void _persist(Trip trip) {
    if (_reducer.isDemo) return;
    unawaited(services.trips.save(trip).then<void>(
      (_) {
        if (!_disposed) _note(LogCategory.trip, 'Trip saved (${trip.rows.length} rows)');
      },
      onError: (Object error) {
        if (!_disposed) {
          _note(LogCategory.trip, 'Could not save trip: $error', level: LogLevel.error);
        }
      },
    ));
  }

  // Publishing

  void _publish(List<AlertTransition> transitions) {
    final DateTime now = _time.now();
    _snapshot = _withDerived(_reducer.snapshot(now: now, alerts: _alerts.active));
    speedLimit.updateVehicleSpeed(
      _freshStandard(MetricID.speed),
      enabled: _settings.speedLimitWarningEnabled,
      toleranceKmh: _settings.speedLimitToleranceKmh,
    );
    services.notifications.publish(_snapshot, transitions);
    _changed();
  }

  VehicleSnapshot _withDerived(VehicleSnapshot base) {
    final Map<MetricKey, Reading> readings = Map<MetricKey, Reading>.of(base.readings);
    final DateTime? date = base.standard(MetricID.maf).date;
    final bool allowed = _derivedAllowed;
    void put(MetricKey key, double? value) {
      readings[key] = !allowed || value == null
          ? Reading.missing
          : Reading(value: value, date: date, status: ReadingStatus.fresh);
    }

    put(ConsultIIMetrics.horsepower.key, _fuel.hp);
    put(ConsultIIMetrics.fuelEconomy.key, _fuel.display()?.value);
    put(ConsultIIMetrics.instFuel.key, _fuel.instantLitersPer100);
    put(ConsultIIMetrics.fuelUsed.key, _fuel.method == null ? null : _fuel.usedLiters);
    put(ConsultIIMetrics.fuelRange.key,
        _fuelTank.rangeKm(litersPer100: _settings.fuelTargetLitersPer100));
    return VehicleSnapshot(
      readings: readings,
      engine: base.engine,
      connection: base.connection,
      alerts: base.alerts,
      maxAlert: base.maxAlert,
      updated: base.updated,
    );
  }

  void _note(LogCategory category, String message, {LogLevel level = LogLevel.info}) =>
      _append(LogEntry(_time.now(), level, category, message));

  void _append(LogEntry entry) {
    _log.add(entry);
    _changed();
  }

  /// Data changes: at most one notification per 50 ms.
  void _changed() {
    if (_notifyPending || _disposed) return;
    _notifyPending = true;
    unawaited(_notifyLater());
  }

  Future<void> _notifyLater() async {
    try {
      await _time.sleep(_notifyInterval, cancel: _life);
    } on CancelledException {
      return;
    }
    _notifyPending = false;
    if (!_disposed) notifyListeners();
  }

  /// Changes made by the user show at once.
  void _notifyNow() {
    if (!_disposed) notifyListeners();
  }

  // Vehicle requests

  @override
  Future<List<DTC>> readDTCs() async {
    final _Active? active = _active;
    if (active is! _ObdActive) throw const SessionError(SessionErrorKind.notReady);
    return active.session.readDTCs();
  }

  @override
  Future<void> clearDTCs({required bool confirmed}) async {
    final _Active? active = _active;
    if (active is! _ObdActive) {
      throw const ClearDTCError(ClearDTCErrorKind.engineStateUnknown);
    }
    await active.session.clearDTCs(confirmed: confirmed);
  }

  @override
  Future<String> sendRaw(String text) async {
    final _Active? active = _active;
    if (active is! _ObdActive) throw const SessionError(SessionErrorKind.notReady);
    return active.session.sendRaw(text);
  }

  @override
  void setConsoleMode(bool on) {
    final _Active? active = _active;
    if (active is _ObdActive) active.session.setConsoleMode(on);
  }

  // Acceleration test

  bool get _accelerationActive => _acceleration?.phase.isActive ?? false;

  @override
  AccelerationView? get acceleration => _acceleration;

  @override
  List<AccelerationRun> get accelerationHistory => _accelerationHistory;

  @override
  void startAccelerationTest() {
    if (_disposed || !_isPolling || _accelerationActive) return;
    _acceleration = AccelerationTest(now: _time.now());
    _engineHoldUntil = DateTime.utc(9999);
    _applyPollPlan();
    // A demo drive has nothing to do with where the phone is.
    if (!_reducer.isDemo) {
      _background(
        _accelerationGps.start((AccelerationPoint point) =>
            _updateAcceleration((AccelerationTest test) => test.add(point))),
        'Acceleration test GPS',
      );
    }
    _note(LogCategory.session, 'Acceleration test armed (polling speed, coolant every 5 s)');
    _notifyNow();
  }

  @override
  void stopAccelerationTest() {
    _cancelAcceleration(AccelerationCancelReason.user);
    _notifyNow();
  }

  /// Ends an active test; times already reached are kept on the screen.
  void _cancelAcceleration(AccelerationCancelReason reason) =>
      _updateAcceleration((AccelerationTest test) => test.cancel(reason));

  void _updateAcceleration(void Function(AccelerationTest test) change) {
    final AccelerationTest? test = _acceleration;
    if (test == null || !test.phase.isActive) return;
    change(test);
    if (test.phase.isActive) {
      _changed();
      return;
    }
    final DateTime now = _time.now();
    _accelerationGps.stop();
    _engineHoldUntil = now.add(const Duration(seconds: 5)); // Until RPM is being read again.
    _applyPollPlan();
    _note(LogCategory.session, 'Acceleration test ended, normal polling restored');
    // Simulated runs are never saved.
    if (test.phase == AccelerationPhase.finished && !_reducer.isDemo) {
      unawaited(_saveAcceleration(AccelerationRun(
        id: newUuid(),
        date: test.startedAt ?? now,
        results: test.results,
        source: test.source,
      )));
    }
    _changed();
  }

  Future<void> _saveAcceleration(AccelerationRun run) async {
    try {
      await services.accelerationRuns.save(run);
    } on Object catch (error) {
      if (_disposed) return;
      _note(LogCategory.session, 'Could not save acceleration run: $error',
          level: LogLevel.error);
    }
    if (!_disposed) await reloadAccelerationHistory();
  }

  @override
  Future<void> reloadAccelerationHistory() async {
    try {
      _accelerationHistory = await services.accelerationRuns.list();
    } on Object catch (error) {
      if (_disposed) return;
      _note(LogCategory.session, 'Could not load acceleration runs: $error', level: LogLevel.error);
    }
    _notifyNow();
  }

  @override
  Future<void> deleteAccelerationRun(String id) async {
    try {
      await services.accelerationRuns.delete(id);
    } on Object catch (error) {
      if (_disposed) return;
      _note(LogCategory.session, 'Could not delete acceleration run: $error',
          level: LogLevel.error);
    }
    await reloadAccelerationHistory();
  }

  // Dashboard page 2

  @override
  DashboardPage? get extraPage => _pages.extraPage;

  @override
  void addExtraPage() => _pages.addExtraPage();

  @override
  void removeExtraPage() => _pages.removeExtraPage();

  @override
  void editExtraPage(DashboardPage Function(DashboardPage page) change) =>
      _pages.editExtraPage(change);

  @override
  void endEditingExtraPage() => _pages.endEditing();

  @override
  void dashboardVisible(DashboardPageID page, {required bool onScreen}) =>
      _pages.dashboardVisible(page, onScreen: onScreen);

  @override
  double? get widgetRoundSeconds => _active is _ConsultActive && _isPolling
      ? _consultPlan?.roundSeconds(requestsPerSecond: _consultRequestRate)
      : null;

  @override
  WidgetReading widgetReading(WidgetSource source) => _pages.widgetReading(source);

  @override
  SourceAvailability availability(WidgetSource source) => _pages.availability(source);

  @override
  List<HistoryPoint> history(WidgetSource source, GraphSpan span) => _pages.history(source, span);

  @override
  void dispose() {
    if (_disposed) return;
    _beginStop();
    _disposed = true;
    _life.cancel();
    _accelerationGps.stop();
    unawaited(_rotationChanges.cancel());
    _pages.dispose();
    _speedLimit.dispose();
    orientation.dispose();
    _phone.dispose();
    super.dispose();
  }
}

class _PagesHost implements DashboardPagesHost {
  _PagesHost(this._model);

  final AppModel _model;

  @override
  AppSettings get settings => _model._settings;

  @override
  void storePages(List<DashboardPage> pages) =>
      _model.settings = _model._settings.copyWith(extraPages: pages);

  @override
  TimeSource get time => _model._time;
  @override
  VehicleSnapshot get snapshot => _model._snapshot;
  @override
  FuelView get fuel => _model._fuel;
  @override
  PhoneReadings get phoneReadings => _model.phone.readings;
  @override
  bool get isPolling => _model._isPolling;
  @override
  bool get accelerationTestActive => _model._accelerationActive;
  @override
  bool get isConsult => _model._active is _ConsultActive;
  @override
  bool get isForeground => _model._foreground;
  @override
  bool get derivedAllowed => _model._derivedAllowed;
  @override
  bool get hasTrip => _model._trips.currentTrip != null;
  @override
  DateTime? get tripStartedAt => _model._tripStartedAt;
  @override
  Set<PID> get supported => _model._diagnostics.supported;
  @override
  Set<int> get refusedConsultIDs => _model._refusedConsultIDs;
  @override
  void applyPollPlan() => _model._applyPollPlan();
}
