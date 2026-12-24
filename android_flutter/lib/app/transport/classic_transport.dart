// classic_transport.dart. ELM327 over Bluetooth Classic (serial port profile). The socket lives in
// ClassicBluetoothChannel.kt.

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../../core/interfaces.dart';
import 'transport_support.dart';

class PairedDevice extends Value {
  const PairedDevice({required this.id, required this.name});

  final String id;
  final String name;

  @override
  List<Object?> get props => [id, name];
}

/// Received bytes, or the end of the connection when [bytes] is null.
class ClassicEvent {
  const ClassicEvent.data(this.session, Uint8List this.bytes) : reason = null;
  const ClassicEvent.closed(this.session, this.reason) : bytes = null;

  /// The number given to [ClassicLink.open].
  final int session;
  final Uint8List? bytes;
  final String? reason;
}

abstract interface class ClassicLink {
  Future<List<PairedDevice>> paired();

  /// Android API level.
  Future<int> sdk();

  /// Broadcast.
  Stream<ClassicEvent> get events;
  Future<void> open(String id, int session);
  Future<void> send(Uint8List bytes);
  Future<void> close();
}

class ChannelClassicLink implements ClassicLink {
  ChannelClassicLink();

  static const MethodChannel _methods = MethodChannel('patrolhud/classic');
  static const EventChannel _events = EventChannel('patrolhud/classic/events');

  @override
  late final Stream<ClassicEvent> events = _events
      .receiveBroadcastStream()
      .map<ClassicEvent?>(_decode)
      .where((event) => event != null)
      .cast<ClassicEvent>();

  static ClassicEvent? _decode(Object? raw) {
    if (raw is! Map<Object?, Object?>) return null;
    final session = raw['session'];
    if (session is! int) return null;
    final bytes = raw['bytes'];
    if (raw['type'] == 'data' && bytes is Uint8List) {
      return ClassicEvent.data(session, bytes);
    }
    if (raw['type'] == 'closed') {
      final reason = raw['reason'];
      return ClassicEvent.closed(session, reason is String ? reason : null);
    }
    return null;
  }

  @override
  Future<List<PairedDevice>> paired() async {
    final raw = await _methods.invokeListMethod<Object?>('paired');
    return <PairedDevice>[
      for (final item in raw ?? const <Object?>[])
        if (item is Map<Object?, Object?>)
          if (item['id'] case final String id)
            PairedDevice(
              id: id,
              name: switch (item['name']) {
                final String name => name,
                _ => '',
              },
            ),
    ];
  }

  @override
  Future<int> sdk() async => await _methods.invokeMethod<int>('sdk') ?? 0;

  @override
  Future<void> open(String id, int session) => _methods.invokeMethod<void>(
        'open',
        <String, Object?>{'id': id, 'session': session},
      );

  @override
  Future<void> send(Uint8List bytes) =>
      _methods.invokeMethod<void>('send', <String, Object?>{'bytes': bytes});

  @override
  Future<void> close() => _methods.invokeMethod<void>('close');
}

class ClassicTransport extends RetryingTransport {
  ClassicTransport({
    required super.adapter,
    required ClassicLink link,
    required super.radio,
    required super.time,
    required super.onResolved,
    required super.mayConnect,
    super.beforeOpen,
  }) : _link = link;

  /// Long enough for the secure attempt and the plain one after it.
  static const Duration connectLimit = Duration(seconds: 30);

  /// Shared by all transports, because they share the one native socket.
  static int _lastSession = 0;

  final ClassicLink _link;

  @override
  Future<void> connect(AdapterRecord adapter, LinkSession session) async {
    final number = ++_lastSession;
    final events = _link.events.listen((event) {
      if (event.session != number) return;
      final bytes = event.bytes;
      if (bytes == null) {
        session.drop(event.reason);
      } else if (session.ready) {
        deliver(bytes);
      }
    });
    unawaited(session.lost.whenComplete(events.cancel));

    var opened = false;
    final opening = _link.open(adapter.id, number).then<void>((_) {
      opened = true;
    });
    try {
      await pause(session, connectLimit, until: opening);
    } on LinkLost {
      rethrow;
    } catch (error) {
      throw LinkLost(errorText(error));
    }
    if (!opened) throw const LinkLost('Timed out');
    markReady(
      session,
      AdapterRecord(
        id: adapter.id,
        name: adapter.name.isEmpty ? 'Adapter' : adapter.name,
        kind: AdapterKind.classic,
      ),
    );
  }

  @override
  Future<void> release(AdapterRecord adapter) async {
    try {
      await _link.close();
    } catch (_) {
      // Already gone.
    }
  }

  @override
  Future<void> send(List<int> bytes) {
    final current = session;
    if (current == null || !current.ready) {
      return Future<void>.error(notConnectedError);
    }
    if (bytes.isEmpty) return Future<void>.value();
    final data = Uint8List.fromList(bytes);
    return current.enqueue(() => _link.send(data));
  }
}
