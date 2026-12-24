// background_session.dart. Keeps the connection alive in the background. Milestone 1: the app
// works while it is open.

import '../../core/interfaces.dart';

class InactiveBackgroundSession implements BackgroundSessionControl {
  const InactiveBackgroundSession();

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async {}
}
