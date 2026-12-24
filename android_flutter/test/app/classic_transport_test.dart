import 'package:app/app/transport/classic_transport.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_links.dart';

const AdapterRecord adapter =
    AdapterRecord(id: '00:11', name: 'V-LINK', kind: AdapterKind.classic);

class Rig {
  Rig({bool allowed = true}) {
    transport = ClassicTransport(
      adapter: adapter,
      link: link,
      radio: FakeBle(),
      time: time,
      onResolved: resolved.add,
      mayConnect: () async => allowed,
    );
    transport.states.listen(states.add);
    transport.inbound.listen(inbound.addAll);
  }

  final ManualTimeSource time = ManualTimeSource();
  final FakeClassic link = FakeClassic();
  final List<AdapterRecord> resolved = <AdapterRecord>[];
  final List<TransportState> states = <TransportState>[];
  final List<int> inbound = <int>[];
  late final ClassicTransport transport;

  Future<void> openNow() async {
    final opening = transport.open();
    await time.settle();
    await opening;
    await time.settle();
  }
}

Matcher throwsKind(TransportErrorKind kind) =>
    throwsA(isA<TransportError>().having((e) => e.kind, 'kind', kind));

void main() {
  group('ClassicTransport', () {
    test('connects', () async {
      final rig = Rig();
      await rig.openNow();
      expect(rig.link.opened, <String>['00:11']);
      expect(rig.states, const <TransportState>[
        TransportConnecting(),
        TransportConnected('V-LINK'),
      ]);
      expect(rig.resolved.single, adapter);
      expect(rig.time.pendingSleepers, 0);
    });

    test('bytes of an older connection are ignored', () async {
      final rig = Rig();
      await rig.openNow();
      rig.link
        ..receive('old', session: rig.link.session - 1)
        ..end('old', session: rig.link.session - 1)
        ..receive('41 05')
        ..receive(' 7B\r>');
      await rig.time.settle();
      expect(String.fromCharCodes(rig.inbound), '41 05 7B\r>');
      expect(rig.states.last, const TransportConnected('V-LINK'));
    });

    test('writes keep their order', () async {
      final rig = Rig();
      await rig.openNow();
      await Future.wait<void>(<Future<void>>[
        rig.transport.send(<int>[1, 2]),
        rig.transport.send(<int>[3]),
      ]);
      expect(rig.link.sent, <List<int>>[
        <int>[1, 2],
        <int>[3],
      ]);
    });

    test('a failed write says so', () async {
      final rig = Rig();
      await rig.openNow();
      rig.link.sendError = PlatformException(code: 'writeFailed');
      await expectLater(
        rig.transport.send(<int>[1]),
        throwsKind(TransportErrorKind.writeFailed),
      );
    });

    test('a lost connection comes back by itself', () async {
      final rig = Rig();
      await rig.openNow();
      rig.link.end('Connection lost');
      await rig.time.settle();
      expect(rig.states.skip(2), const <TransportState>[
        TransportDisconnected('Connection lost'),
        TransportConnecting(),
      ]);
      await rig.time.advance(by: const Duration(seconds: 2));
      expect(rig.states.last, const TransportConnected('V-LINK'));
      expect(rig.link.opened, hasLength(2));
    });

    test('a refused connection is tried again', () async {
      final rig = Rig();
      rig.link.openError =
          PlatformException(code: 'openFailed', message: 'Host is down');
      final opening = rig.transport.open();
      await rig.time.settle();
      expect(rig.states.last, const TransportDisconnected('Host is down'));
      rig.link.openError = null;
      await rig.time.advance(by: const Duration(seconds: 2));
      await opening;
      expect(rig.states.last, const TransportConnected('V-LINK'));
    });

    test('connecting has a time limit', () async {
      final rig = Rig();
      rig.link.absent = true;
      final check = expectLater(
        rig.transport.open(),
        throwsKind(TransportErrorKind.cancelled),
      );
      await rig.time.advance(by: ClassicTransport.connectLimit);
      expect(rig.states.last, const TransportDisconnected('Timed out'));
      expect(rig.link.closes, 1);
      await rig.transport.close();
      await check;
    });

    test('permission refused', () async {
      final rig = Rig(allowed: false);
      final check = expectLater(
        rig.transport.open(),
        throwsKind(TransportErrorKind.unavailable),
      );
      await rig.time.settle();
      await check;
      expect(rig.link.opened, isEmpty);
    });
  });
}
