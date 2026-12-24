// Run by test/time_zone_test.dart, as probe.dart is, but by `flutter test`:
// what is pressed or carried on a chart is kept on the day it was on.
import 'dart:io';

import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/hands.dart';
import '../support/sample_catalogue.dart';
import '../support/store_reads.dart';

Future<CatalogueStore> pump(WidgetTester t, AppView view, DateTime now) async {
  t.view.physicalSize = const Size(1280, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  chartView.value = const ChartView();
  final store = sampleCatalogue(now);
  await t.pumpWidget(const SizedBox());
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: AppShell(
        initialView: view,
        reader: SyncCatalogueReader(store),
        store: store,
        clock: () => now.toUtc(),
      ),
    ),
  );
  await t.pump();
  return store;
}

(int, int) md(DateTime d) => (d.month, d.day);

void main() {
  test('the process is in the zone asked for', () {
    expect(
      '${DateTime(2027, 1, 15).timeZoneOffset.inMinutes}/'
      '${DateTime(2027, 7, 15).timeZoneOffset.inMinutes}',
      Platform.environment['PROBE_OFFSETS'],
    );
  });

  for (final hour in [6, 21]) {
    final now = DateTime(2026, 11, 27, hour);

    testWidgets('$hour: the schedule', (t) async {
      final store = await pump(t, AppView.timeline, now);
      final board = t.widget<ChartBoard>(find.byType(ChartBoard));
      final w = board.window.value;
      final dates = t.getRect(find.byKey(const Key('empty-days')).first);
      final dw = dates.width / w.days;
      int column(Finder f) =>
          ((t.getRect(f).left + 1 - dates.left) / dw).floor();
      Finder face(Key bar) => find.descendant(
        of: find.byKey(bar),
        matching: find.byKey(const Key('bar-face')),
      );
      // Each bar begins on its card's own first day.
      var seen = 0;
      for (final g in store.partGroups()) {
        final from = g.kickoffAt?.toLocal();
        final bar = Key('tl-bar-${g.key}');
        if (from == null || find.byKey(bar).evaluate().isEmpty) continue;
        final i = w.indexOf(DateTime(from.year, from.month, from.day));
        if (i < 0 || i >= w.shown) continue;
        expect(column(face(bar)), i, reason: g.key);
        seen++;
      }
      expect(seen, greaterThan(2));

      // The day held is the day the event is on.
      final row = t.getRect(find.byKey(const Key('empty-days')).at(1));
      final held = await hold(t, Offset(dates.left + dw * 25.5, row.center.dy));
      await held.up();
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('event-title')), 'E');
      await t.tap(find.byKey(const Key('event-ok')));
      await t.pumpAndSettle();
      final made = store
          .cardEvents(from: DateTime(2026, 10), to: DateTime(2027, 3))
          .values
          .expand((e) => e)
          .singleWhere((e) => e.title == 'E');
      expect(md(made.date), md(w.dayAt(25)));
    });

    testWidgets('$hour: the work chart', (t) async {
      final store = await pump(t, AppView.work, now);
      final span = store.calendarLayout().layout.spans.firstWhere(
        (s) => s.key.startsWith('span:'),
      );
      final bar = find.descendant(
        of: find.byKey(Key('work-bar-${span.key}')),
        matching: find.byKey(const Key('bar-face')),
      );
      final board = t.widget<ChartBoard>(find.byType(ChartBoard));
      final dates = t.getRect(find.byKey(const Key('empty-days')).first);
      final dw = dates.width / board.window.value.days;
      await carry(t, bar, Offset(dw * 2, 0));
      await t.pumpAndSettle();
      final id = int.parse(span.key.substring(5));
      final now_ = store
          .partGroups()
          .expand((g) => g.planSpans)
          .firstWhere((s) => s.id == id);
      DateTime on(DateTime d) => DateTime(d.year, d.month, d.day + 2);
      expect(md(now_.start.toLocal()), md(on(span.start)));
      expect(md(now_.end.toLocal()), md(on(span.end)));
    });
  }
}
