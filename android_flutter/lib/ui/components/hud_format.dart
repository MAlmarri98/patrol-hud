/// Small text helpers shared by the screens. Plain Dart.
String _two(int value) => value.toString().padLeft(2, '0');

/// 14:05:09 in local time.
String hudTime(DateTime date) {
  final DateTime d = date.toLocal();
  return '${_two(d.hour)}:${_two(d.minute)}:${_two(d.second)}';
}

const List<String> _months = <String>[
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// 3 Aug 2026 in local time.
String hudDate(DateTime date) {
  final DateTime d = date.toLocal();
  return '${d.day} ${_months[d.month - 1]} ${d.year}';
}

/// Up to three decimals without trailing zeros, thousands separated: 7,000 or 14.2.
String hudNumber(double value) {
  if (!value.isFinite) return '--';
  String text = value.toStringAsFixed(3);
  text = text.replaceFirst(RegExp(r'\.?0+$'), '');
  final bool negative = text.startsWith('-');
  if (negative) text = text.substring(1);
  final int dot = text.indexOf('.');
  final String whole = dot < 0 ? text : text.substring(0, dot);
  final String rest = dot < 0 ? '' : text.substring(dot);
  final StringBuffer out = StringBuffer();
  for (int i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) out.write(',');
    out.write(whole[i]);
  }
  final String result = '$out$rest';
  return negative && result != '0' ? '-$result' : result;
}

/// Positive number typed with a dot or a comma; null when unusable.
double? hudParsePositive(String text) {
  final double? value = double.tryParse(text.trim().replaceAll(',', '.'));
  return value != null && value.isFinite && value > 0 ? value : null;
}
