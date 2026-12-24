// Port of ELM327Tests/ClientSessionTests.swift.

import 'dart:async';
import 'dart:typed_data';

import 'package:app/core/elm/elm327_client.dart';
import 'package:app/core/elm/elm_result.dart';
import 'package:app/core/elm/obd_session.dart';
import 'package:app/core/elm/response_parser.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/mock_transport.dart';

class _ClientRig {
  factory _ClientRig(MockResponder responder) {
    final MockTransport transport = MockTransport(responder);
    final ManualTimeSource time = ManualTimeSource();
    final ELM327Client client = ELM327Client(transport: transport, time: time, log: LogBox());
    final StreamSubscription<Uint8List> feeder = transport.inbound.listen(client.receive);
    addTearDown(feeder.cancel);
    return _ClientRig._(transport, time, client);
  }

  _ClientRig._(this.transport, this.time, this.client);

  final MockTransport transport;
  final ManualTimeSource time;
  final ELM327Client client;

  /// Runs a request and advances virtual time until it finishes.
  Future<ELMResult<ELMReply>?> run(String command) async {
    ELMResult<ELMReply>? result;
    unawaited(
      client
          .request(command, timeout: const Duration(seconds: 1))
          .then((ELMResult<ELMReply> value) => result = value),
    );
    await pump(time, seconds: 10, until: () => result != null);
    return result;
  }
}

ELMResponse? _response(ELMResult<ELMReply>? result) =>
    result is ELMSuccess<ELMReply> ? result.value.response : null;

ELMErrorKind? _failure(ELMResult<ELMReply>? result) =>
    result is ELMFailure<ELMReply> ? result.error.kind : null;

ELMData _data(List<int> payload) => ELMData(<List<int>>[payload]);

class _SessionRig {
  _SessionRig(MockResponder responder, {SessionSettings settings = const SessionSettings()})
      : transport = MockTransport(responder),
        time = ManualTimeSource() {
    session = LiveOBDSession(transport: transport, settings: settings, time: time);
    _collector = session.events.listen(events.add);
    addTearDown(_collector.cancel);
    session.start();
  }

  final MockTransport transport;
  final ManualTimeSource time;
  final List<SessionEvent> events = <SessionEvent>[];
  late final LiveOBDSession session;
  late final StreamSubscription<SessionEvent> _collector;

  Future<bool> waitUntil(bool Function() condition, {double seconds = 120}) async {
    await pumpSession(time, transport, seconds: seconds, until: condition);
    return condition();
  }

  Future<bool> waitForRPM() => waitUntil(() => hasSample(MetricID.rpm, 1726));

  bool hasSample(MetricID id, double value) => events.any(
        (SessionEvent e) =>
            e is SampleEvent &&
            e.sample.key == StandardMetric(id) &&
            (e.sample.value - value).abs() <= 0.01,
      );

  bool learned(OBDProtocol protocol) =>
      events.any((SessionEvent e) => e is ProtocolLearnedEvent && e.protocol == protocol);
}

const String _realBitmap = '41 00 BE 1F A8 13';
const String _zeroBitmap = '41 00 00 00 00 00';

List<List<int>>? _responder(String command) => MockTransport.reply(switch (command) {
      'ATZ' => 'ELM327 v1.5',
      'ATDPN' => 'A6',
      'ATRV' => '12.6V',
      '0100' => _realBitmap,
      '0120' => '41 20 00 00 00 00',
      '010C' => '41 0C 1A F8',
      '010D' => '41 0D 32',
      '0105' => '41 05 69',
      _ => command.startsWith('AT') ? 'OK' : 'NO DATA',
    });

/// Common answers once a protocol works.
List<List<int>>? _carReply(String command, {required String atdpn}) => switch (command) {
      'ATZ' => MockTransport.reply('ELM327 v2.3'),
      'ATDPN' => MockTransport.reply(atdpn),
      _ => _responder(command),
    };

