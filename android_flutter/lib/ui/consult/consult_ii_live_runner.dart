// Runs the read-only Consult II live view on its own adapter link.
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/elm/consult_ii_live.dart';
import '../../core/interfaces.dart';

class ConsultIILiveRunner extends ChangeNotifier {
  List<ConsultIIRow> _rows = _placeholderRows();
  bool _isRunning = false;
  String _stateText = 'Idle';
  String _table = '';
  CancelToken? _cancel;
  bool _disposed = false;

  final Set<int> _visibleIDs = <int>{};
  bool _visibilityChanged = false;
  List<ConsultIIRow>? _pending;
  bool _sessionFailed = false;

  List<ConsultIIRow> get rows => _rows;
  bool get isRunning => _isRunning;
  String get stateText => _stateText;

  /// The table as text for Share and Copy. Empty until the first reply.
  String get table => _table;

  static List<ConsultIIRow> _placeholderRows() => <ConsultIIRow>[
        for (final int id in ConsultIICandidates.pollIDs) _placeholder(id),
      ];

  static ConsultIIRow _placeholder(int id) {
    final ConsultIICandidate candidate = ConsultIICandidates.candidate(id);
    return ConsultIIRow(
      id: id,
      label: candidate.label,
      unit: candidate.unit,
      confidence: candidate.confidence,
    );
  }

  void start(AppController app) {
    if (_isRunning) return;
    final CancelToken cancel = CancelToken();
    _cancel = cancel;
    _rows = _placeholderRows();
    _table = '';
    _pending = null;
    _sessionFailed = false;
    _isRunning = true;
    _stateText = 'Starting';
    _changed();
    unawaited(_run(app, cancel));
  }

  void stop() => _cancel?.cancel();

  void rowAppeared(int id) {
    if (_visibleIDs.add(id)) _visibilityChanged = true;
  }

  void rowDisappeared(int id) {
    if (_visibleIDs.remove(id)) _visibilityChanged = true;
  }

  /// Only rows on screen are polled. Static ids are read once per session.
  static ({List<int> fast, List<int> once}) pollLists(Set<int> visible) => (
        fast: <int>[
          for (final int id in ConsultIICandidates.pollIDs)
            if (visible.contains(id) &&
                !ConsultIICandidates.staticIDs.contains(id))
              id,
        ],
        once: <int>[
          for (final int id in ConsultIICandidates.pollIDs)
            if (visible.contains(id) &&
                ConsultIICandidates.staticIDs.contains(id))
              id,
        ],
      );

  Future<void> _run(AppController app, CancelToken cancel) async {
    // Blocks every normal session start while this screen holds the adapter.
    app.beginDiagnosticsOwnership();
    String result;
    try {
      result = await _execute(app, cancel);
    } on Object catch (error) {
      result = cancel.isCancelled ? 'Stopped' : 'Failed: $error';
    } finally {
      app.endDiagnosticsOwnership();
    }
    _stateText = result;
    _isRunning = false;
    _changed();
  }

  Future<String> _execute(AppController app, CancelToken cancel) async {
    final AdapterRecord? adapter = app.settings.adapter;
    if (app.settings.transport is! BluetoothTransport || adapter == null) {
      return 'No Bluetooth adapter selected (demo mode not supported)';
    }
    _setState('Stopping normal OBD session');
    await app.stopSessionAndWait();
    if (cancel.isCancelled) return 'Stopped';

    final AppServices services = app.services;
    final OBDTransport transport =
        services.transports.create(adapter, onResolved: (_) {});
    final ({List<int> fast, List<int> once}) lists = pollLists(_visibleIDs);
    _visibilityChanged = false;
    final ConsultIISession session = ConsultIISession(
      transport: transport,
      time: services.time,
      fastIDs: lists.fast,
      slowIDs: const <int>[],
      onceIDs: lists.once,
    );
    final StreamSubscription<List<ConsultIIRow>> updates =
        session.updates.listen((List<ConsultIIRow> rows) => _pending = rows);
    final StreamSubscription<ConsultIIState> states =
        session.stateStream.listen(_sessionState);
    try {
      session.start();
      while (!cancel.isCancelled && !_sessionFailed) {
        if (_visibilityChanged) {
          _visibilityChanged = false;
          final ({List<int> fast, List<int> once}) next =
              pollLists(_visibleIDs);
          session.setPollIDs(
            fast: next.fast,
            slow: const <int>[],
            once: next.once,
          );
        }
        _mergePending();
        try {
          await services.time.sleep(
            const Duration(milliseconds: 250),
            cancel: cancel,
          );
        } on CancelledException {
          break;
        }
      }
      final String ended = _sessionFailed ? _stateText : 'Stopped';
      await session.stop();
      _pending = session.snapshot();
      _mergePending();
      return ended;
    } finally {
      // Not awaited: a cancelled stream of the session may never report back.
      unawaited(updates.cancel());
      unawaited(states.cancel());
      await transport.close();
    }
  }

  void _sessionState(ConsultIIState state) {
    if (_sessionFailed) return;
    if (state is ConsultFailed) _sessionFailed = true;
    _setState(
      switch (state) {
        ConsultIdle() => 'Idle',
        ConsultConnecting() => 'Connecting',
        ConsultRunning() => 'Running',
        ConsultFailed(why: final String why) => 'Failed: $why',
      },
    );
  }

  void _mergePending() {
    final List<ConsultIIRow>? batch = _pending;
    _pending = null;
    if (batch == null || batch.isEmpty) return;
    final Map<int, ConsultIIRow> byID = <int, ConsultIIRow>{
      for (final ConsultIIRow row in batch) row.id: row,
    };
    _rows = <ConsultIIRow>[
      for (final ConsultIIRow row in _rows) byID[row.id] ?? row,
    ];
    _table = ConsultIISession.tableTextFor(_rows);
    _changed();
  }

  void _setState(String text) {
    _stateText = text;
    _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }
}
