// Port of SimulatedELM327Tests.swift. Self-contained: does not use the ELM327 parser, only the raw wire text.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:app/core/sim/sim_support.dart';
import 'package:app/core/sim/simulated_elm327.dart';
import 'package:flutter_test/flutter_test.dart';

final class SimRig {
  factory SimRig(Scenario scenario, [SimOptions options = const SimOptions()]) {
    final ManualTimeSource time = ManualTimeSource();
    return SimRig._(time, SimulatedELM327(scenario: scenario, options: options, time: time));
  }

  SimRig._(this.time, this.sim) {
    final StreamSubscription<Uint8List> sub = sim.inbound.listen((Uint8List chunk) {
      text += utf8.decode(chunk);
      chunkSizes.add(chunk.length);
    });
    addTearDown(sub.cancel);
  }

  final ManualTimeSource time;
  final SimulatedELM327 sim;
  String text = '';
  List<int> chunkSizes = <int>[];

  void clear() {
    text = '';
    chunkSizes = <int>[];
  }

  Future<void> open() => sim.open();

  /// Sends one command and advances virtual time until the ">" prompt arrives (max 20 virtual seconds).
  Future<String> request(String cmd) async {
    clear();
    await sim.send(utf8.encode('$cmd\r'));
    for (int i = 0; i < 200; i++) {
      await time.advance(by: const Duration(milliseconds: 100));
      if (text.endsWith('>')) return text;
    }
    fail('request($cmd) saw no ">" prompt within 20 virtual s');
  }

  /// Reply with echo, prompt and blank lines removed, split into trimmed lines.
  Future<List<String>> lines(String cmd) async {
    final String raw = await request(cmd);
    return raw
        .replaceAll('>', '')
        .split(RegExp(r'[\r\n]'))
        .map((String l) => l.trim())
        .where((String l) => l.isNotEmpty)
        .toList();
  }

  Future<List<int>> bytes(String cmd) async {
    final List<String> l = await lines(cmd);
    return SimHex.parse((l.isEmpty ? '' : l.last).replaceAll(' ', ''));
  }

  Future<void> quietSetup() async {
    await open();
    for (final String c in <String>['ATZ', 'ATE0', 'ATL0', 'ATS0', 'ATH0']) {
      await request(c);
    }
  }

  /// Sends a command without waiting for the reply, returning once the simulator is in its latency sleep.
  Future<void> sendAndAwaitSleep(String cmd) async {
    clear();
    await sim.send(utf8.encode('$cmd\r'));
    await time.settle();
    expect(time.pendingSleepers, greaterThan(0), reason: 'simulator never started its latency sleep');
  }

  Future<void> advance(double s) => time.advance(by: Duration(milliseconds: (s * 1000).truncate()));
}

final Matcher _throwsNotConnected = throwsA(
  isA<TransportError>().having((TransportError e) => e.kind, 'kind', TransportErrorKind.notConnected),
);

bool _is4100(String line) => line.startsWith('41 00') || line.startsWith('4100');

