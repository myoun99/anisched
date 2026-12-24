import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/views/card_tray.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:anisched/src/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';
import 'support/store_reads.dart';

final now = DateTime(2026, 11, 27, 14);

Future<CatalogueStore> pumpWork(WidgetTester t, Size size) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  chartView.value = const ChartView();
  final store = sampleCatalogue(now);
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
  return store;
}

DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);

void main() {
  test('a dropped stretch runs the cuts left at the usual pace', () {
    final g = sampleCatalogue(now).partGroups().first;
    final left = cutsLeft(g);
    expect(dropDays(g, null), 1, reason: 'no pace: one day');
    expect(dropDays(g, left.toDouble()), 1);
    expect(dropDays(g, left / 3), 3);
    // Rounded, not up: 2.4 days is two.
    expect(dropDays(g, left / 2.4), 2);
    expect(dropDays(g, 1000), 1, reason: 'at least one day');
  });

  test('cuts left count those on hold too', () {
    final store = sampleCatalogue(now);
    final g = store.partGroups().firstWhere(
      (g) => g.partId != null && g.inHand > 1,
    );
    final before = cutsLeft(g);
    store.setTaskWaiting(
      g.tasks.firstWhere((x) => x.status.isOpen && !x.waiting).id,
      waiting: true,
    );
    final h = store.partGroups().firstWhere((x) => x.key == g.key);
    expect(h.waiting, greaterThan(0));
    expect(cutsLeft(h), before, reason: 'held, still to do');
  });

  // The work tab's card tray (유저 2026-11-29): a chip dragged onto a
  // lane's day gives its unit a stretch from that day, in that lane.
  for (final size in const [Size(1280, 800), Size(390, 844)]) {
    testWidgets('at $size a tray card dropped on a lane makes a stretch', (
      t,
    ) async {
      final store = await pumpWork(t, size);
      expect(find.byKey(const Key('card-tray')), findsNothing);
      await t.tap(find.byKey(const Key('tray-toggle')));
      await t.pump();
      final tray = t.getRect(find.byKey(const Key('card-tray')));
      final board = t.getRect(find.byType(ChartBoard));
      // Right under the toolbar, over the board, on every screen.
      final bar = t.getRect(find.byType(ViewToolbar));
      expect(tray.top, closeTo(bar.bottom, 0.5));
      expect(tray.bottom, lessThanOrEqualTo(board.top + 0.5));
      // Its button is the first tool, with its word, filled while open.
      final button = t.widget<ToolbarButton>(
        find.byKey(const Key('tray-toggle')),
      );
      expect(button.selected, isTrue);
      expect(
        find.descendant(
          of: find.byKey(const Key('tray-toggle')),
          matching: find.text('카드'),
        ),
        findsOneWidget,
      );
      // The first card offered: one with no estimate yet.
      final g = trayCards(store.partGroups()).first;
      expect(g.planSpans, isEmpty);
      final chip = find.byKey(Key('tray-chip-${g.key}'));
      expect(chip, findsOneWidget);
      // The first day column with a lane free that day.
      final ruler = t.getRect(find.byType(ChartHeader).first);
      final window = t.widget<ChartBoard>(find.byType(ChartBoard)).window.value;
      final busy = store.calendarLayout().layout;
      bool taken(int lane, int col) => busy.spans.any(
        (s) =>
            busy.laneOf[s.key] == lane &&
            !day(s.start).isAfter(day(window.dayAt(col))) &&
            !day(s.end).isBefore(day(window.dayAt(col))),
      );
      final (col, free) = [
        for (var c = 0; c < window.shown; c++)
          for (var i = 0; i < busy.lanes; i++)
            if (!taken(i, c)) (c, i),
      ].first;
      final lane = t.getRect(find.byKey(Key('tray-lane-$free')));
      final dw = (lane.right - ruler.left) / window.shown;
      final target = Offset(ruler.left + dw * (col + 0.5), lane.center.dy);
      final gesture = await t.startGesture(t.getCenter(chip));
      // Up or down first: sideways would slide the tray.
      await gesture.moveBy(const Offset(0, 30));
      await t.pump();
      await gesture.moveTo(target);
      await t.pump();
      await gesture.up();
      await t.pump();
      // A new stretch from that day, in that lane.
      final h = store.partGroups().firstWhere((x) => x.key == g.key);
      final span = h.planSpans.single;
      expect(day(span.start), day(window.dayAt(col)));
      expect(span.end.isBefore(span.start), isFalse);
      expect(span.lane, free);
    });
  }
}
