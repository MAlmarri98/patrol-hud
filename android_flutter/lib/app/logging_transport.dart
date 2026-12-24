import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../core/interfaces.dart';

/// Passes everything through and reports each command and each complete reply. The Consult II
/// session has no log of its own, so the shared log would otherwise miss its raw traffic.
class LoggingTransport implements OBDTransport {
  LoggingTransport(this._inner, {required void Function(String line) onLine}) : _onLine = onLine {
    _stream = _inner.inbound.map(_observe);
  }

  static const int _maxPending = 4096;
  static const int _prompt = 0x3E;

  final OBDTransport _inner;
  final void Function(String line) _onLine;
  final List<int> _pending = <int>[];
  late final Stream<Uint8List> _stream;

  bool _received = false;

  /// True once the adapter sent anything at all.
  bool get hasReceived => _received;

  @override
  Stream<TransportState> get states => _inner.states;

  @override
  Stream<Uint8List> get inbound => _stream;

  @override
  Future<void> open() => _inner.open();

  @override
  Future<void> close() => _inner.close();

  @override
  Future<void> send(List<int> bytes) {
    final String text = _printable(bytes);
    if (text.isNotEmpty) _onLine('> $text');
    return _inner.send(bytes);
  }

  Uint8List _observe(Uint8List chunk) {
    if (chunk.isNotEmpty) _received = true;
    for (final int byte in chunk) {
      if (byte != _prompt) {
        if (_pending.length < _maxPending) _pending.add(byte);
        continue;
      }
      final String text = _printable(_pending);
      _pending.clear();
      if (text.isNotEmpty) _onLine('< $text');
    }
    return chunk;
  }

  static String _printable(List<int> bytes) => ascii
      .decode(bytes, allowInvalid: true)
      .split(RegExp(r'[\r\n]+'))
      .map((String line) => line.replaceAll(RegExp(r'[^\x20-\x7E]'), '').trim())
      .where((String line) => line.isNotEmpty)
      .join(' | ');
}
