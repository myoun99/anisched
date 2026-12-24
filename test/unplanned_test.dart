import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:flutter/material.dart' hide UndoHistory;
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';
import 'support/store_reads.dart';

final now = DateTime(2026, 11, 27, 14);

/// [bare]: nothing planned yet, as an older document opens in this app.
Future<CatalogueStore> pumpWork(
  WidgetTester t,
  Size size, {
  bool bare = false,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  chartView.value = const ChartView();
  final store = sampleCatalogue(now);
  if (bare) {
    for (final g in store.partGroups()) {
      for (final p in g.planSpans) {
        store.deletePlanSpan(p.id);
      }
    }
  }
  addTearDown(UndoHistory.attach(store.db).detach);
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

/// The strip's cards, in its order.
List<PartGroup> waiting(CatalogueStore store) {
  final by = {for (final g in store.partGroups()) g.key: g};
  return [for (final k in store.board().unplaced) by[k]!];
}

void main() {
  testWidgets('the strip stands on the floor, whatever the chart does; a '
      'press plans the card, an undo takes it back', (t) async {
    final store = await pumpWork(t, const Size(390, 844));
    final offered = waiting(store);
    expect(offered, isNotEmpty);
    final strip = find.byKey(const Key('unplanned'));
    final floor = t.getRect(find.byKey(const Key('view-switch'))).top;
    expect(t.getRect(strip).bottom, floor);
    await t.dragFrom(const Offset(200, 300), const Offset(0, -200));
    await t.pump();
    expect(t.getRect(strip).bottom, floor);

    final g = offered.first;
    await t.ensureVisible(find.byKey(Key('unplanned-${g.key}')));
    await t.pump();
    await t.tap(find.byKey(Key('unplanned-${g.key}')));
    await t.pump();
    await t.pump();
    PartGroup now_() => store.partGroups().firstWhere((x) => x.key == g.key);
    final span = now_().planSpans.single;
    expect(find.byKey(Key('unplanned-${g.key}')), findsNothing);
    // Its bar is in sight.
    final bar = t.getRect(find.byKey(Key('work-bar-span:${span.id}')));
    expect(bar.overlaps(t.getRect(find.byType(ChartBoard))), isTrue);
    await t.pump(const Duration(milliseconds: 750));
    await t.tap(find.byKey(const Key('done-undo')));
    await t.pump();
    await t.pump();
    expect(now_().planSpans, isEmpty);
    expect(find.byKey(Key('unplanned-${g.key}')), findsOneWidget);
  });

  testWidgets('「모두 놓기」 plans every one, an undo takes them all back; the '
      'strip is one row however full', (t) async {
    final store = await pumpWork(t, const Size(390, 844), bare: true);
    final before = waiting(store).length;
    expect(before, greaterThan(4));
    final strip = t.getRect(find.byKey(const Key('unplanned')));
    expect(strip.height, lessThan(60));
    await t.tap(find.byKey(const Key('unplanned-all')));
    await t.pump();
    await t.pump();
    expect(waiting(store), isEmpty);
    expect(find.byKey(const Key('unplanned')), findsNothing);
    await t.pump(const Duration(milliseconds: 750));
    await t.tap(find.byKey(const Key('done-undo')));
    await t.pump();
    await t.pump();
    expect(waiting(store), hasLength(before));
  });

  testWidgets('standing, an open card folds the strip to its title; a press '
      'on it closes the card', (t) async {
    await pumpWork(t, const Size(390, 844));
    await t.tap(
      find
          .byWidgetPredicate((w) => '${w.key}'.contains("'work-bar-"))
          .hitTestable()
          .first,
    );
    await t.pump();
    expect(find.byKey(const Key('card-panel')), findsOneWidget);
    expect(find.byKey(const Key('unplanned-cards')), findsNothing);
    await t.tap(find.byKey(const Key('unplanned-unfold')));
    await t.pump();
    expect(find.byKey(const Key('card-panel')), findsNothing);
    expect(find.byKey(const Key('unplanned-cards')), findsOneWidget);
  });

  // A chip of the strip (유저 2026-11-29) dragged onto a
  // lane's day gives its unit a stretch from that day, in that lane.
  for (final size in const [Size(1280, 800), Size(390, 844)]) {
    testWidgets(
      'at $size a card of the strip dropped on a lane makes a stretch',
      (t) async {
        final store = await pumpWork(t, size, bare: true);
        // The first card offered: one with no estimate yet.
        final g = waiting(store).first;
        expect(g.planSpans, isEmpty);
        final chip = find.byKey(Key('unplanned-${g.key}'));
        expect(chip, findsOneWidget);
        await t.ensureVisible(chip);
        await t.pump();
        // The first day column with a lane free that day.
        final ruler = t.getRect(find.byType(ChartHeader).first);
        final window = t
            .widget<ChartBoard>(find.byType(ChartBoard))
            .window
            .value;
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
        final lane = t.getRect(find.byKey(Key('drop-lane-$free')));
        final dw = (lane.right - ruler.left) / window.shown;
        final target = Offset(ruler.left + dw * (col + 0.5), lane.center.dy);
        final gesture = await t.startGesture(t.getCenter(chip));
        // Up or down first: sideways would slide the strip.
        await gesture.moveBy(const Offset(0, -30));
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
      },
    );
  }
}
