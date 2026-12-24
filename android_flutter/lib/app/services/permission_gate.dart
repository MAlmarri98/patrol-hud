// permission_gate.dart. Android answers only one permission window at a time and refuses a second
// one that is asked for meanwhile. The questions of different plugins therefore wait in line here.

abstract final class PermissionGate {
  static Future<void> _last = Future<void>.value();

  static Future<T> run<T>(Future<T> Function() ask) {
    final Future<T> result = _last.then((_) => ask());
    _last = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
