// negotiation_machine.dart. Pure, synchronous protocol negotiation (Swift: NegotiationMachine.swift).

import '../interfaces.dart';
import 'elm_result.dart';
import 'obd_protocol.dart';
import 'response_parser.dart';

sealed class NegotiationStep extends Value {
  const NegotiationStep();
}

class NegotiationSend extends NegotiationStep {
  const NegotiationSend(this.command, {required this.timeout});

  final String command;
  final Duration timeout;

  @override
  List<Object?> get props => [command, timeout];
}

class NegotiationSucceeded extends NegotiationStep {
  const NegotiationSucceeded(this.protocol);

  final OBDProtocol protocol;

  @override
  List<Object?> get props => [protocol];
}

class NegotiationFailed extends NegotiationStep {
  const NegotiationFailed({required this.reason});

  final String reason;

  @override
  List<Object?> get props => [reason];
}

enum _Stage {
  initCommand,
  setRemembered,
  probeRemembered,
  setAuto,
  probeAuto,
  readProtocol,
  fallbackSet,
  fallbackProbe,
  done,
}

class NegotiationMachine {
  NegotiationMachine({required this.remembered})
      : _useRemembered = remembered != null && remembered != OBDProtocol.auto;

  static const List<String> initCommands = <String>['ATZ', 'ATE0', 'ATL0', 'ATS0', 'ATH0'];
  static const Duration shortTimeout = Duration(seconds: 2);
  static const Duration resetTimeout = Duration(milliseconds: 1500);

  final OBDProtocol? remembered;

  /// Fallback protocols (3-9) that answered 0100 with a valid but all-zero bitmap. They are NOT
  /// working protocols; the session may probe them directly when nothing better is found.
  final List<OBDProtocol> emptyBitmapProtocols = <OBDProtocol>[];

  bool _useRemembered;
  _Stage _stage = _Stage.initCommand;

  /// Init command index, or ELM protocol number in the fallback stages.
  int _index = 0;

  NegotiationStep start() => _restart();

  NegotiationStep _restart() {
    _stage = _Stage.initCommand;
    _index = 0;
    return _initStep(0);
  }

  NegotiationStep _initStep(int index) => NegotiationSend(
        initCommands[index],
        timeout: index == 0 ? resetTimeout : shortTimeout,
      );

  /// A protocol only works when 0100 returns a NONZERO supported-PID bitmap.
  static bool _isPositive(ELMResponse? response) =>
      response is ELMData &&
      response.payloads.any((p) =>
          p.length >= 6 &&
          p[0] == 0x41 &&
          p[1] == 0x00 &&
          p.sublist(2, 6).any((byte) => byte != 0));

  /// 0100 answered, but with an all-zero bitmap.
  static bool _isEmptyBitmap(ELMResponse? response) =>
      response is ELMData &&
      !_isPositive(response) &&
      response.payloads.any((p) => p.length >= 2 && p[0] == 0x41 && p[1] == 0x00);

  NegotiationStep _fail(String reason) {
    _stage = _Stage.done;
    return NegotiationFailed(reason: reason);
  }

  NegotiationStep _succeed(OBDProtocol protocol) {
    _stage = _Stage.done;
    return NegotiationSucceeded(protocol);
  }

  /// The step after the result of the previous one.
  NegotiationStep next(ELMResult<ELMResponse> result) {
    ELMResponse? response;
    switch (result) {
      case ELMSuccess<ELMResponse>(:final value):
        response = value;
      case ELMFailure<ELMResponse>(:final error):
        // Fatal link problems end negotiation at once.
        if (error.kind == ELMErrorKind.disconnected || error.kind == ELMErrorKind.transport) {
          final detail = error.transport?.detail ?? error.kind.name;
          return _fail('link lost: $detail');
        }
        response = null;
    }
    final isOK = response is ELMOk;

    switch (_stage) {
      case _Stage.done:
        return const NegotiationFailed(reason: 'negotiation finished');

      case _Stage.initCommand:
        // ATZ answers with the version string, not OK, and may time out while the chip reboots:
        // tolerated. Every other init command must answer OK.
        final index = _index;
        if (index == 0) {
          if (response is ELMErrorResponse) return _fail('adapter did not answer ATZ');
        } else if (!isOK) {
          return _fail('adapter did not answer ${initCommands[index]}');
        }
        if (index + 1 < initCommands.length) {
          _index = index + 1;
          return _initStep(index + 1);
        }
        final known = remembered;
        if (_useRemembered && known != null) {
          _stage = _Stage.setRemembered;
          return NegotiationSend('ATSP${known.index}', timeout: shortTimeout);
        }
        _stage = _Stage.setAuto;
        return const NegotiationSend('ATSP0', timeout: shortTimeout);

      case _Stage.setRemembered:
        final known = remembered;
        if (!isOK || known == null) return _restartFull();
        _stage = _Stage.probeRemembered;
        return NegotiationSend('0100', timeout: known.initTimeout);

      case _Stage.probeRemembered:
        final known = remembered;
        if (known != null && _isPositive(response)) return _succeed(known);
        return _restartFull();

      case _Stage.setAuto:
        if (!isOK) return _fail('adapter rejected ATSP0');
        _stage = _Stage.probeAuto;
        return NegotiationSend('0100', timeout: OBDProtocol.auto.initTimeout);

      case _Stage.probeAuto:
        if (_isPositive(response)) {
          _stage = _Stage.readProtocol;
          return const NegotiationSend('ATDPN', timeout: shortTimeout);
        }
        return _fallback(3);

      case _Stage.readProtocol:
        final parsed = response is ELMText ? obdProtocolFromATDPN(response.text) : null;
        return _succeed(parsed ?? OBDProtocol.auto);

      case _Stage.fallbackSet:
        final protocol = obdProtocolFromNumber(_index);
        if (!isOK || protocol == null) return _fallback(_index + 1);
        _stage = _Stage.fallbackProbe;
        return NegotiationSend('0100', timeout: protocol.initTimeout);

      case _Stage.fallbackProbe:
        final protocol = obdProtocolFromNumber(_index);
        if (protocol != null) {
          if (_isPositive(response)) return _succeed(protocol);
          if (_isEmptyBitmap(response)) emptyBitmapProtocols.add(protocol);
        }
        return _fallback(_index + 1);
    }
  }

  NegotiationStep _restartFull() {
    _useRemembered = false;
    return _restart();
  }

  NegotiationStep _fallback(int n) {
    if (n > 9) return _fail('no protocol answered 0100');
    _stage = _Stage.fallbackSet;
    _index = n;
    return NegotiationSend('ATSP$n', timeout: shortTimeout);
  }
}
