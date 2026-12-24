// Port of SerialCharacteristicSelectorTests.swift.
import 'package:app/app/transport/serial_characteristic_selector.dart';
import 'package:flutter_test/flutter_test.dart';

const CharacteristicProp read = CharacteristicProp.read;
const CharacteristicProp write = CharacteristicProp.write;
const CharacteristicProp wwr = CharacteristicProp.writeWithoutResponse;
const CharacteristicProp notify = CharacteristicProp.notify;
const CharacteristicProp indicate = CharacteristicProp.indicate;

CharacteristicInfo info(
  String service,
  String uuid,
  Set<CharacteristicProp> properties,
) =>
    CharacteristicInfo(service: service, uuid: uuid, properties: properties);

void main() {
  group('SerialCharacteristicSelectorTests', () {
    test('no characteristics give no candidates', () {
      expect(
        SerialCharacteristicSelector.rank(const <CharacteristicInfo>[]),
        isEmpty,
      );
    });

    test('one characteristic for both directions', () {
      final ffe1 = info('FFE0', 'FFE1', {notify, wwr});
      final ranked = SerialCharacteristicSelector.rank([ffe1]);
      expect(ranked, hasLength(1));
      expect(ranked.first.write, ffe1);
      expect(ranked.first.notify, ffe1);
    });

    test('separate characteristics make a pair', () {
      final fff1 = info('FFF0', 'FFF1', {notify});
      final fff2 = info('FFF0', 'FFF2', {write, wwr});
      final ranked = SerialCharacteristicSelector.rank([fff1, fff2]);
      expect(ranked, hasLength(1));
      expect(ranked.first.write, fff2);
      expect(ranked.first.notify, fff1);
    });

    test('standard services are skipped', () {
      final ranked = SerialCharacteristicSelector.rank([
        info('1800', '2A00', {read, write, notify}),
        info('180A', '2A29', {read}),
        info('180F', '2A19', {read, notify}),
        info(
          '0000180A-0000-1000-8000-00805F9B34FB',
          '2A24',
          {read, notify, write},
        ),
      ]);
      expect(ranked, isEmpty);
    });

    test('order: known single, unknown single, pair', () {
      final pairN = info('FFF0', 'FFF1', {notify});
      final pairW = info('FFF0', 'FFF2', {wwr});
      final unknownSingle = info('AAAA', 'AAA1', {notify, write});
      final knownSingle = info('FFE0', 'FFE1', {notify, wwr});
      final ranked = SerialCharacteristicSelector.rank(
        [pairN, pairW, unknownSingle, knownSingle],
      );
      expect(ranked, hasLength(3));
      expect(ranked[0].write, knownSingle);
      expect(ranked[1].write, unknownSingle);
      expect(ranked[2].write, pairW);
      expect(ranked[2].notify, pairN);
    });

    test('normalized ids', () {
      const normalized = SerialCharacteristicSelector.normalized;
      const custom = 'E7810A71-73AE-499D-8C15-FAA9AEF0C3F2';
      expect(normalized('0000ffe0-0000-1000-8000-00805f9b34fb'), 'FFE0');
      expect(normalized('ffe0'), 'FFE0');
      expect(normalized(custom.toLowerCase()), custom);
    });

    test('read only and write only give nothing', () {
      final ranked = SerialCharacteristicSelector.rank([
        info('FFF0', 'FFF1', {read}),
        info('FFF0', 'FFF2', {write}),
      ]);
      expect(ranked, isEmpty);
    });

    test('indicate counts as notify', () {
      const service = '12345678-0000-0000-0000-000000000001';
      final ranked = SerialCharacteristicSelector.rank([
        info(service, 'AA', {indicate}),
        info(service, 'BB', {write}),
      ]);
      expect(ranked, hasLength(1));
    });
  });
}
