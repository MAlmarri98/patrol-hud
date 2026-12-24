import 'package:app/app/services/alert_notifier.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late ManualTimeSource time;
  late List<AlertPost> posts;
  late AlertNotifier notifier;

  setUp(() {
    time = ManualTimeSource();
    posts = <AlertPost>[];
    notifier = AlertNotifier(time: time, post: (post) async => posts.add(post));
  });

  ActiveAlert alert(AlertLevel level, double value) => ActiveAlert(
        id: 'a1',
        metric: const StandardMetric(MetricID.coolant),
        level: level,
        value: value,
        since: time.now(),
      );

  void publish(AlertTransition transition) =>
      notifier.publish(VehicleSnapshot(updated: time.now()), [transition]);

  test('text of a warning and of a critical alert', () {
    publish(AlertRaised(alert(AlertLevel.warning, 104.6)));
    publish(AlertEscalated(alert(AlertLevel.critical, 112)));
    expect(posts, const [
      AlertPost(
        id: 'alert-a1',
        title: 'Warning: Coolant',
        body: 'Coolant 105 °C',
        critical: false,
      ),
      AlertPost(
        id: 'alert-a1',
        title: 'CRITICAL: Coolant',
        body: 'Coolant 112 °C',
        critical: true,
      ),
    ]);
  });

  test('the same alert is quiet during the cooldown', () async {
    notifier.configure(cooldown: const Duration(seconds: 60));
    publish(AlertRaised(alert(AlertLevel.warning, 105)));
    publish(const AlertCleared('a1'));
    await time.advance(by: const Duration(seconds: 30));
    publish(AlertRaised(alert(AlertLevel.warning, 105)));
    expect(posts, hasLength(1));
    await time.advance(by: const Duration(seconds: 31));
    publish(AlertRaised(alert(AlertLevel.warning, 105)));
    expect(posts, hasLength(2));
  });

  test('every value has its unit', () {
    String text(MetricID id, double v) =>
        AlertNotifier.valueText(StandardMetric(id), v);
    expect(text(MetricID.rpm, 5200), '5200 rpm');
    expect(text(MetricID.speed, 121), '121 km/h');
    expect(text(MetricID.voltage, 11.84), '11.8 V');
    expect(text(MetricID.boost, 1.5), '1.50 bar');
    expect(text(MetricID.baro, 95), '95 kPa');
  });
}
