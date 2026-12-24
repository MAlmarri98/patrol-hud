// Port of ELM327Tests/ParsingTests.swift.

import 'dart:convert';

import 'package:app/core/elm/obd_protocol.dart';
import 'package:app/core/elm/response_accumulator.dart';
import 'package:app/core/elm/response_parser.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/dtc.dart';
import 'package:flutter_test/flutter_test.dart';

List<List<int>> _payloads(ELMResponse response) => switch (response) {
      ELMData(:final List<List<int>> payloads) => payloads,
      _ => throw StateError('expected data, got $response'),
    };

String _message(ELMResponse response) => switch (response) {
      ELMErrorResponse(:final String message) => message,
      _ => throw StateError('expected an error, got $response'),
    };

void main() {
  group('ResponseAccumulatorTests', () {
    test('singleResponse', () {
      final a = ResponseAccumulator();
      final out = a.append('41 0C 1A F8\r\r>'.codeUnits);
      expect(out.length, 1);
      expect(out[0].contains('41 0C 1A F8'), isTrue);
    });

    test('splitAcrossChunks', () {
      final a = ResponseAccumulator();
      expect(a.append('41 0C '.codeUnits).isEmpty, isTrue);
      expect(a.hasPartial, isTrue);
      expect(a.append('1A F8\r'.codeUnits).isEmpty, isTrue);
      final out = a.append('\r>'.codeUnits);
      expect(out.length, 1);
      expect(out[0].contains('1A F8'), isTrue);
      expect(a.hasPartial, isFalse);
    });

    test('splitInsideByte', () {
      final a = ResponseAccumulator();
      a.append('41 0C 1'.codeUnits);
      final out = a.append('A F8\r\r>'.codeUnits);
      expect(out.length, 1);
      expect(out[0].contains('1A F8'), isTrue);
    });

    test('twoResponsesInOneChunk', () {
      final a = ResponseAccumulator();
      final out = a.append('OK\r\r>OK\r\r>'.codeUnits);
      expect(out.length, 2);
    });

    test('nullBytesStripped', () {
      final a = ResponseAccumulator();
      final out = a.append(<int>[0x4F, 0x00, 0x4B, 0x0D, 0x0D, 0x3E]);
      expect(out.length, 1);
      expect(out[0].contains('OK'), isTrue);
      expect(out[0].contains('\u0000'), isFalse);
    });

    test('resetDropsPartial', () {
      final a = ResponseAccumulator();
      a.append('garb'.codeUnits);
      a.reset();
      final out = a.append('OK\r>'.codeUnits);
      expect(out.length, 1);
      expect(out[0].contains('garb'), isFalse);
    });
  });

  group('ResponseParserTests', () {
    test('rpmSpaced', () {
      expect(ResponseParser.parse('41 0C 1A F8\n', command: '010C'), ELMData(<List<int>>[<int>[0x41, 0x0C, 0x1A, 0xF8]]));
    });

    test('unspacedHex', () {
      expect(ResponseParser.parse('410C1AF8', command: '010C'), ELMData(<List<int>>[<int>[0x41, 0x0C, 0x1A, 0xF8]]));
    });

    test('echoStripped', () {
      expect(ResponseParser.parse('010C\n41 0C 1A F8', command: '010C'), ELMData(<List<int>>[<int>[0x41, 0x0C, 0x1A, 0xF8]]));
    });

    test('searchingStripped', () {
      final raw = 'SEARCHING...\n41 00 BE 1F A8 13';
      expect(ResponseParser.parse(raw, command: '0100'), ELMData(<List<int>>[<int>[0x41, 0x00, 0xBE, 0x1F, 0xA8, 0x13]]));
    });

    test('busInitOKStripped', () {
      final raw = 'BUS INIT: OK\n41 00 BE 1F A8 13';
      expect(ResponseParser.parse(raw, command: '0100'), ELMData(<List<int>>[<int>[0x41, 0x00, 0xBE, 0x1F, 0xA8, 0x13]]));
    });

    test('busInitError', () {
      expect(ResponseParser.parse('BUS INIT: ...ERROR', command: '0100'), const ELMBusInitError());
      expect(ResponseParser.parse('BUS INIT: ERROR', command: '0100'), const ELMBusInitError());
    });

    test('noData', () {
      expect(ResponseParser.parse('NO DATA', command: '0142'), const ELMNoData());
    });

    test('unableToConnect', () {
      expect(ResponseParser.parse('SEARCHING...\nUNABLE TO CONNECT', command: '0100'), const ELMUnableToConnect());
    });

    test('stopped', () {
      expect(ResponseParser.parse('STOPPED', command: '010C'), const ELMStopped());
    });

    test('otherAdapterConditions', () {
      expect(ResponseParser.parse('CAN ERROR', command: '010C'), const ELMCanError());
      expect(ResponseParser.parse('BUFFER FULL', command: '010C'), const ELMBufferFull());
      expect(ResponseParser.parse('BUS BUSY', command: '010C'), const ELMBusBusy());
    });

    test('unknownCommand', () {
      expect(ResponseParser.parse('?', command: 'ATXX'), const ELMUnknownCommand());
      expect(ResponseParser.parse('?', command: '010C'), const ELMUnknownCommand());
    });

    test('atOK', () {
      expect(ResponseParser.parse('OK', command: 'ATE0'), const ELMOk());
      expect(ResponseParser.parse('ATE0\nOK', command: 'ATE0'), const ELMOk());
    });

    test('atText', () {
      expect(ResponseParser.parse('ELM327 v1.5', command: 'ATI'), const ELMText('ELM327 v1.5'));
      expect(ResponseParser.parse('12.6V', command: 'ATRV'), const ELMText('12.6V'));
      expect(ResponseParser.parse('A6', command: 'ATDPN'), const ELMText('A6'));
    });

    test('multipleEcuLines', () {
      final raw = '41 0C 1A F8\n41 0C 1B 00';
      expect(ResponseParser.parse(raw, command: '010C'), ELMData(<List<int>>[<int>[0x41, 0x0C, 0x1A, 0xF8], <int>[0x41, 0x0C, 0x1B, 0x00]]));
    });

    test('canMultiFrameVIN', () {
      final raw = '013\n0: 49 02 01 57 41 55\n1: 5A 5A 5A 38 4B 39 41\n2: 31 32 33 34 35 36';
      final r = ResponseParser.parse(raw, command: '0902');
      final List<List<int>> lines = _payloads(r);
      expect(lines.length, 1);
      expect(lines[0].sublist(0, 4), <int>[0x49, 0x02, 0x01, 0x57]);
      expect(lines[0].length, 19);
    });

    test('canMultiFrameDTCs', () {
      final raw = '00A\n0: 43 04 01 33 04 20\n1: 01 05 C1 00';
      final r = ResponseParser.parse(raw, command: '03');
      final List<List<int>> lines = _payloads(r);
      final dtcs = DTCDecoder.decodeResponses(lines, kind: DTCKind.stored);
      expect(dtcs.map((DTC d) => d.code).toList(), <String>['P0133', 'P0420', 'P0105', 'U0100']);
    });

    test('mode03Prefix', () {
      expect(ResponseParser.parse('43 00', command: '03'), ELMData(<List<int>>[<int>[0x43, 0x00]]));
      expect(ResponseParser.parse('47 00', command: '07'), ELMData(<List<int>>[<int>[0x47, 0x00]]));
    });

    test('mismatchIsFlagged', () {
      // A late answer to a previous request must not be accepted for 0105.
      expect(ResponseParser.parse('41 0C 1A F8', command: '0105'), const ELMErrorResponse(ResponseParser.mismatchMessage));
    });

    test('negativeResponse', () {
      final r = ResponseParser.parse('7F 22 11', command: '221234');
      final String message = _message(r);
      expect(message.contains('7F'), isTrue);
      expect(message, isNot(ResponseParser.mismatchMessage));
    });

    test('mode22UsesThreeByteId', () {
      expect(ResponseParser.parse('62 12 34 56', command: '221234'), ELMData(<List<int>>[<int>[0x62, 0x12, 0x34, 0x56]]));
      expect(ResponseParser.parse('62 12 99 56', command: '221234'), const ELMErrorResponse(ResponseParser.mismatchMessage));
    });

    test('nonHexJunkIsError', () {
      final r = ResponseParser.parse('GARBAGE!', command: '010C');
      expect(r, isA<ELMErrorResponse>());
    });

    test('lowercaseAccepted', () {
      expect(ResponseParser.parse('41 0c 1a f8', command: '010C'), ELMData(<List<int>>[<int>[0x41, 0x0C, 0x1A, 0xF8]]));
    });
  });

  group('OBDProtocolTests', () {
    test('atdpnParsing', () {
      expect(obdProtocolFromATDPN('A6'), OBDProtocol.can11x500);
      expect(obdProtocolFromATDPN('6'), OBDProtocol.can11x500);
      expect(obdProtocolFromATDPN(' a3\r'), OBDProtocol.iso9141);
      expect(obdProtocolFromATDPN('A5'), OBDProtocol.kwpFast);
      expect(obdProtocolFromATDPN('4'), OBDProtocol.kwpSlow);
      expect(obdProtocolFromATDPN('0'), OBDProtocol.auto);
      expect(obdProtocolFromATDPN(''), isNull);
      expect(obdProtocolFromATDPN('AUTO'), isNull);
      expect(obdProtocolFromATDPN('ZZ'), isNull);
      expect(obdProtocolFromATDPN('B'), isNull);
    });

    test('classification', () {
      for (final OBDProtocol p in <OBDProtocol>[OBDProtocol.iso9141, OBDProtocol.kwpSlow, OBDProtocol.kwpFast]) {
        expect(p.isKLine, isTrue);
        expect(p.isCAN, isFalse);
      }
      for (final OBDProtocol p in <OBDProtocol>[OBDProtocol.can11x500, OBDProtocol.can29x500, OBDProtocol.can11x250, OBDProtocol.can29x250]) {
        expect(p.isCAN, isTrue);
        expect(p.isKLine, isFalse);
      }
      expect(OBDProtocol.j1850pwm.isCAN, isFalse);
      expect(OBDProtocol.auto.isCAN, isFalse);
    });

    test('timeouts', () {
      expect(OBDProtocol.iso9141.initTimeout >= const Duration(seconds: 10), isTrue);
      expect(OBDProtocol.kwpSlow.initTimeout >= const Duration(seconds: 10), isTrue);
      expect(OBDProtocol.can11x500.initTimeout < OBDProtocol.kwpSlow.initTimeout, isTrue);
      expect(OBDProtocol.kwpFast.requestTimeout > OBDProtocol.can11x500.requestTimeout, isTrue);
    });

    test('headers', () {
      expect(OBDProtocol.auto.defaultHeader, isNull);
      expect(OBDProtocol.can11x500.defaultHeader, '7DF');
      expect(OBDProtocol.iso9141.defaultHeader, '686AF1');
      expect(OBDProtocol.kwpFast.defaultHeader, 'C133F1');
    });

    test('codable', () {
      final String data = jsonEncode(OBDProtocol.kwpFast.name);
      expect(OBDProtocol.values.byName(jsonDecode(data) as String), OBDProtocol.kwpFast);
    });
  });
}
