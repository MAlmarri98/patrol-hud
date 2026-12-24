/// Lets waiting microtasks and stream events run. No real waiting.
Future<void> drain() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}
