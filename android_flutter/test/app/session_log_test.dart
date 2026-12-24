import 'package:app/app/session_log.dart';
import 'package:app/core/interfaces.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime _date = DateTime.utc(2026);

LogEntry _entry(String message, [LogLevel level = LogLevel.debug]) =>
    LogEntry(_date, level, LogCategory.elm, message);

List<String> _messages(SessionLog log) =>
    <String>[for (final LogEntry entry in log.entries) entry.message];

void main() {
  test('a VIN reply is hidden, other replies stay raw', () {
    final SessionLog log = SessionLog()
      ..add(_entry('> 0902'))
      ..add(_entry('< 49 02 01 31 32 33'))
      ..add(_entry('< 49 02 02 34 35 36'))
      ..add(_entry('> 010C'))
      ..add(_entry('< 41 0C 1A F8'))
      ..add(_entry('0902: 49 02 01 31', LogLevel.warning));
    expect(_messages(log), <String>[
      '> 0902',
      '< ${SessionLog.hiddenVIN}',
      '< ${SessionLog.hiddenVIN}',
      '> 010C',
      '< 41 0C 1A F8',
      '0902: ${SessionLog.hiddenVIN}',
    ]);
  });

  test('KWP and UDS VIN requests are hidden too', () {
    for (final String command in <String>['1A81', '1A 90', '2181', '22F190', '0902 1']) {
      final SessionLog log = SessionLog()
        ..add(_entry('> $command'))
        ..add(_entry('< 5A 90 31 32'));
      expect(_messages(log).last, '< ${SessionLog.hiddenVIN}', reason: command);
    }
  });

  test('a full log keeps notes and the first reply of each command', () {
    final SessionLog log = SessionLog()
      ..add(_entry('protocol found: test', LogLevel.info))
      ..add(_entry('> 0100'))
      ..add(_entry('< 41 00 first'));
    for (int i = 0; i < 1000; i++) {
      log
        ..add(_entry('> 010C'))
        ..add(_entry('< 41 0C $i'));
    }
    final List<String> messages = _messages(log);
    expect(messages.length, SessionLog.capacity);
    expect(messages.take(5), <String>[
      'protocol found: test',
      '> 0100',
      '< 41 00 first',
      '> 010C',
      '< 41 0C 0',
    ]);
    expect(messages.last, '< 41 0C 999');
  });

  test('many notes still leave room for new traffic', () {
    final SessionLog log = SessionLog();
    for (int i = 0; i < 1000; i++) {
      log.add(_entry('note $i', LogLevel.info));
    }
    log.add(_entry('> 010C'));
    expect(log.entries.length, SessionLog.capacity);
    expect(_messages(log).last, '> 010C');
  });
}