void main() {
  group('ELM327ClientTests', () {
    test('simpleRequest', () async {
      final _ClientRig rig = _ClientRig(
        (String c) => c == '010C' ? MockTransport.reply('41 0C 1A F8') : null,
      );
      expect(_response(await rig.run('010C')), _data(<int>[0x41, 0x0C, 0x1A, 0xF8]));
      expect(rig.transport.sent, <String>['010C']);
    });

    test('splitPacketsAreBuffered', () async {
      final _ClientRig rig = _ClientRig(
        (String c) => c == '010C'
            ? <List<int>>['41 0C '.codeUnits, '1A F8'.codeUnits, '\r\r>'.codeUnits]
            : null,
      );
      expect(_response(await rig.run('010C')), _data(<int>[0x41, 0x0C, 0x1A, 0xF8]));
    });

    test('noDataIsAResponseNotAnError', () async {
      final _ClientRig rig = _ClientRig((String c) => MockTransport.reply('NO DATA'));
      expect(_response(await rig.run('0105')), const ELMNoData());
    });

    test('silenceTimesOut', () async {
      final _ClientRig rig = _ClientRig((String c) => null);
      expect(_failure(await rig.run('010C')), ELMErrorKind.timeout);
    });

    test('stoppedIsRetriedOnce', () async {
      int calls = 0;
      final _ClientRig rig = _ClientRig((String c) {
        if (c != '010C') return null;
        calls += 1;
        return MockTransport.reply(calls == 1 ? 'STOPPED' : '41 0C 0F A0');
      });
      expect(_response(await rig.run('010C')), _data(<int>[0x41, 0x0C, 0x0F, 0xA0]));
      expect(calls, 2);
    });

    test('stoppedTwiceFails', () async {
      final _ClientRig rig = _ClientRig((String c) => MockTransport.reply('STOPPED'));
      expect(_failure(await rig.run('010C')), ELMErrorKind.stoppedTwice);
      expect(rig.transport.sent.length, 2);
    });

    test('requestsAreSerialisedAndKeepTheirOwnReplies', () async {
      final _ClientRig rig = _ClientRig(
        (String c) => switch (c) {
          '010C' => MockTransport.reply('41 0C 1A F8'),
          '010D' => MockTransport.reply('41 0D 32'),
          _ => null,
        },
      );
      ELMResult<ELMReply>? a;
      ELMResult<ELMReply>? b;
      const Duration timeout = Duration(seconds: 1);
      unawaited(
        rig.client.request('010C', timeout: timeout).then((ELMResult<ELMReply> r) => a = r),
      );
      unawaited(
        rig.client.request('010D', timeout: timeout).then((ELMResult<ELMReply> r) => b = r),
      );
      await pump(rig.time, seconds: 10, until: () => a != null && b != null);
      expect(_response(a), _data(<int>[0x41, 0x0C, 0x1A, 0xF8]));
      expect(_response(b), _data(<int>[0x41, 0x0D, 0x32]));
      expect(rig.transport.sent.toSet(), <String>{'010C', '010D'});
      expect(rig.transport.sent.length, 2);
    });

    test('abortFailsPendingRequest', () async {
      final _ClientRig rig = _ClientRig((String c) => null);
      ELMResult<ELMReply>? done;
      unawaited(
        rig.client
            .request('010C', timeout: const Duration(seconds: 30))
            .then((ELMResult<ELMReply> r) => done = r),
      );
      await pump(rig.time, seconds: 2, step: 0.01, until: () => rig.transport.sent.length == 1);
      rig.client.abort();
      await pump(rig.time, seconds: 3, step: 0.01, until: () => done != null);
      expect(_failure(done), ELMErrorKind.disconnected);
      // New requests fail until reset.
      final ELMResult<ELMReply> after =
          await rig.client.request('010D', timeout: const Duration(seconds: 1));
      expect(_failure(after), ELMErrorKind.disconnected);
    });
  });

  group('OBDSessionTests', () {
    test('connectsLearnsProtocolAndPolls', () async {
      final _SessionRig rig = _SessionRig(_responder);
      final bool ok = await rig.waitUntil(
        () => rig.hasSample(MetricID.rpm, 1726) && rig.hasSample(MetricID.coolant, 65),
      );
      await rig.session.stop();
      expect(ok, isTrue);
      expect(rig.learned(OBDProtocol.can11x500), isTrue);
      expect(rig.hasSample(MetricID.speed, 50), isTrue);
      // 0142 is not supported by the bitmap, so voltage comes from ATRV.
      expect(rig.hasSample(MetricID.voltage, 12.6), isTrue);
      // ATDPN was asked during negotiation.
      final List<String> sent = rig.transport.sent;
      expect(sent, contains('ATDPN'));
      // Init order.
      expect(sent, containsAllInOrder(<String>['ATZ', 'ATSP0', '0100']));
    });

    test('neverPollsUnsupportedPIDs', () async {
      final _SessionRig rig = _SessionRig(_responder);
      expect(await rig.waitForRPM(), isTrue);
      // Keep polling for 10 more virtual seconds; the unsupported PIDs must still never be sent.
      await pumpSession(rig.time, rig.transport, seconds: 10);
      await rig.session.stop();
      // The bitmaps do not include 0x42 and 0x40 is not advertised, so neither is ever sent.
      expect(rig.transport.sent, isNot(contains('0142')));
      expect(rig.transport.sent, isNot(contains('0140')));
    });

    test('repeatedNoDataDemotesPID', () async {
      final _SessionRig rig = _SessionRig(_responder);
      const MetricKey load = StandardMetric(MetricID.load);
      final bool ok = await rig.waitUntil(
        () => rig.events.any((SessionEvent e) => e is UnsupportedEvent && e.key == load),
      );
      await rig.session.stop();
      expect(ok, isTrue);
      // No sample was ever invented for it.
      expect(rig.events.any((SessionEvent e) => e is SampleEvent && e.sample.key == load), isFalse);
    });

    test('rememberedProtocolIsUsed', () async {
      final _SessionRig rig = _SessionRig(
        _responder,
        settings: const SessionSettings(rememberedProtocol: OBDProtocol.kwpFast),
      );
      await rig.waitForRPM();
      await rig.session.stop();
      expect(rig.transport.sent, contains('ATSP5'));
    });

    test('rawWriteServiceIsRejected', () async {
      final _SessionRig rig = _SessionRig(_responder);
      await rig.waitForRPM();
      SessionError? error;
      try {
        await rig.session.sendRaw('2E1234');
      } on SessionError catch (e) {
        error = e;
      }
      await rig.session.stop();
      expect(error?.kind, SessionErrorKind.rejected);
      expect(error?.rejection, const RawWriteService(0x2E));
      expect(rig.transport.sent, isNot(contains('2E1234')));
    });

    test('clearRefusedWhileEngineRunning', () async {
      final _SessionRig rig = _SessionRig(_responder);
      await rig.waitForRPM();
      ClearDTCError? refusal;
      bool done = false;
      unawaited(
        rig.session.clearDTCs(confirmed: true).then<void>(
          (_) => done = true,
          onError: (Object e) {
            if (e is ClearDTCError) refusal = e;
            done = true;
          },
        ),
      );
      await rig.waitUntil(() => done);
      await rig.session.stop();
      expect(refusal?.kind, ClearDTCErrorKind.engineRunning);
      expect(rig.transport.sent, isNot(contains('04')));
    });

    // Negotiation recovery (real-car bug: all-zero 0100 bitmap).

    test('zeroBitmapOnProtocol3FallsThroughTo5AndIsRemembered', () async {
      String current = '';
      final _SessionRig rig = _SessionRig((String c) {
        if (c.startsWith('ATSP')) current = c;
        if (c == '0100') {
          return MockTransport.reply(switch (current) {
            'ATSP3' => _zeroBitmap,
            'ATSP5' => _realBitmap,
            _ => 'UNABLE TO CONNECT',
          });
        }
        return _carReply(c, atdpn: '5');
      });
      final bool ok = await rig.waitForRPM();
      await rig.session.stop();
      expect(ok, isTrue);
      expect(rig.learned(OBDProtocol.kwpFast), isTrue);
      expect(rig.learned(OBDProtocol.iso9141), isFalse);
      expect(rig.transport.sent, contains('ATDPN'));
      expect(
        rig.events.any(
          (SessionEvent e) =>
              e is DiagnosticsEvent &&
              (e.diagnostics.protocolDescription ?? '').contains('ATDPN 5'),
        ),
        isTrue,
      );
    });

    test('staleRememberedProtocolRecoversInSameSession', () async {
      String current = '';
      final _SessionRig rig = _SessionRig(
        (String c) {
          if (c.startsWith('ATSP')) current = c;
          if (c == '0100') {
            return MockTransport.reply(current == 'ATSP0' ? _realBitmap : 'NO DATA');
          }
          return _carReply(c, atdpn: 'A6');
        },
        settings: const SessionSettings(rememberedProtocol: OBDProtocol.kwpFast),
      );
      final bool ok = await rig.waitForRPM();
      final List<String> sent = List<String>.of(rig.transport.sent);
      await rig.session.stop();
      expect(ok, isTrue);
      // One restart inside the same negotiation, no reconnect.
      expect(sent.where((String c) => c == 'ATZ').length, 2);
      expect(rig.transport.openCount, 1);
      expect(sent, containsAllInOrder(<String>['ATSP5', 'ATSP0']));
      expect(rig.learned(OBDProtocol.can11x500), isTrue);
    });

    test('directProbeWorksWhenEveryBitmapIsZero', () async {
      final _SessionRig rig = _SessionRig(
        (String c) =>
            c == '0100' ? MockTransport.reply(_zeroBitmap) : _carReply(c, atdpn: '3'),
      );
      final bool ok = await rig.waitUntil(
        () => rig.hasSample(MetricID.rpm, 1726) && rig.hasSample(MetricID.speed, 50),
      );
      final List<String> sent = List<String>.of(rig.transport.sent);
      await rig.session.stop();
      expect(ok, isTrue);
      expect(sent, contains('010C'));
      expect(sent, contains('010D'));
      expect(rig.transport.openCount, 1);
      // Direct-probe results are never remembered as a learned protocol.
      expect(rig.events.any((SessionEvent e) => e is ProtocolLearnedEvent), isFalse);
    });
  });
}
