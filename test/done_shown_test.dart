// Done work on both charts (유저 2026-12-06: 「완료처리하니까 스케줄표랑
// 작업예정표에서 사라지는데, 완료된것도 보이게할수있나. 둘다 동일하게」):
// the list, the schedule chart and the work chart follow one filter. Done
// work is never faded (유저 2026-12-25: 「반투명하거나 차이있는데 그런거
// 없도록」): it keeps its colour and carries the done mark (DoneMark).
import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/models/lanes.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:anisched/src/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/navigate.dart';
import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

/// Each handed-in card's lane while it was in hand.
final laneInHand = <String, int>{};

/// The card's one bar on the work chart.
String barOf(PartGroup g) => g.planSpans.single.key;

/// Hands in every task of a card with one bar on each chart. With
/// [raise], first dragged to the highest lane that holds it, above the
/// first free one — so its own lane is not where it would land anyway.
PartGroup handIn(CatalogueStore s, {bool raise = false}) {
  final lanes = s.board().layout;
  final g = s.partGroups().firstWhere(
    (g) =>
        g.planSpans.length == 1 &&
        g.kickoffAt != null &&
        g.dueAt != null &&
        lanes.laneOf.containsKey(barOf(g)),
  );
  final bar = barOf(g);
  laneInHand[g.key] = lanes.laneOf[bar]!;
  if (raise) {
    final first = lanes.laneOf[bar]!;
    for (var l = s.settings.parallelLanes - 1; l > first; l--) {
      s.pinLane(bar, l);
      if (s.board().layout.laneOf[bar] == l) {
        laneInHand[g.key] = l;
        break;
      }
      s.pinLane(bar, first);
    }
    expect(laneInHand[g.key], greaterThan(first), reason: 'raised');
  }
  s.setStatusMany([for (final t in g.tasks) t.id], TaskStatus.submitted);
  return g;
}

Future<void> toggleDone(WidgetTester t) async {
  await setView(t, ['filter-done']);
  await t.pumpAndSettle();
}

