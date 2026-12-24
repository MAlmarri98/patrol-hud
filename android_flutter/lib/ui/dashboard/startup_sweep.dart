import 'dart:async';

import '../../app/app_scope.dart';
import '../kit/material.dart';
import 'gauge_motion.dart';

/// Runs the startup sweep once per app launch for the gauges inside [child].
class StartupSweep extends StatefulWidget {
  const StartupSweep({super.key, required this.child});

  final Widget child;

  @override
  State<StartupSweep> createState() => _StartupSweepState();
}

class _StartupSweepState extends State<StartupSweep> {
  SweepClock? _clock;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (SweepClock.hasPlayed) return;
    SweepClock.markPlayed();
    _clock = SweepClock(AppScope.read(context).services.time.now());
    _timer = Timer(
      Duration(milliseconds: (SweepClock.totalDuration * 1000).round()),
      () {
        if (mounted) setState(() => _clock = null);
      },
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SweepScope(clock: _clock, child: widget.child);
}
