// Every sideways row moves for every pointer (유저 2026-11-29, a PC with
// a pen: the pick bar could not be slid): a mouse or pen drags it, a
// wheel turns it sideways, and while it overflows its ends fade with
// ‹ › that slide it a screen at a time.
import 'package:anisched/src/ui/sliding_row.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> pumpRow(WidgetTester t, {required int items}) async {
  t.view.physicalSize = const Size(400, 200);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 300,
            height: 40,
            child: SlidingRow(
              children: [
                for (var i = 0; i < items; i++)
                  SizedBox(key: Key('item-$i'), width: 80, height: 30),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await t.pump();
}

double offset(WidgetTester t) => t
    .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
    .controller!
    .offset;

void main() {
  testWidgets('fits: no fade, no arrows', (t) async {
    await pumpRow(t, items: 3);
    expect(find.byType(ShaderMask), findsNothing);
    expect(find.byKey(const Key('slide-back')), findsNothing);
    expect(find.byKey(const Key('slide-on')), findsNothing);
  });

  for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.stylus]) {
    testWidgets('a ${kind.name} drags it', (t) async {
      await pumpRow(t, items: 10);
      final g = await t.startGesture(
        t.getCenter(find.byKey(const Key('item-1'))),
        kind: kind,
      );
      for (var i = 0; i < 6; i++) {
        await g.moveBy(const Offset(-20, 0));
        await t.pump();
      }
      await g.up();
      await t.pumpAndSettle();
      expect(offset(t), greaterThan(50));
    });
  }

  testWidgets('a wheel turned over it moves it sideways', (t) async {
    await pumpRow(t, items: 10);
    final at = t.getCenter(find.byKey(const Key('item-1')));
    await t.sendEventToBinding(
      const PointerScrollEvent(scrollDelta: Offset(0, 120))
          .copyWith(position: at),
    );
    await t.pump();
    expect(offset(t), 120);
  });

  testWidgets('overflowing: the far end fades with ›; ‹ once moved; each '
      'slides a screen', (t) async {
    await pumpRow(t, items: 10);
    expect(find.byType(ShaderMask), findsOneWidget);
    expect(find.byKey(const Key('slide-back')), findsNothing);
    expect(find.byKey(const Key('slide-on')), findsOneWidget);
    await t.tap(find.byKey(const Key('slide-on')));
    await t.pumpAndSettle();
    expect(offset(t), 300 - 2 * SlidingRow.fade);
    expect(find.byKey(const Key('slide-back')), findsOneWidget);
    // To the end: › goes.
    for (var i = 0; i < 4; i++) {
      final on = find.byKey(const Key('slide-on'));
      if (on.evaluate().isEmpty) break;
      await t.tap(on);
      await t.pumpAndSettle();
    }
    const end = 10 * 80 + 9 * 6 - 300.0;
    expect(offset(t), end);
    expect(find.byKey(const Key('slide-on')), findsNothing);
    await t.tap(find.byKey(const Key('slide-back')));
    await t.pumpAndSettle();
    expect(offset(t), lessThan(end));
  });
}