void main() {
  test('echoUntilATE0', () async {
    final SimRig r = SimRig(Scenario.idle);
    await r.open();
    final String first = await r.request('ATE0');
    expect(first, startsWith('ATE0\r'));
    expect(first, contains('OK'));
    final String second = await r.request('ATL0');
    expect(second, isNot(contains('ATL0')));
    expect(second, contains('OK'));
    expect(await r.lines('ATS0'), <String>['OK']);
    expect(await r.lines('ATH0'), <String>['OK']);
  });

  test('replyFormatEndsWithPrompt', () async {
    final SimRig r = SimRig(Scenario.idle);
    await r.open();
    await r.request('ATE0');
    expect(await r.request('ATI'), 'ELM327 v1.5\r\n\r\n>');
    await r.request('ATL0');
    expect(await r.request('ATI'), 'ELM327 v1.5\r\r>');
  });

  test('unknownCommandsAnswerQuestionMark', () async {
    final SimRig r = SimRig(Scenario.idle);
    await r.quietSetup();
    expect(await r.lines('ATXYZ'), <String>['?']);
    expect(await r.lines('HELLO'), <String>['?']);
    expect(await r.lines('ATSP9'), <String>['OK']);
    expect(await r.lines('ATSPZ'), <String>['?']);
  });

  test('autoDetectSearchesThenAnswersAndReportsProtocol', () async {
    final SimRig r = SimRig(Scenario.idle);
    await r.quietSetup();
    expect(await r.lines('ATSP0'), <String>['OK']);
    expect(await r.lines('ATDPN'), <String>['A0']);
    final List<String> l = await r.lines('0100');
    expect(l.first, 'SEARCHING...');
    expect(_is4100(l.last), isTrue);
    expect(await r.lines('ATDPN'), <String>['A6']);
  });

  test('bitmapsMatchActualPIDAnswers', () async {
    final SimRig r = SimRig(Scenario.idle);
    await r.quietSetup();
    final Set<int> supported = <int>{};
    for (final int base in <int>[0x00, 0x20, 0x40]) {
      final List<int> b = await r.bytes('01${SimHex.byte(base)}');
      expect(b, hasLength(6));
      for (int off = 1; off <= 32; off++) {
        if (b[2 + (off - 1) ~/ 8] & (0x80 >> ((off - 1) % 8)) != 0) supported.add(base + off);
      }
    }
    expect(supported, containsAll(<int>[0x20, 0x40, 0x42]));
    for (int pid = 1; pid <= 0x5F; pid++) {
      if (pid == 0x20 || pid == 0x40) continue;
      final List<String> l = await r.lines('01${SimHex.byte(pid)}');
      expect(l.last != 'NO DATA', supported.contains(pid), reason: 'pid $pid');
    }
  });

  test('idleValuesDecodeWithStandardFormulas', () async {
    final SimRig r = SimRig(Scenario.idle);
    await r.quietSetup();
    final List<int> rpm = await r.bytes('010C');
    expect(rpm, hasLength(4));
    expect((256 * rpm[2] + rpm[3]) / 4, closeTo(750, 40));
    expect((await r.bytes('0105'))[2] - 40, 90);
    final List<int> volt = await r.bytes('0142');
    expect((256 * volt[2] + volt[3]) / 1000, closeTo(14.0, 0.05));
    expect((await r.bytes('010D'))[2], 0);
  });

  test('coldStartCoolantWarmsUp', () async {
    final SimRig r = SimRig(Scenario.coldStart);
    await r.quietSetup();
    expect((await r.bytes('0105'))[2] - 40, closeTo(15, 2.99));
    await r.advance(100);
    final int t = (await r.bytes('0105'))[2] - 40;
    expect(t, greaterThan(50));
    expect(t, lessThan(62));
  });

  test('drivingSpeedFollowsCycle', () async {
    final SimRig r = SimRig(Scenario.driving);
    await r.quietSetup();
    expect((await r.bytes('010D'))[2], lessThan(5));
    await r.advance(30);
    final int s = (await r.bytes('010D'))[2];
    expect(s, greaterThan(100));
    expect(s, lessThanOrEqualTo(112));
  });

  test('overheatingCrossesCriticalCoolant', () async {
    final SimRig r = SimRig(Scenario.overheating);
    await r.quietSetup();
    expect((await r.bytes('0105'))[2] - 40, inInclusiveRange(94, 97));
    await r.advance(100);
    expect((await r.bytes('0105'))[2] - 40, greaterThan(112));
  });

  test('lowVoltageReportsLowVoltsOnPIDAndATRV', () async {
    final SimRig r = SimRig(Scenario.lowVoltage);
    await r.quietSetup();
    final List<int> v = await r.bytes('0142');
    expect((256 * v[2] + v[3]) / 1000, closeTo(12.4, 0.05));
    expect(await r.lines('ATRV'), <String>['12.4V']);
  });

  test('missingPID42IsNoDataAndNotAdvertised', () async {
    final SimRig r = SimRig(Scenario.idle, const SimOptions(supportsPID42: false));
    await r.quietSetup();
    expect((await r.lines('0142')).last, 'NO DATA');
    expect((await r.lines('0140')).last, 'NO DATA');
    final List<int> b = await r.bytes('0120');
    expect(b, hasLength(6));
    // Chain bit for 0140 (last bit of 0120's map) must be clear.
    expect(b[5] & 0x01, 0);
    expect((await r.lines('ATRV')).last, endsWith('V'));
  });

  test('kLineVariantRejectsAutoDetect', () async {
    final SimRig r = SimRig(
      Scenario.idle,
      const SimOptions(failAutoDetect: true, workingProtocol: OBDProtocol.kwpFast),
    );
    await r.quietSetup();
    expect(await r.lines('ATSP0'), <String>['OK']);
    expect(await r.lines('0100'), <String>['SEARCHING...', 'UNABLE TO CONNECT']);
    expect((await r.lines('ATSP3')).first, 'OK');
    expect((await r.lines('0100')).last, 'BUS INIT: ...ERROR');
    expect(await r.lines('ATSP5'), <String>['OK']);
    final List<String> ok = await r.lines('0100');
    expect(ok.first, 'BUS INIT: ...OK');
    expect(_is4100(ok.last), isTrue);
    expect(await r.lines('ATDPN'), <String>['5']);
  });

  test('kLineSlowInitDelaysFirstReply', () async {
    final SimRig r = SimRig(Scenario.idle, const SimOptions(workingProtocol: OBDProtocol.iso9141));
    await r.quietSetup();
    await r.lines('ATSP3');
    await r.sendAndAwaitSleep('0100');
    await r.advance(2);
    expect(r.text, isEmpty);
    await r.advance(2);
    expect(r.text, contains('BUS INIT'));
  });

  test('canDTCsUseMultiFrameAndClearEmptiesThem', () async {
    final SimRig r = SimRig(Scenario.idle);
    await r.quietSetup();
    await r.lines('ATS1');
    await r.lines('0100'); // SEARCHING... appears on the first bus request; get it out of the way
    // 3 stored codes = 6 bytes + 43 + count -> 8 bytes -> multi-frame.
    final List<String> l = await r.lines('03');
    expect(l, hasLength(3));
    expect(l.first, '008');
    expect(l[1], startsWith('0:'));
    expect(l[2], startsWith('1:'));
    expect(await r.lines('07'), hasLength(1)); // single P0171 -> single frame
    expect((await r.lines('04')).last, startsWith('44'));
    expect((await r.lines('03')).last, startsWith('43 00'));
  });

  test('kLineDTCsHaveNoCountByteAndPadding', () async {
    final SimRig r = SimRig(
      Scenario.idle,
      const SimOptions(failAutoDetect: true, workingProtocol: OBDProtocol.kwpFast),
    );
    await r.quietSetup();
    await r.lines('ATS1');
    await r.lines('ATSP5');
    await r.lines('0100');
    expect(await r.lines('03'), <String>['43 01 28 04 20 04 55']);
    await r.lines('04');
    expect(await r.lines('03'), <String>['43 00 00 00 00 00 00']);
  });

  test('headersOnShowEcuAddress', () async {
    final SimRig r = SimRig(Scenario.idle);
    await r.quietSetup();
    expect(await r.lines('ATS1'), <String>['OK']);
    expect(await r.lines('ATH1'), <String>['OK']);
    expect((await r.lines('0100')).last, startsWith('7E8 06 41 00'));
  });

  test('chunksRespectConfiguredBoundsAndAreDeterministic', () async {
    Future<List<int>> run() async {
      final SimRig r = SimRig(Scenario.idle, const SimOptions(splitChunkMin: 2, splitChunkMax: 4, seed: 42));
      await r.open();
      await r.request('ATI');
      return r.chunkSizes;
    }

    final List<int> a = await run();
    final List<int> b = await run();
    expect(a, b);
    expect(a.length, greaterThan(1));
    expect(a.take(a.length - 1), everyElement(inInclusiveRange(2, 4)));
  });

  test('responseLatencyIsHonoured', () async {
    final SimRig r = SimRig(Scenario.idle, const SimOptions(responseLatency: Duration(milliseconds: 500)));
    await r.open();
    await r.sendAndAwaitSleep('ATI');
    await r.advance(0.3);
    expect(r.text, isEmpty);
    await r.advance(0.3);
    expect(r.text, contains('ELM327'));
  });

  test('sendBeforeOpenThrows', () async {
    final SimRig r = SimRig(Scenario.idle);
    await expectLater(r.sim.send(<int>[65]), _throwsNotConnected);
  });

  test('atzResetsBusAndEcho', () async {
    final SimRig r = SimRig(Scenario.idle);
    await r.quietSetup();
    await r.lines('0100');
    expect(await r.lines('ATDPN'), <String>['A6']);
    expect(await r.request('ATZ'), contains('ELM327 v1.5'));
    expect(await r.request('ATI'), startsWith('ATI')); // echo back on
  });

  test('scenarioSwitchTakesEffect', () async {
    final SimRig r = SimRig(Scenario.idle);
    await r.quietSetup();
    expect((await r.bytes('0105'))[2] - 40, 90);
    r.sim.setScenario(Scenario.overheating);
    await r.advance(100);
    expect((await r.bytes('0105'))[2] - 40, greaterThan(112));
  });

  test('disconnectionScenarioFailsOpenThenDropsAfterInterval', () async {
    final SimRig r = SimRig(Scenario.disconnection);
    final List<TransportState> log = <TransportState>[];
    final StreamSubscription<TransportState> sub = r.sim.states.listen(log.add);
    addTearDown(sub.cancel);
    bool lost() =>
        log.any((TransportState s) => s is TransportDisconnected && s.reason == 'Simulated link loss');

    for (int i = 0; i < 2; i++) {
      await expectLater(r.sim.open(), _throwsNotConnected);
    }
    await r.sim.open();
    await r.time.settle();
    expect(r.time.pendingSleepers, greaterThanOrEqualTo(1));
    await r.sim.send(utf8.encode('ATI\r')); // link is usable
    await r.advance(19);
    expect(lost(), isFalse);
    await r.advance(2);
    expect(lost(), isTrue);
    await expectLater(r.sim.send(<int>[65]), _throwsNotConnected);
    // Failures start over after each drop.
    await expectLater(r.sim.open(), _throwsNotConnected);
  });

  test('demoFeedsOilTemperatureAndManifoldPressure', () async {
    final SimRig r = SimRig(Scenario.idle);
    await r.quietSetup();
    expect(await r.bytes('015C'), <int>[0x41, 0x5C, 132]); // 92 deg C
    final List<int> map = await r.bytes('010B');
    expect(map, hasLength(3));
    expect(map[2], greaterThan(30));
    expect(map[2], lessThan(60)); // idle vacuum, kPa
    expect(await r.bytes('0133'), <int>[0x41, 0x33, 101]);
    final List<int> bitmap = await r.bytes('0140');
    expect(bitmap, hasLength(6));
    expect(bitmap[5] & 0x10, isNot(0)); // 0x5C advertised
  });
}
