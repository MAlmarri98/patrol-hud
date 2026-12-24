// Text helpers shared by the Trips and acceleration screens.
import 'dart:async';

import '../components/hud_format.dart';

/// "3 Aug 2026 at 14:05" in local time.
String hudDateTime(DateTime date) {
  final DateTime d = date.toLocal();
  final String h = d.hour.toString().padLeft(2, '0');
  final String m = d.minute.toString().padLeft(2, '0');
  return '${hudDate(date)} at $h:$m';
}

/// "1h 05m" from one hour on, else "5m 09s".
String tripDurationText(Duration duration) {
  final int t = (duration.inMilliseconds / 1000).round();
  final int h = t ~/ 3600;
  final int m = (t % 3600) ~/ 60;
  final int s = t % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '${h}h ${two(m)}m' : '${m}m ${two(s)}s';
}

/// Error text without the "Exception: " that Dart puts in front.
String errorText(Object error) {
  if (error is TimeoutException) return 'It took too long.';
  final String text = '$error';
  return text.startsWith('Exception: ') ? text.substring(11) : text;
}
