import 'package:flutter/widgets.dart';
import '../core/interfaces.dart';

/// Makes any [Observable] usable with ListenableBuilder.
class ObservableListenable implements Listenable {
  const ObservableListenable(this.source);
  final Observable source;
  @override
  void addListener(VoidCallback listener) => source.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => source.removeListener(listener);
  @override
  bool operator ==(Object other) =>
      other is ObservableListenable && identical(other.source, source);
  @override
  int get hashCode => identityHashCode(source);
}

class AppScope extends InheritedNotifier<ObservableListenable> {
  AppScope({super.key, required this.controller, required super.child})
      : super(notifier: ObservableListenable(controller));
  final AppController controller;

  /// Rebuilds the caller when the model changes (at most 20 times a second).
  static AppController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.controller;

  /// For callbacks and initState: no rebuild.
  static AppController read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.controller;
}
