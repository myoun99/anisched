import 'package:anisched/src/ui/app.dart';
import 'package:anisched/src/ui/frame.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/navigate.dart';

Future<void> pumpAt(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const AnischedApp());
}

void main() {
  // The ratio alone decides (유저 2026-11-29: no layout of a device's
  // own): along the bottom standing, down the left lying.
  for (final size in const [
    Size(412, 915),
    Size(915, 412),
    Size(800, 1280),
    Size(1280, 800),
    Size(1920, 1080),
  ]) {
    testWidgets('the tabs stand on their edge at $size', (t) async {
      await pumpAt(t, size);
      final bar = t.getRect(find.byKey(const Key('view-switch')));
      expect(
        bar,
        size.width > size.height
            ? Rect.fromLTWH(0, 0, bar.width, size.height)
            : Rect.fromLTWH(
                0,
                size.height - AppFrame.tabRow,
                size.width,
                AppFrame.tabRow,
              ),
      );
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('every screen can be reached and left', (t) async {
    await pumpAt(t, const Size(1280, 800));
    // The app opens on the dashboard (유저 2026-11-28).
    expect(viewShown(t), AppView.dashboard);
    for (final v in AppView.values.reversed) {
      await goTo(t, v);
      expect(viewShown(t), v);
    }
  });

  testWidgets('the settings go back where they were opened; the schedule '
      'keeps its shape', (t) async {
    await pumpAt(t, const Size(412, 915));
    await goTo(t, AppView.list);
    await goTo(t, AppView.settings);
    await t.tap(find.byKey(const Key('head-back')));
    await t.pump();
    expect(viewShown(t), AppView.list);
    await goTo(t, AppView.stats);
    await t.tap(find.byKey(const Key('view-tab-timeline')));
    await t.pump();
    expect(viewShown(t), AppView.list, reason: 'left as the list');
  });

  testWidgets('the chosen view survives a rotation', (t) async {
    await pumpAt(t, const Size(1280, 800));
    await goTo(t, AppView.timeline);
    t.view.physicalSize = const Size(412, 915);
    await t.pump();
    expect(find.byKey(const Key('view-switch')), findsOneWidget);
    expect(viewShown(t), AppView.timeline);
  });
}
