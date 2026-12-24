import '../core/interfaces.dart';

/// The last 500 log entries for the log screen and the shared log.
///
/// Raw polling traffic would push the interesting lines out within a minute, so when the log is
/// full, notes and the first reply to each command stay longest. A VIN is replaced before storing.
class SessionLog {
  static const int capacity = 500;
  static const int _maxPinned = 250;
  static const String hiddenVIN = '[VIN hidden]';

  /// Requests whose reply holds the VIN: OBD-II 09 02, KWP2000 1A 81/90 and 21 81, UDS 22 F1 90.
  static const List<String> _vinRequests = <String>['0902', '1A81', '1A90', '2181', '22F190'];

  final List<({LogEntry entry, bool pinned})> _items = <({LogEntry entry, bool pinned})>[];
  final Set<String> _seenCommands = <String>{};
  List<LogEntry>? _view;
  int _pinnedCount = 0;
  bool _hidingReplies = false;
  bool _pinningReplies = false;

  /// Oldest first.
  List<LogEntry> get entries => _view ??= List<LogEntry>.unmodifiable(
        _items.map((({LogEntry entry, bool pinned}) item) => item.entry),
      );

  /// Call at the start of a session: the first reply to each command counts again.
  void beginSession() {
    _seenCommands.clear();
    _hidingReplies = false;
    _pinningReplies = false;
  }

  void add(LogEntry entry) {
    final String message = entry.message;
    LogEntry stored = entry;
    bool pinned = entry.level != LogLevel.debug;
    if (message.startsWith('> ')) {
      final String command = message.substring(2);
      _hidingReplies = _asksForVIN(command);
      _pinningReplies = _seenCommands.add(command);
      pinned = pinned || _pinningReplies;
    } else if (message.startsWith('< ')) {
      pinned = pinned || _pinningReplies;
      if (_hidingReplies) stored = _replacing(entry, '< $hiddenVIN');
    } else {
      final String clean = masked(message);
      if (clean != message) stored = _replacing(entry, clean);
    }
    _items.add((entry: stored, pinned: pinned));
    if (pinned) _pinnedCount += 1;
    _trim();
    _view = null;
  }

  /// Hides the reply in a "command: raw reply" text when the command asks for the VIN.
  String masked(String text) {
    final int colon = text.indexOf(':');
    if (colon <= 0 || !_asksForVIN(text.substring(0, colon))) return text;
    return '${text.substring(0, colon)}: $hiddenVIN';
  }

  static bool _asksForVIN(String command) {
    final String compact = command.replaceAll(' ', '').toUpperCase();
    return _vinRequests.any(compact.startsWith);
  }

  static LogEntry _replacing(LogEntry entry, String message) =>
      LogEntry(entry.date, entry.level, entry.category, message);

  void _trim() {
    while (_items.length > capacity) {
      int index = 0;
      if (_pinnedCount <= _maxPinned) {
        final int found = _items.indexWhere((({LogEntry entry, bool pinned}) item) => !item.pinned);
        if (found >= 0) index = found;
      }
      if (_items.removeAt(index).pinned) _pinnedCount -= 1;
    }
  }
}
