import 'package:anisched/src/ui/shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The screen in sight.
AppView viewShown(WidgetTester t) =>
    AppView.values[t.widget<IndexedStack>(find.byType(IndexedStack)).index!];

/// Goes to [v] as a user does: its tab, the schedule's other shape, or
/// the menu's line.
Future<void> goTo(WidgetTester t, AppView v) async {
  if (v.tab case final tab?) {
    await t.tap(find.byKey(Key('view-tab-${tab.name}')));
    await t.pump();
    if (viewShown(t) != v) {
      await t.tap(find.byKey(const Key('schedule-shape')));
    }
  } else {
    await t.tap(find.byKey(const Key('file-menu')));
    await t.pump();
    await t.ensureVisible(find.byKey(Key('menu-${v.name}')));
    await t.tap(find.byKey(Key('menu-${v.name}')));
  }
  await t.pump();
  await t.pump();
}
