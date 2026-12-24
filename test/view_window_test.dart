import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/view_window.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/navigate.dart';
import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

Future<CatalogueStore> pump(
  WidgetTester t,
  AppView view, [
  Size size = const Size(390, 844),
]) async {
  t.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  chartView.value = const ChartView();
  addTearDown(() {
    t.view.reset();
    chartView.value = const ChartView();
    chartPeriod.value = ChartPeriod.running;
    rulerRows.value = defaultRulerRows;
  });
  final store = sampleCatalogue(now);
  await t.pumpWidget(const SizedBox());
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: AppShell(
        initialView: view,
        reader: SyncCatalogueReader(store),
        store: store,
        clock: () => now,
      ),
    ),
  );
  await t.pump();
  return store;
}

Future<void> open(WidgetTester t) async {
  await t.tap(find.byKey(const Key('view-button')));
  await t.pump();
}

Future<void> press(WidgetTester t, String key) async {
  final f = find.byKey(Key(key));
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await t.pump();
}

bool on(WidgetTester t, String key) =>
    t.widget<ChoicePill>(find.byKey(Key(key))).selected;

void main() {
  // 유저 2026-12-24: the tools with no words, two rows of them on a phone.
  testWidgets('no row of tools over a chart or the list: every choice is in '
      'the window, by name, the same on every screen', (t) async {
    final seen = <AppView, Set<String>>{};
    for (final size in const [Size(390, 844), Size(1280, 800)]) {
      for (final v in [AppView.timeline, AppView.list, AppView.work]) {
        await pump(t, v, size);
        expect(find.byKey(const Key('view-toolbar')), findsNothing);
        await open(t);
        final names = {
          for (final e in find.byType(ChoicePill).evaluate())
            (e.widget as ChoicePill).label,
        };
        expect(names, isNot(contains('')));
        expect(seen.putIfAbsent(v, () => names), names, reason: v.name);
      }
    }
    expect(seen[AppView.list], seen[AppView.timeline]);
  });

  testWidgets('the dashboard and the register have nothing to change', (
    t,
  ) async {
    for (final v in [AppView.dashboard, AppView.register]) {
      await pump(t, v);
      expect(find.byKey(const Key('view-button')), findsNothing);
    }
  });

  testWidgets('days at once: the count now is marked; the steps go on from '
      'it, and the banded views have no count', (t) async {
    await pump(t, AppView.timeline);
    await open(t);
    // What the screen starts with is one of them.
    expect(on(t, 'days-14'), isTrue);
    await press(t, 'days-31');
    expect(chartView.value.days, 31);
    expect(on(t, 'days-31'), isTrue);
    await press(t, 'days-14');
    await press(t, 'zoom-out');
    expect(chartView.value.days, 21);
    expect(on(t, 'days-14'), isFalse);
    await press(t, 'zoom-in');
    expect(chartView.value.days, 14);
    await press(t, 'chart-span-month');
    expect(chartPeriod.value, ChartPeriod.month);
    await t.tap(find.byKey(const Key('days-31')), warnIfMissed: false);
    await t.pump();
    expect(chartView.value.days, 14, reason: 'off');
  });

  testWidgets('the ruler\'s rows are one choice for both charts', (t) async {
    await pump(t, AppView.timeline);
    double height() => t.getSize(find.byType(ChartHeader).first).height;
    final before = height();
    await setView(t, ['ruler-row-weekday']);
    expect(height(), before - ChartHeader.weekdayRow);
    await goTo(t, AppView.work);
    expect(height(), before - ChartHeader.weekdayRow);
  });

  testWidgets('a filter on is a chip over the screen, by name; a press turns '
      'it off; none, no row', (t) async {
    final store = await pump(t, AppView.timeline);
    expect(find.byKey(const Key('filter-chips')), findsNothing);
    final g = store.partGroups().first;
    await setView(t, ['filter-work-${g.workId}', 'filter-done']);
    expect(
      find.descendant(
        of: find.byKey(const Key('chip-work')),
        matching: find.text(g.workTitle),
      ),
      findsOneWidget,
    );
    // The same filter on the work chart; the statistics count by whose
    // work it is alone.
    await goTo(t, AppView.work);
    expect(find.byKey(const Key('chip-work')).hitTestable(), findsOneWidget);
    expect(find.byKey(const Key('chip-done')).hitTestable(), findsOneWidget);
    await goTo(t, AppView.stats);
    expect(find.byKey(const Key('chip-work')).hitTestable(), findsOneWidget);
    expect(find.byKey(const Key('chip-done')).hitTestable(), findsNothing);
    await t.tap(find.byKey(const Key('chip-work')).hitTestable());
    await t.pump();
    expect(find.byKey(const Key('filter-chips')).hitTestable(), findsNothing);
    await goTo(t, AppView.timeline);
    expect(find.byKey(const Key('chip-work')), findsNothing);
    await t.tap(find.byKey(const Key('chip-done')));
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('filter-chips')), findsNothing);
  });

  testWidgets('a client pressed again is let go', (t) async {
    final store = await pump(t, AppView.work);
    final id = store.addClient('하늘');
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AppShell(
          initialView: AppView.work,
          reader: SyncCatalogueReader(store),
          store: store,
          clock: () => now,
        ),
      ),
    );
    await t.pump();
    await open(t);
    await press(t, 'filter-client-$id');
    expect(on(t, 'filter-client-$id'), isTrue);
    await press(t, 'filter-client-$id');
    expect(on(t, 'filter-client-$id'), isFalse);
  });

  testWidgets('the schedule\'s shape changes behind the window', (t) async {
    await pump(t, AppView.timeline);
    await open(t);
    await press(t, 'shape-list');
    expect(on(t, 'shape-list'), isTrue);
    expect(viewShown(t), AppView.list);
    // The days' choices keep their place, off.
    await t.tap(find.byKey(const Key('days-14')), warnIfMissed: false);
    expect(chartView.value.days, isNull);
    await press(t, 'shape-bars');
    expect(viewShown(t), AppView.timeline);
  });
}
