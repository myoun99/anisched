import 'package:anisched/src/controllers/unit_actions.dart';
import 'package:anisched/src/models/lanes.dart';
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

Future<CatalogueStore> pumpWork(WidgetTester t, Size size) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  chartView.value = const ChartView();
  final store = sampleCatalogue(now);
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

void main() {
  test('a dropped stretch runs the cuts left at the usual pace', () {
    final g = sampleCatalogue(now).partGroups().first;
    final left = cutsLeft(g);
    expect(planDays(g, null), 1, reason: 'no pace: one day');
    expect(planDays(g, left.toDouble()), 1);
    expect(planDays(g, left / 3), 3);
    // Rounded, not up: 2.4 days is two.
    expect(planDays(g, left / 2.4), 2);
    expect(planDays(g, 1000), 1, reason: 'at least one day');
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

  group('a stretch placed by itself', () {
    DateTime d(int day) => DateTime(2026, 12, day);
    final today = DateTime(2026, 12, 1, 14);
    LaneLayout laid(
      List<Span> spans,
      Map<String, int> pins, {
      int lanes = 1,
      Set<String> trailing = const {},
    }) => layoutLanes(spans, lanes, pinned: pins, trailing: trailing);

    test('ends on its deadline when the lane is free', () {
      final p = freePlace(
        laid([], {}),
        days: 3,
        today: today,
        due: DateTime(2026, 12, 10, 23, 59),
      );
      expect((p.start, p.end, p.lane), (d(8), d(10), 0));
    });

    test('before what is in the way, or on the next lane', () {
      final spans = [Span('a', d(9), d(12))];
      final one = freePlace(
        laid(spans, {'a': 0}),
        days: 3,
        today: today,
        due: d(10),
      );
      expect((one.start, one.end, one.lane), (d(6), d(8), 0));
      final two = freePlace(
        laid(spans, {'a': 0}, lanes: 2),
        days: 3,
        today: today,
        due: d(10),
      );
      expect((two.start, two.end, two.lane), (d(8), d(10), 1));
    });

    test('done work is not in the way', () {
      final p = freePlace(
        laid([Span('a', d(9), d(12))], {'a': 0}, trailing: {'a'}),
        days: 1,
        today: today,
        due: d(10),
      );
      expect((p.start, p.lane), (d(10), 0));
    });

    test('never before today; none free: at the deadline, on no lane', () {
      final spans = [Span('a', d(1), d(10))];
      final full = freePlace(
        laid(spans, {'a': 0}),
        days: 2,
        today: today,
        due: d(5),
      );
      expect((full.start, full.end, full.lane), (d(4), d(5), null));
      final late = freePlace(
        laid([], {}),
        days: 2,
        today: today,
        due: DateTime(2026, 11, 20),
      );
      expect((late.start, late.end, late.lane), (d(1), d(2), 0));
    });

    test('no deadline: the first free days', () {
      final p = freePlace(
        laid([Span('a', d(1), d(3))], {'a': 0}),
        days: 2,
        today: today,
      );
      expect((p.start, p.end, p.lane), (d(4), d(5), 0));
    });
  });

  testWidgets('the strip stands on the floor, whatever the chart does; a '
      'press plans the card, an undo takes it back', (t) async {
    final store = await pumpWork(t, const Size(390, 844));
    final offered = unplanned(store.partGroups());
    expect(offered, isNotEmpty);
    final strip = find.byKey(const Key('unplanned'));
    final floor = t.getRect(find.byKey(const Key('view-switch'))).top;
    expect(t.getRect(strip).bottom, floor);
    await t.dragFrom(const Offset(200, 300), const Offset(0, -200));
    await t.pump();
    expect(t.getRect(strip).bottom, floor);

    final g = offered.first;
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
        final store = await pumpWork(t, size);
        // The first card offered: one with no estimate yet.
        final g = unplanned(store.partGroups()).first;
        expect(g.planSpans, isEmpty);
        final chip = find.byKey(Key('unplanned-${g.key}'));
        expect(chip, findsOneWidget);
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
