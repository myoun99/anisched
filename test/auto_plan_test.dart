import 'package:anisched/src/models/auto_plan.dart';
import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/models/lanes.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/store_reads.dart';

/// 「예정에 놓기」 (유저 2026-12-24): the strip's tap, 「모두 놓기」 and the
/// card's 「마감에 맞춰 놓기」 are one rule.
void main() {
  // December 2026: the 7th is a Monday; 12–13 and 19–20 are weekends.
  DateTime d(int day) => DateTime.utc(2026, 12, day);
  bool weekend(DateTime x) => x.weekday >= DateTime.saturday;

  group('how many days', () {
    test('cuts left over the usual speed, rounded up', () {
      expect(daysNeeded(10, 4), 3);
      expect(daysNeeded(8, 4), 2);
      expect(daysNeeded(1, 4), 1);
      // 3 cuts at 3 in 15 days are 15 days, not a rounding error's 16.
      expect(daysNeeded(3, 3 / 15), 15);
    });

    test('no speed to go by', () {
      expect(daysNeeded(10, null), isNull);
      expect(daysNeeded(10, 0), isNull);
    });
  });

  group('where', () {
    AutoPlan plan({
      int today = 7,
      int? days,
      int? due,
      int? kickoff,
      List<List<(int, int)>> bars = const [[]],
    }) => autoPlan(
      today: d(today),
      days: days,
      due: due == null ? null : d(due),
      kickoff: kickoff == null ? null : d(kickoff),
      off: weekend,
      bars: [
        for (final lane in bars)
          [
            // Bars are made of instants: these days here, wherever that is.
            for (final (a, b) in lane)
              Span('$a', DateTime(2026, 12, a), DateTime(2026, 12, b)),
          ],
      ],
    );
    AutoPlan at(int start, int end, int? lane) =>
        (start: d(start), end: d(end), lane: lane);

    test('ends on the deadline, days off skipped and not counted', () {
      expect(plan(days: 3, due: 18), at(16, 18, 0));
      // Over the weekend: Friday, then Monday and Tuesday.
      expect(plan(days: 3, due: 15), at(11, 15, 0));
      // Due on a Sunday: the last working day before it.
      expect(plan(days: 2, due: 13), at(10, 11, 0));
    });

    test('never starts before today', () {
      expect(plan(days: 9, due: 9), at(7, 9, 0));
      expect(plan(today: 12, days: 9, due: 15), at(14, 15, 0));
      // Nothing but days off left: those.
      expect(plan(today: 12, days: 2, due: 13), at(12, 13, 0));
      expect(plan(days: 1, due: 7), at(7, 7, 0));
      expect(plan(days: 3, due: 7), at(7, 7, 0)); // due today is not past
    });

    test('no usual speed: the kickoff (today, when past) to the deadline', () {
      expect(plan(due: 18, kickoff: 10), at(10, 18, 0));
      expect(plan(due: 18, kickoff: 1), at(7, 18, 0));
      expect(plan(due: 18), at(7, 18, 0));
      expect(plan(due: 9, kickoff: 20), at(9, 9, 0));
    });

    test('no deadline, or one past: from today, as many working days', () {
      expect(plan(days: 6), at(7, 14, 0));
      expect(plan(days: 6, due: 4), at(7, 14, 0));
      expect(plan(today: 12, days: 1), at(14, 14, 0));
      expect(plan(), at(7, 7, 0));
      expect(plan(due: 6, kickoff: 1), at(7, 7, 0));
    });

    test('the first lane free on all of the days', () {
      expect(
        plan(
          days: 3,
          due: 18,
          bars: [
            [(18, 20)],
            [(7, 15)],
          ],
        ),
        at(16, 18, 1),
      );
      expect(
        plan(
          days: 3,
          due: 18,
          bars: [
            [(7, 15)],
            [],
          ],
        ),
        at(16, 18, 0),
      );
    });

    test('none: the latest stretch some lane has free before it', () {
      // Lane 1 is free up to the 10th, lane 0 up to the 9th.
      expect(
        plan(
          days: 3,
          due: 18,
          bars: [
            [(10, 18)],
            [(11, 18)],
          ],
        ),
        at(8, 10, 1),
      );
      // Between two bars, across the weekend.
      expect(
        plan(
          days: 2,
          due: 18,
          bars: [
            [(7, 10), (15, 18)],
          ],
        ),
        at(11, 14, 0),
      );
      // Without a speed too, as long as the stretch it stands for.
      expect(
        plan(
          due: 18,
          kickoff: 16,
          bars: [
            [(17, 18)],
          ],
        ),
        at(14, 16, 0),
      );
    });

    test('the first days there are, and the last ones worked, count too', () {
      expect(
        plan(
          days: 2,
          due: 18,
          bars: [
            [(9, 18)],
          ],
        ),
        at(7, 8, 0),
      );
      // To a Sunday deadline there is a bar on the Saturday only: the
      // days worked fit before it.
      expect(
        plan(
          due: 13,
          kickoff: 10,
          bars: [
            [(12, 12)],
          ],
        ),
        at(10, 11, 0),
      );
    });

    test('no deadline ahead and no room now: the first days there is', () {
      expect(
        plan(
          days: 2,
          bars: [
            [(8, 8)],
          ],
        ),
        at(9, 10, 0),
      );
      // Over the weekend, and on whichever lane is free first.
      expect(
        plan(
          days: 2,
          bars: [
            [(7, 20)],
            [(7, 10)],
          ],
        ),
        at(11, 14, 1),
      );
      // A deadline past is no deadline; no speed is a single day.
      expect(
        plan(
          days: 2,
          due: 4,
          bars: [
            [(7, 11)],
          ],
        ),
        at(14, 15, 0),
      );
      expect(
        plan(
          bars: [
            [(7, 7)],
          ],
        ),
        at(8, 8, 0),
      );
      // Due today is still ahead.
      expect(
        plan(
          days: 1,
          due: 7,
          bars: [
            [(7, 7)],
          ],
        ),
        at(7, 7, null),
      );
    });

    test('nowhere before the deadline: the overflow rows', () {
      expect(
        plan(
          days: 3,
          due: 18,
          bars: [
            [(7, 18)],
          ],
        ),
        at(16, 18, null),
      );
      expect(
        plan(
          days: 3,
          due: 9,
          bars: [
            [(8, 8)],
          ],
        ),
        at(7, 9, null),
      );
    });
  });

  group('on the store', () {
    late AppDatabase db;
    late CatalogueStore store;
    late int work;
    late int lo;
    late int ep;
    final now = DateTime(2026, 12, 7, 10);

    setUp(() {
      db = openAppDatabase(':memory:');
      store = CatalogueStore(db, clock: () => now);
      work = store.createWork('W');
      lo = store.stages(work).firstWhere((s) => s.name == 'LO').id;
      ep = store.addEpisode(work, '1');
    });
    tearDown(() => db.close());

    var cut = 0;
    String card(String label, int cuts, {int? due}) {
      final p = store.addPart(ep, label);
      for (var i = 0; i < cuts; i++) {
        store.addCut(ep, '${++cut}', partId: p);
      }
      store.addTasksForPart(p, lo);
      if (due != null) {
        store.setPartDue(p, lo, DateTime(2026, 12, due, 23, 59));
      }
      return 'part:$p:$lo';
    }

    PartGroup group(String key) =>
        store.partGroups().firstWhere((g) => g.key == key);
    (int, int, int?) placed(String key) {
      final s = group(key).planSpans.single;
      return (s.start.toLocal().day, s.end.toLocal().day, s.lane);
    }

    /// 40 LO cuts handed in within the 20 working days of the window: 2 a
    /// day.
    void twoADay() {
      final done = card('done', 40);
      store.setStatusMany([
        for (final t in group(done).tasks) t.id,
      ], TaskStatus.submitted);
      final pace = store.stagePaces().single.recent;
      expect((pace.cuts, pace.workDays, pace.perDay), (40, 20, 2));
    }

    test('the days its cuts left take at the speed its signal goes by', () {
      twoADay();
      final a = card('A', 6, due: 18);
      store.setStatus(group(a).tasks.first.id, TaskStatus.submitted);
      final spans = store.placeInPlan([a]); // 5 left: 3 days
      expect(placed(a), (16, 18, 0));
      final said = spans.values.single;
      expect((said.start.day, said.end.day, said.lane), placed(a));
      expect((spans.keys.single, said.id), (a, group(a).planSpans.single.id));
      expect(store.board().unplaced, isEmpty);
      final s = group(a).planSpans.single;
      expect(
        (s.start.toLocal().hour, s.end.toLocal().hour, s.end.toLocal().minute),
        (0, 23, 59),
      );
    });

    test('several: the soonest deadline first, each beside the ones before; '
        'one write, one undo step', () async {
      twoADay();
      final late = card('late', 4, due: 18);
      final soon = card('soon', 4, due: 17);
      final third = card('third', 4, due: 18);
      final none = card('none', 2);
      final history = UndoHistory.attach(db);
      addTearDown(history.detach);
      await Future<void>.value();
      // Two lanes. Due 17: 16–17. Due 18: 17–18 on the other lane, then
      // the latest two days still free before those.
      final order = store.placeInPlan([none, third, late, soon]).keys.toList();
      expect(order, [soon, late, third, none]);
      expect(placed(soon), (16, 17, 0));
      expect(placed(late), (17, 18, 1));
      expect(placed(third), (15, 16, 1));
      expect(placed(none), (7, 7, 0));
      expect(store.calendarLayout().layout.overflow, isEmpty);
      await Future<void>.value();
      expect(history.undo(), isTrue);
      expect(store.board().unplaced, hasLength(4));
      expect(db.select('SELECT 1 FROM plan_spans;'), isEmpty);
      expect(history.redo(), isTrue);
      expect(placed(third), (15, 16, 1));
    });

    test('no room before the deadline: held on the overflow rows', () {
      store.settings.parallelLanes = 1;
      final wall = card('wall', 1);
      store.addPlanSpan(wall, DateTime(2026, 12, 7), DateTime(2026, 12, 18));
      final a = card('A', 1, due: 10);
      store.placeInPlan([a]);
      expect(placed(a), (7, 10, overflowPin));
      expect(store.calendarLayout().layout.overflow, {
        group(a).planSpans.single.key,
      });
      // The bar that was there has not moved.
      expect(placed(wall), (7, 18, 0));
    });

    test('in one write with others, beside what they have just put', () {
      twoADay();
      store.settings.parallelLanes = 1;
      final a = card('A', 4, due: 18);
      final b = card('B', 4, due: 18);
      store
        ..placeInPlan([a])
        ..deletePlanSpan(group(a).planSpans.single.id)
        ..batch(() {
          store
            ..addPlanSpan(
              a,
              DateTime(2026, 12, 17),
              DateTime(2026, 12, 18),
              lane: 0,
            )
            ..placeInPlan([b]);
        });
      expect(placed(b), (15, 16, 0));
    });

    test('a planned card, one done or an unknown key is left as it is', () {
      final a = card('A', 1, due: 10);
      final done = card('done', 1, due: 10);
      store
        ..addPlanSpan(a, DateTime(2026, 12, 8), DateTime(2026, 12, 9))
        ..setStatus(group(done).tasks.single.id, TaskStatus.submitted);
      final before = db.select('SELECT id, start_at, end_at FROM plan_spans;');
      expect(store.placeInPlan([a, done, 'part:99:99']), isEmpty);
      expect(
        db
            .select('SELECT id, start_at, end_at FROM plan_spans;')
            .map((r) => r.values),
        before.map((r) => r.values),
      );
    });

    test('the days off the user marked are skipped', () {
      twoADay();
      store.addRestDays(DateTime(2026, 12, 17));
      final a = card('A', 4, due: 18);
      store.placeInPlan([a]);
      expect(placed(a), (16, 18, 0));
    });
  });

  // One list for the strip: the views never filter it again.
  test('the cards waiting to be planned: open work in hand with no plan, '
      'the soonest deadline first, no deadline last', () {
    final db = openAppDatabase(':memory:');
    addTearDown(db.close);
    final store = CatalogueStore(db, clock: () => DateTime(2026, 12, 7, 10));
    final w = store.createWork('W');
    final lo = store.stages(w).firstWhere((s) => s.name == 'LO').id;
    final ep = store.addEpisode(w, '1');
    final keys = <String, String>{};
    final tasks = <String, List<int>>{};
    for (final (label, due) in [
      ('none', null),
      ('late', 20),
      ('soon', 9),
      ('past', 1),
      ('planned', 8),
      ('waiting', 8),
      ('half waiting', 12),
      ('handed off', 8),
      ('put away', 8),
      ('done', 8),
    ]) {
      final r = store.addPart(ep, label);
      store
        ..addCut(ep, '$label 1', partId: r)
        ..addCut(ep, '$label 2', partId: r);
      tasks[label] = store.addTasksForPart(r, lo);
      if (due != null) store.setPartDue(r, lo, DateTime(2026, 12, due, 23));
      keys[label] = 'part:$r:$lo';
    }
    store
      ..addPlanSpan(
        keys['planned']!,
        DateTime(2026, 12, 7),
        DateTime(2026, 12, 8),
      )
      ..setWaitingMany(tasks['waiting']!, waiting: true)
      ..setWaitingMany([tasks['half waiting']!.first], waiting: true)
      ..handOff(tasks['handed off']!)
      ..archiveTasks(tasks['put away']!)
      ..setStatusMany(tasks['done']!, TaskStatus.submitted);
    final wanted = [
      for (final l in ['past', 'soon', 'half waiting', 'late', 'none']) keys[l],
    ];
    expect(store.board().unplaced, wanted);
    // Whatever the filter shows beside them.
    final all = store.board(
      includeDone: true,
      includeHandedOff: true,
      includeArchived: true,
    );
    expect(all.unplaced, wanted);
    // Never both a bar and in the strip.
    expect(
      {for (final s in all.layout.spans) s.group}.intersection({...wanted}),
      isEmpty,
    );
  });
}
