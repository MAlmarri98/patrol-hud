// ble_transport.dart. ELM327 over Bluetooth LE (Swift: BLETransport.swift). Finds the serial
// characteristics by properties, not by adapter name.

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../../core/interfaces.dart';
import 'ble_link.dart';
import 'serial_characteristic_selector.dart';
import 'transport_support.dart';

class BLETransport extends RetryingTransport {
  BLETransport({
    required super.adapter,
    required BleLink link,
    required super.time,
    required super.onResolved,
    required super.mayConnect,
    super.beforeOpen,
  })  : _link = link,
        super(radio: link);

  static const Duration connectLimit = Duration(seconds: 20);
  static const Duration settle = Duration(milliseconds: 300);
  static const Duration probeLimit = Duration(milliseconds: 2500);
  static const int _smallestMtu = 23;
  static const int _wantedMtu = 185;

  final BleLink _link;
  int _mtu = _smallestMtu;
  bool _skipMtu = false;
  SerialCandidate? _selected;

  @override
  Future<void> connect(AdapterRecord adapter, LinkSession session) async {
    final id = adapter.id;
    _selected = null;
    _mtu = _smallestMtu;

    // A late "disconnected" of the previous link must not end this one.
    var seenConnected = false;
    final changes = _link.connectionChanges(id).listen((change) {
      if (change.connected) {
        seenConnected = true;
      } else if (seenConnected) {
        session.drop(change.reason);
      }
    });
    unawaited(session.lost.whenComplete(changes.cancel));

    try {
      await session.guard<void>(_link.connect(id, timeout: connectLimit));
    } on LinkLost {
      rethrow;
    } catch (error) {
      throw LinkLost(errorText(error));
    }
    seenConnected = true;

    await _negotiateMtu(id, session);
    final candidates = await _discover(adapter, session);
    final chosen = candidates.length == 1
        ? await _useOnly(id, candidates.first, session)
        : await _probe(id, candidates, session);

    _selected = chosen;
    markReady(
      session,
      AdapterRecord(
        id: id,
        name: adapter.name.isEmpty ? 'Adapter' : adapter.name,
        kind: AdapterKind.ble,
        serviceUUID: chosen.service,
        writeUUID: chosen.write.uuid,
        notifyUUID: chosen.notify.uuid,
      ),
    );
  }

  @override
  Future<void> release(AdapterRecord adapter) async {
    _selected = null;
    try {
      await _link.disconnect(adapter.id);
    } catch (_) {
      // Already gone.
    }
  }

  @override
  Future<void> send(List<int> bytes) {
    final current = session;
    final target = _selected?.write;
    final id = adapter?.id;
    if (current == null || !current.ready || target == null || id == null) {
      return Future<void>.error(notConnectedError);
    }
    if (bytes.isEmpty) return Future<void>.value();
    final data = Uint8List.fromList(bytes);
    final size = max(20, _mtu - 3);
    return current.enqueue(() async {
      for (var start = 0; start < data.length; start += size) {
        if (!current.ready) throw notConnectedError;
        await _write(
          id,
          target,
          Uint8List.sublistView(data, start, min(start + size, data.length)),
        );
      }
    });
  }

  Future<void> _write(String id, CharacteristicInfo target, Uint8List bytes) =>
      _link.write(
        id,
        target,
        bytes,
        withoutResponse: target.properties
            .contains(CharacteristicProp.writeWithoutResponse),
      );

  /// Best effort. An adapter that drops the link because of the request is not asked again.
  Future<void> _negotiateMtu(String id, LinkSession session) async {
    if (_skipMtu) return;
    try {
      _mtu = await session.guard<int>(_link.requestMtu(id, _wantedMtu));
    } on LinkLost {
      _skipMtu = true;
      rethrow;
    } catch (_) {
      _mtu = _smallestMtu;
    }
  }

