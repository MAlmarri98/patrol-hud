import 'package:app/core/interfaces.dart';
import 'package:app/ui/dashboard/pages/dashboard_pager.dart';
import 'package:app/ui/kit/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dashboard_test_support.dart';

const Size _size = Size(400, 800);

class _Host extends StatefulWidget {
  const _Host({super.key, this.isEditing = false});

  final bool isEditing;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  DashboardPageID page = DashboardPageID.main;
  final List<bool> moving = <bool>[];

  void show(DashboardPageID value) => setState(() => page = value);

  @override
  Widget build(BuildContext context) => MaterialApp(
        home: Scaffold(
          body: DashboardPager(
            page: page,
            onPageChanged: show,
            onMovingChanged: moving.add,
            isEditing: widget.isEditing,
            width: _size.width,
            isSideways: false,
            main: const Center(child: Text('one')),
            extra: const Center(child: Text('two')),
          ),
        ),
      );
}

void main() {
  Future<_HostState> open(WidgetTester tester, {bool isEditing = false}) async {
    setScreen(tester, _size);
    final GlobalKey<_HostState> key = GlobalKey<_HostState>();
    await tester.pumpWidget(_Host(key: key, isEditing: isEditing));
    await tester.pump();
    return tester.state<_HostState>(find.byType(_Host));
  }

  double centre(WidgetTester tester, String text) =>
      tester.getCenter(find.text(text, skipOffstage: false)).dx;

  testWidgets('a swipe moves to page 2 and back', (WidgetTester tester) async {
    final _HostState host = await open(tester);
    expect(centre(tester, 'one'), closeTo(200, 1));

    await tester.fling(
        find.byType(DashboardPager), const Offset(-250, 0), 1200);
    await pumpFor(tester, const Duration(seconds: 2));
    expect(host.page, DashboardPageID.extra);
    expect(centre(tester, 'two'), closeTo(200, 1));
    expect(host.moving.first, isTrue);
    expect(host.moving.last, isFalse);

    await tester.fling(find.byType(DashboardPager), const Offset(250, 0), 1200);
    await pumpFor(tester, const Duration(seconds: 2));
    expect(host.page, DashboardPageID.main);
    expect(centre(tester, 'one'), closeTo(200, 1));
  });

  testWidgets('the parent can change the page', (WidgetTester tester) async {
    final _HostState host = await open(tester);
    host.show(DashboardPageID.extra);
    await pumpFor(tester, const Duration(seconds: 2));
    expect(host.page, DashboardPageID.extra);
    expect(centre(tester, 'two'), closeTo(200, 1));
  });

  testWidgets('no swipe while editing', (WidgetTester tester) async {
    final _HostState host = await open(tester, isEditing: true);
    await tester.fling(
        find.byType(DashboardPager), const Offset(-250, 0), 1200);
    await pumpFor(tester, const Duration(seconds: 2));
    expect(host.page, DashboardPageID.main);
    expect(centre(tester, 'one'), closeTo(200, 1));
  });
}