void main() {
  group('trailing bars', () {
    final d = DateTime.utc(2026, 12, 1);
    Span s(String k, int a, int b) =>
        Span(k, d.add(Duration(days: a)), d.add(Duration(days: b)));

    test('back on their own lane when it has room', () {
      // Done, pinned to lane 1 (from when it was open), lane 1 free: it
      // goes back there, not to the first free lane (0).
      final l = layoutLanes(
        [s('done', 0, 9), s('open', 2, 5)],
        3,
        pinned: {'done': 1, 'open': 2},
        trailing: {'done'},
      );
      expect(l.laneOf['done'], 1);
      expect(l.laneOf['open'], 2);
      expect(l.pinned, {'open'}, reason: 'a done bar\'s pin is not shown');
    });

    test('else the first lane with room, never over the limit', () {
      // The done bar starts first and is pinned to lane 0; the pinned
      // open bar keeps lane 0 all the same.
      final l = layoutLanes(
        [s('done', 0, 9), s('open', 2, 5), s('free', 3, 4)],
        1,
        pinned: {'done': 0, 'open': 0},
        trailing: {'done'},
      );
      expect(l.laneOf['open'], 0);
      expect(l.laneOf['free'], greaterThanOrEqualTo(1));
      expect(l.laneOf['done'], greaterThanOrEqualTo(1));
      expect(l.trailing, {'done'});
      expect(l.pinned, {'open'});
      expect(l.overflow, {'free'}, reason: 'a shown bar is not over');
      // Busy days count the work in hand only.
      expect(l.busyDays.map((b) => b.count).reduce((a, b) => a > b ? a : b), 2);
    });

    test('pinned done bars before unpinned ones', () {
      // The unpinned done bar starts first, but the pinned one has its
      // lane back.
      final l = layoutLanes(
        [s('loose', 0, 9), s('held', 1, 5)],
        2,
        pinned: {'held': 0},
        trailing: {'loose', 'held'},
      );
      expect(l.laneOf['held'], 0);
      expect(l.laneOf['loose'], 1);
    });

    test('showing them moves no other bar', () {
      final open = [s('a', 0, 3), s('b', 1, 6), s('c', 5, 8)];
      final pins = {'b': 0};
      final without = layoutLanes(open, 2, pinned: pins);
      final withDone = layoutLanes(
        [s('x', 0, 9), ...open, s('y', 2, 3)],
        2,
        pinned: {...pins, 'x': 0, 'y': 1},
        trailing: {'x', 'y'},
      );
      for (final k in ['a', 'b', 'c']) {
        expect(withDone.laneOf[k], without.laneOf[k], reason: k);
      }
    });
  });

  test('the board lays out what the filter shows, done cards trailing', () {
    final store = sampleCatalogue(now);
    store.holdPlaces();
    final g = handIn(store, raise: true);
    final pinned = {
      for (final e in store.board().layout.laneOf.entries) e.key: e.value,
    };
    expect(store.board().layout.laneOf, isNot(contains(barOf(g))));
    final shown = store.board(includeDone: true);
    expect(shown.groups.map((x) => x.key), contains(g.key));
    expect(shown.layout.laneOf, contains(barOf(g)));
    expect(shown.layout.trailing, contains(barOf(g)));
    final done = shown.groups.firstWhere((x) => x.key == g.key);
    expect(done.done, isTrue);
    expect(done.faded, isFalse, reason: 'handed in: full colour');
    // The work in hand keeps its lanes.
    for (final e in pinned.entries) {
      expect(shown.layout.laneOf[e.key], e.value, reason: e.key);
    }
    expect(shown.layout.trailing, everyElement(isNot(isIn(pinned.keys))));
    // Its place was kept: back on the lane it had while in hand.
    expect(shown.layout.laneOf[barOf(g)], laneInHand[g.key]);
    expect(shown.layout.pinned, isNot(contains(barOf(g))));
  });

  testWidgets('the mark fits a bar of any width', (t) async {
    final day = DateTime(2026, 11, 27);
    for (final width in [4.0, 12.0, 30.0, 60.0, 200.0]) {
      final window = ValueNotifier(ChartWindow(day, 1));
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Center(
            child: SizedBox(
              width: width,
              height: ChartBoard.rowExtent,
              child: ChartBar(
                window: window,
                start: day,
                end: day,
                color: Colors.amber,
                stage: 'LO',
                done: true,
              ),
            ),
          ),
        ),
      );
      expect(t.takeException(), isNull, reason: '$width');
      final mark = find.byType(DoneMark);
      expect(mark, findsOneWidget, reason: '$width');
      expect(t.getSize(mark).width, lessThanOrEqualTo(width));
    }
  });

  testWidgets('hand in, then 「완료한 것도 보기」 on both charts, marked', (t) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = sampleCatalogue(now);
    final g = handIn(store);
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AppShell(
          initialView: AppView.timeline,
          reader: SyncCatalogueReader(store),
          store: store,
          clock: () => now,
        ),
      ),
    );
    await t.pumpAndSettle();
    final tl = find.byKey(Key('tl-bar-${g.key}'));
    final work = find.byKey(Key('work-bar-${barOf(g)}'));
    Future<void> view(AppView v) async {
      await t.tap(find.byKey(Key('view-tab-${v.name}')));
      await t.pumpAndSettle();
    }

    // At its full colour, with the done mark on it.
    void marked(Finder bar) {
      expect(bar, findsOneWidget);
      expect(
        find.descendant(of: bar, matching: find.byType(DoneMark)),
        findsOneWidget,
      );
      for (final o in t.widgetList<Opacity>(
        find.descendant(of: bar, matching: find.byType(Opacity)),
      )) {
        expect(o.opacity, 1);
      }
    }

    // By default the handed-in card is on neither chart.
    expect(tl, findsNothing);
    await view(AppView.work);
    expect(work, findsNothing);

    // Shown from the work chart's own filter button: on both, marked.
    await toggleDone(t);
    marked(work);
    // Only the done bar has one.
    expect(find.byType(DoneMark), findsOneWidget);
    await view(AppView.timeline);
    marked(tl);

    // Off again: gone from both.
    await toggleDone(t);
    expect(tl, findsNothing);
    await view(AppView.work);
    expect(work, findsNothing);
  });
}