  Future<List<SerialCandidate>> _discover(
    AdapterRecord adapter,
    LinkSession session,
  ) async {
    final List<CharacteristicInfo> found;
    try {
      found = await session.guard<List<CharacteristicInfo>>(
        _link.discover(adapter.id),
      );
    } on LinkLost {
      rethrow;
    } catch (error) {
      throw StopConnecting.failed(errorText(error));
    }
    if (found.isEmpty) throw StopConnecting.failed('No services');
    final remembered = _remembered(adapter, found);
    if (remembered != null) return <SerialCandidate>[remembered];
    final ranked = SerialCharacteristicSelector.rank(found);
    if (ranked.isEmpty) {
      throw StopConnecting.failed('No serial characteristic found');
    }
    return ranked;
  }

  static SerialCandidate? _remembered(
    AdapterRecord adapter,
    List<CharacteristicInfo> found,
  ) {
    final service = adapter.serviceUUID;
    final write = adapter.writeUUID;
    final notify = adapter.notifyUUID;
    if (service == null || write == null || notify == null) return null;
    CharacteristicInfo? find(String uuid) {
      for (final c in found) {
        if (_same(c.service, service) && _same(c.uuid, uuid)) return c;
      }
      return null;
    }

    final writer = find(write);
    final notifier = find(notify);
    if (writer == null || notifier == null) return null;
    if (!writer.canWrite || !notifier.canNotify) return null;
    return SerialCandidate(service: service, write: writer, notify: notifier);
  }

  static bool _same(String a, String b) =>
      SerialCharacteristicSelector.normalized(a) ==
      SerialCharacteristicSelector.normalized(b);

  /// Listens for the whole life of the link; bytes reach the app only once it is ready.
  StreamSubscription<Uint8List> _listen(
    String id,
    SerialCandidate candidate,
    LinkSession session, {
    void Function(Uint8List bytes)? early,
  }) {
    final values = _link.values(id, candidate.notify).listen((bytes) {
      if (session.ready) {
        deliver(bytes);
      } else {
        early?.call(bytes);
      }
    });
    unawaited(session.lost.whenComplete(values.cancel));
    return values;
  }

  Future<SerialCandidate> _useOnly(
    String id,
    SerialCandidate candidate,
    LinkSession session,
  ) async {
    _listen(id, candidate, session);
    try {
      await session.guard<void>(_link.subscribe(id, candidate.notify));
    } on LinkLost {
      rethrow;
    } catch (_) {
      throw StopConnecting.failed('Notify failed');
    }
    return candidate;
  }

  /// Asks every candidate for its identity and takes the first that answers like an ELM327.
  Future<SerialCandidate> _probe(
    String id,
    List<SerialCandidate> candidates,
    LinkSession session,
  ) async {
    for (final candidate in candidates) {
      final answered = Completer<void>();
      var text = '';
      final values = _listen(
        id,
        candidate,
        session,
        early: (bytes) {
          text += latin1.decode(bytes).toUpperCase();
          if (!answered.isCompleted &&
              (text.contains('ELM') || text.contains('>'))) {
            answered.complete();
          }
        },
      );
      await _ignoringErrors(session, _link.subscribe(id, candidate.notify));
      await pause(session, settle);
      await _ignoringErrors(
        session,
        _write(
          id,
          candidate.write,
          Uint8List.fromList(ascii.encode('ATI\r')),
        ),
      );
      await pause(session, probeLimit, until: answered.future);
      if (answered.isCompleted) {
        // Let the rest of the answer arrive, so it is not taken for the first reply.
        await pause(session, settle);
        return candidate;
      }
      unawaited(values.cancel());
      await _ignoringErrors(session, _link.unsubscribe(id, candidate.notify));
    }
    throw StopConnecting.failed('No candidate answered ATI');
  }

  static Future<void> _ignoringErrors(
    LinkSession session,
    Future<void> work,
  ) async {
    try {
      await session.guard<void>(work);
    } on LinkLost {
      rethrow;
    } catch (_) {
      // The probe simply gets no answer.
    }
  }
}
