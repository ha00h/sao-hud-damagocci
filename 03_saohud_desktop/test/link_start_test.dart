import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saohud_desktop/widgets/link_start.dart';

void main() {
  Future<List<bool>> run(WidgetTester tester, {required bool ready, Duration? readyAt, required Duration until}) async {
    final results = <bool>[];
    final readyNow = ValueNotifier(ready);
    await tester.pumpWidget(MaterialApp(
      home: ValueListenableBuilder<bool>(
        valueListenable: readyNow,
        builder: (context, value, _) => LinkStartScreen(ready: value, onFinished: results.add),
      ),
    ));
    var elapsed = Duration.zero;
    const step = Duration(milliseconds: 50);
    while (elapsed < until) {
      if (readyAt != null && elapsed >= readyAt) readyNow.value = true;
      await tester.pump(step);
      elapsed += step;
    }
    return results;
  }

  testWidgets('finishes right after the minimum when the backend is ready', (tester) async {
    expect(await run(tester, ready: true, until: const Duration(milliseconds: 1900)), isEmpty);
    await tester.pumpWidget(const SizedBox());
    expect(await run(tester, ready: true, until: const Duration(milliseconds: 3000)), [true]);
  });

  testWidgets('waits for the backend up to the maximum', (tester) async {
    final results = await run(tester, ready: false, readyAt: const Duration(milliseconds: 3500), until: const Duration(seconds: 5));
    expect(results, [true]);
  });

  testWidgets('reveal shows the child under the white and then reports done', (tester) async {
    var done = false;
    await tester.pumpWidget(MaterialApp(
      home: LinkStartReveal(onDone: () => done = true, child: const Text('HP')),
    ));
    expect(find.text('HP'), findsOneWidget);
    await tester.pump(LinkStartReveal.hold);
    expect(done, isFalse);
    await tester.pump(LinkStartReveal.fade + const Duration(milliseconds: 50));
    expect(done, isTrue);
  });

  testWidgets('fails after the maximum without the backend', (tester) async {
    expect(await run(tester, ready: false, until: const Duration(milliseconds: 4900)), isEmpty);
    await tester.pumpWidget(const SizedBox());
    expect(await run(tester, ready: false, until: const Duration(milliseconds: 5500)), [false]);
  });
}
