import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

Future<void> pumpView(WidgetTester t, AppView view) async {
  t.view.physicalSize = const Size(1280, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  addTearDown(() => chartSpan.value = ChartSpan.running);
  chartView.value = const ChartView();
  final store = sampleCatalogue(now);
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
}

void main() {
  test('a month\'s window runs from the 1st to its last day', () {
    final feb = monthWindow(DateTime(2028, 2, 17));
    expect(feb.days, 29);
    expect((feb.start.month, feb.start.day), (2, 1));
    expect(monthWindow(DateTime(2026, 11)).days, 30);
  });

  testWidgets('a bar into the next month is cut there and goes on below', (
    t,
  ) async {
    await pumpView(t, AppView.timeline);
    expect(find.byKey(const Key('month-stack')), findsNothing);
    await t.tap(find.byKey(const Key('chart-span-month')));
    await t.pump();
    expect(find.byKey(const Key('month-stack')), findsOneWidget);
    // No zoom in the month view.
    expect(find.byKey(const Key('chart-zoom')), findsNothing);
    final nov = find.byKey(const Key('month-2026-11'));
    final dec = find.byKey(const Key('month-2026-12'));
    expect(nov, findsOneWidget);
    expect(dec, findsOneWidget);
    // The work due 12/3 runs from November: cut at November's end, and
    // again at December's start; its true ends keep their grips.
    expect(
      find.descendant(of: nov, matching: find.byKey(const Key('bar-cut-end'))),
      findsWidgets,
    );
    expect(
      find.descendant(
        of: dec,
        matching: find.byKey(const Key('bar-cut-start')),
      ),
      findsWidgets,
    );
    expect(
      find.descendant(of: dec, matching: find.byKey(const Key('bar-end'))),
      findsWidgets,
    );
    // Each month lists only the rows with work in it.
    final novRows = find.descendant(
      of: nov,
      matching: find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('tl-label-'),
      ),
    );
    final decRows = find.descendant(
      of: dec,
      matching: find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('tl-label-'),
      ),
    );
    expect(novRows.evaluate().length, greaterThan(decRows.evaluate().length));
    // And back.
    await t.tap(find.byKey(const Key('chart-span-running')));
    await t.pump();
    expect(find.byKey(const Key('month-stack')), findsNothing);
  });

  testWidgets('the work tab has the month view too', (t) async {
    await pumpView(t, AppView.work);
    await t.tap(find.byKey(const Key('chart-span-month')));
    await t.pump();
    expect(find.byKey(const Key('month-2026-11')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('month-2026-11')),
        matching: find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('work-bar-'),
        ),
      ),
      findsWidgets,
    );
  });

  // The year view (유저 2026-11-30): the month view's frame with a year
  // a band — Jan 1 to Dec 31, the next year under it.
  test('a year\'s window runs from Jan 1 to Dec 31', () {
    final y = yearWindow(DateTime(2026, 11, 27));
    expect((y.start.year, y.start.month, y.start.day), (2026, 1, 1));
    expect(y.days, 365);
    final last = y.dayAt(y.days - 1);
    expect((last.month, last.day), (12, 31));
    expect(yearWindow(DateTime(2028)).days, 366, reason: 'a leap year');
    expect(bandWindow(ChartSpan.year, DateTime(2026, 5)).days, 365);
    expect(bandWindow(ChartSpan.month, DateTime(2026, 5)).days, 31);
  });

  test('a device that had the month view on opens on months', () {
    expect(spanOfMonthFlag(monthView: true), ChartSpan.month);
    expect(spanOfMonthFlag(monthView: false), ChartSpan.running);
  });

  for (final view in [AppView.timeline, AppView.work]) {
    testWidgets('${view.name}: three spans to pick; the year view bands a '
        'year, the next below, the past folded', (t) async {
      addTearDown(() => chartPastOpen.value = false);
      await pumpView(t, view);
      for (final s in ChartSpan.values) {
        expect(find.byKey(Key('chart-span-${s.name}')), findsOneWidget);
      }
      await t.tap(find.byKey(const Key('chart-span-year')));
      await t.pump();
      expect(chartSpan.value, ChartSpan.year);
      expect(find.byKey(const Key('year-stack')), findsOneWidget);
      expect(find.byKey(const Key('month-stack')), findsNothing);
      // No zoom or 「오늘」 in a banded view.
      expect(find.byKey(const Key('chart-zoom')), findsNothing);
      final y26 = find.byKey(const Key('year-2026'));
      final y27 = find.byKey(const Key('year-2027'));
      expect(y26, findsOneWidget);
      expect(y27, findsOneWidget, reason: 'work runs on into January');
      expect(t.getTopLeft(y27).dy, t.getBottomLeft(y26).dy, reason: 'below');
      // The band is the whole year, named in its corner; its ruler names
      // the months, no year row.
      expect(find.byKey(const Key('year-corner-2026')), findsOneWidget);
      final header = t.widget<ChartHeader>(
        find.descendant(of: y26, matching: find.byType(ChartHeader)),
      );
      expect(
        (header.window.days, header.rows.month, header.rows.year),
        (365, true, false),
      );
      // Last year: folded under one line, by its noun.
      expect(find.byKey(const Key('year-2025')), findsNothing);
      expect(find.text('지난 해 1'), findsOneWidget);
      await t.tap(find.byKey(const Key('period-past')));
      await t.pump();
      expect(find.byKey(const Key('year-2025')), findsOneWidget);
      // The same bars: this year's band holds work.
      expect(
        find.descendant(of: y26, matching: find.byType(ChartBar)),
        findsWidgets,
      );
      // The months view folds by its own noun, the same choice kept.
      await t.tap(find.byKey(const Key('chart-span-month')));
      await t.pump();
      expect(find.text('지난 달 1'), findsOneWidget);
      expect(find.byKey(const Key('month-2026-10')), findsOneWidget);
    });
  }
}
