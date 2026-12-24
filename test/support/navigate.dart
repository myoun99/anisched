import 'package:anisched/src/ui/shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The screen in sight.
AppView viewShown(WidgetTester t) =>
    AppView.values[t
        .widget<IndexedStack>(find.byType(IndexedStack).first)
        .index!];

/// Goes to [v] as a user does: its tab, the schedule's shape in
/// 「보기」, or
/// the menu's line.
Future<void> goTo(WidgetTester t, AppView v) async {
  if (v.tab case final tab?) {
    await t.tap(find.byKey(Key('view-tab-${tab.name}')));
    await t.pump();
    if (viewShown(t) != v) {
      final shape = v == AppView.list ? 'shape-list' : 'shape-bars';
      await setView(t, [shape]);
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

/// Presses the [choices] (keys) in the 「보기」 window, and closes it.
Future<void> setView(WidgetTester t, List<String> choices) async {
  await t.tap(find.byKey(const Key('view-button')));
  await t.pump();
  for (final c in choices) {
    final f = find.byKey(Key(c));
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await t.pump();
    await t.pump();
  }
  await t.tap(find.byKey(const Key('window-close')));
  await t.pump();
}
