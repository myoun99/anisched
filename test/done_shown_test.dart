// Done work on both charts (유저 2026-12-06: 「완료처리하니까 스케줄표랑
// 작업예정표에서 사라지는데, 완료된것도 보이게할수있나. 둘다 동일하게」):
// the list, the schedule chart and the work chart follow one filter, and
// draw what is not in hand by one fade rule (PartGroup.faded).
import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/models/lanes.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/text/strings.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

/// A card with a bar of its own on both charts (no plan spans), its
/// tasks all handed in.
PartGroup handIn(CatalogueStore s) {
  final lanes = s.board().layout;
  final g = s.partGroups().firstWhere(
    (g) =>
        g.planSpans.isEmpty &&
        g.kickoffAt != null &&
        g.dueAt != null &&
        lanes.laneOf.containsKey(g.key),
  );
  s.setStatusMany([for (final t in g.tasks) t.id], TaskStatus.submitted);
  return g;
}

Future<void> toggleDone(WidgetTester t) async {
  await t.tap(find.byKey(const Key('filter-button')));
  await t.pumpAndSettle();
  await t.tap(find.text(S.showDone.t));
  await t.pumpAndSettle();
}

void main() {
  group('trailing bars', () {
    final d = DateTime.utc(2026, 12, 1);
    Span s(String k, int a, int b) =>
        Span(k, d.add(Duration(days: a)), d.add(Duration(days: b)));

    test('come after the rest, pins ignored, never over the limit', () {
      // The done bar starts first and is pinned to lane 0 (from when it
      // was open); the pinned open bar keeps lane 0 all the same.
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
    final g = handIn(store);
    final pinned = {
      for (final e in store.board().layout.laneOf.entries) e.key: e.value,
    };
    expect(store.board().layout.laneOf, isNot(contains(g.key)));
    final shown = store.board(includeDone: true);
    expect(shown.groups.map((x) => x.key), contains(g.key));
    expect(shown.layout.laneOf, contains(g.key));
    expect(shown.layout.trailing, contains(g.key));
    expect(
      shown.groups.firstWhere((x) => x.key == g.key).faded,
      isTrue,
      reason: 'handed in: faded',
    );
    // The work in hand keeps its lanes.
    for (final e in pinned.entries) {
      expect(shown.layout.laneOf[e.key], e.value, reason: e.key);
    }
    expect(shown.layout.trailing, everyElement(isNot(isIn(pinned.keys))));
  });

  testWidgets('hand in, then 「완료한 것도 보기」 on both charts, faded', (t) async {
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
    final work = find.byKey(Key('work-bar-${g.key}'));
    Future<void> view(AppView v) async {
      await t.tap(find.byKey(Key('view-tab-${v.name}')));
      await t.pumpAndSettle();
    }

    bool faded(Finder f) => t.widget<ChartBar>(f).faded;

    // By default the handed-in card is on neither chart.
    expect(tl, findsNothing);
    await view(AppView.work);
    expect(work, findsNothing);

    // Shown from the work chart's own filter button: on both, faded.
    await toggleDone(t);
    expect(work, findsOneWidget);
    expect(faded(work), isTrue);
    await view(AppView.timeline);
    expect(tl, findsOneWidget);
    expect(faded(tl), isTrue);

    // Off again: gone from both.
    await toggleDone(t);
    expect(tl, findsNothing);
    await view(AppView.work);
    expect(work, findsNothing);
  });
}
