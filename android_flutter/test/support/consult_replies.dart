// Consult II byte fixtures shared by the Consult tests (Swift: ConsultIISessionTests).

/// Valid one-byte frame (data 0x50) for any 22xxxx1 read; 110D stays silent ("NO DATA").
String consultGenericReply(String command) {
  if (command.length != 7 || !command.startsWith('22') || command == '22110D1') return 'NO DATA';
  final int? a = int.tryParse(command.substring(2, 4), radix: 16);
  final int? b = int.tryParse(command.substring(4, 6), radix: 16);
  if (a == null || b == null) return 'NO DATA';
  final List<int> bytes = <int>[0x84, 0xFC, 0x10, 0x62, a, b, 0x50];
  int sum = 0;
  for (final int x in bytes) {
    sum += x;
  }
  return <int>[...bytes, sum & 0xFF]
      .map((int x) => x.toRadixString(16).padLeft(2, '0').toUpperCase())
      .join();
}

const Map<String, String> consultReplies = <String, String>{
  '2212011': '85FC10621201006369',
  '2211011': '84FC10621101888C',
  '2211031': '84FC10621103AFB5',
  '2211021': '84FC106211021A1F',
  '2212091': '85FC10621209053346',
  '2213021': '85FC1062130220BFE7',
  '2211001': '83FC107F221242',
  '2211181': '84FC10621118888D', // bad checksum
};
