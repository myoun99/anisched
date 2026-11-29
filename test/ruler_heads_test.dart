import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/device_settings.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

Future<void> pumpAt(WidgetTester t, AppView view) async {
  t.view.physicalSize = const Size(1280, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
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
  // The corner over the row names names the ruler's rows, each at its
  // row's height, like a sheet's row heads (유저 2026-11-29).
  for (final view in [AppView.timeline, AppView.work]) {
    for (final weekday in [true, false]) {
      testWidgets('${view.name}: heads beside the ruler rows '
          '(weekday ${weekday ? 'on' : 'off'})', (t) async {
        final tab = view == AppView.work ? RulerTab.work : RulerTab.timeline;
        rulerRows[tab]!.value = (year: true, month: true, weekday: weekday);
        addTearDown(() => rulerRows[tab]!.value = defaultRulerRows);
        await pumpAt(t, view);
        final rows = rulerRows[tab]!.value;
        final at = ChartHeader.layout(rows);
        final header = find.byType(ChartHeader).first;
        final top = t.getTopLeft(header).dy;
        final left = t.getTopLeft(header).dx;
        void expectAt(String key, double rowTop, double height) {
          final r = t.getRect(find.byKey(Key('ruler-head-$key')).first);
          expect(r.top, closeTo(top + rowTop, 0.5), reason: key);
          expect(r.height, closeTo(height, 0.5), reason: key);
          expect(r.right, lessThanOrEqualTo(left), reason: 'left of the ruler');
        }

        expectAt('year', at.year, ChartHeader.spanRow);
        expectAt('month', at.month, ChartHeader.spanRow);
        expectAt('date', at.date, ChartHeader.dateRow);
        expectAt('events', at.note, ChartHeader.noteRow);
        if (weekday) {
          expectAt('weekday', at.weekday, ChartHeader.weekdayRow);
        } else {
          expect(find.byKey(const Key('ruler-head-weekday')), findsNothing);
        }
        expect(find.text('요일'), weekday ? findsWidgets : findsNothing);
      });
    }
  }
}
