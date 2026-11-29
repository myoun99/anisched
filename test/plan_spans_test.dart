import 'package:anisched/src/models/lanes.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/schema.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

/// A card's work plan in several spans (유저 2026-11-29), each its own bar.
void main() {
  test('v23: each plan becomes one span, with its lane', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    migrate(db, steps: migrations.where((m) => m.version <= 22).toList());
    for (final sql in [
      "INSERT INTO works (title, currency, created_at) VALUES ('W', 'JPY', 0)",
      "INSERT INTO work_stages (work_id, name, position) VALUES (1, 'LO', 0)",
      "INSERT INTO episodes (work_id, number, sort_key) VALUES (1, '1', '')",
      "INSERT INTO parts (episode_id, label, sort_key) VALUES (1, 'A', 'a'), "
          "(1, 'B', 'b')",
      "INSERT INTO storyboards (episode_id, label) VALUES (1, '콘티')",
      '''
INSERT INTO cuts (episode_id, number, sort_key, part_id) VALUES
  (1, '1', '', 1), (1, '2', '', 2), (1, '3', '', NULL), (1, '4', '', NULL)''',
      '''
INSERT INTO tasks (id, stage_id, cut_id, storyboard_id, plan_start_at,
                   plan_end_at) VALUES
  (1, 1, 1, NULL, NULL, NULL),
  (2, 1, 2, NULL, NULL, NULL),
  (3, 1, 3, NULL, 300, 400),
  (4, 1, 4, NULL, 100, 350),
  (5, 1, NULL, 1, 500, 600)''',
      'INSERT INTO part_stage_plans VALUES (1, 1, 100, 200), (2, 1, 150, NULL)',
      'INSERT INTO part_stage_dues VALUES (2, 1, 900)',
      "INSERT INTO lane_pins VALUES ('part:1:1', 2), ('storyboard:5', 1)",
    ]) {
      db.execute(sql);
    }

    migrate(db);

    expect(
      db
          .select(
            'SELECT part_id, episode_id, stage_id, task_id, start_at, '
            'end_at, lane FROM plan_spans ORDER BY id;',
          )
          .map((r) => r.values),
      [
        [1, null, 1, null, 100, 200, 2], // pinned lane moved onto it
        [2, null, 1, null, 150, 900, null], // missing end: the deadline
        [null, null, null, 5, 500, 600, 1], // the storyboard's own
        [null, 1, 1, null, 100, 400, null], // part-less cuts: one card span
      ],
    );
  });

  group('a card in three spans', () {
    late AppDatabase db;
    late CatalogueStore store;
    var now = DateTime(2026, 11, 28, 14);
    late int lo;
    late int part;
    late int partB;
    late String card;

    setUp(() {
      now = DateTime(2026, 11, 28, 14);
      db = openAppDatabase(':memory:');
      store = CatalogueStore(db, clock: () => now)..settings.restWeekdays = {};
      final work = store.createWork('W');
      lo = store.stages(work).firstWhere((s) => s.name == 'LO').id;
      final ep = store.addEpisode(work, '1');
      part = store.addPart(ep, 'A');
      partB = store.addPart(ep, 'B');
      store
        ..addCuts(ep, ['1', '2', '3', '4'], partId: part)
        ..addCuts(ep, ['5'], partId: partB)
        ..addTasksForPart(part, lo)
        ..addTasksForPart(partB, lo);
      card = 'part:$part:$lo';
    });

    tearDown(() => db.close());

    DateTime day(int m, int d) => DateTime(2026, m, d);
    DateTime endOf(int m, int d) => DateTime(2026, m, d, 23, 59);

    test('each span is its own bar; another card fits between them', () {
      final ids = [
        store.addPlanSpan(card, day(12, 1), endOf(12, 3)),
        store.addPlanSpan(card, day(12, 7), endOf(12, 9)),
        store.addPlanSpan(card, day(12, 12), endOf(12, 12)),
      ];
      store.setPartPlan(partB, lo, start: day(12, 4), end: endOf(12, 6));
      final layout = store.calendarLayout().layout;
      final a = [
        for (final s in layout.spans)
          if (s.group == card) s,
      ];
      expect(a.map((s) => s.key), [for (final id in ids) 'span:$id']);
      // B sits in the gap of A's line.
      expect(layout.laneOf.values.toSet(), {0});
      final b = layout.spans.singleWhere((s) => s.group != card);
      expect(b.key, startsWith('span:'));
      expect(store.partGroups().first.planSpans, hasLength(3));
    });

    test('a span keeps its own lane; moved, its dates change and its lane '
        'stays', () {
      final a = store.addPlanSpan(card, day(12, 1), endOf(12, 3), lane: 1);
      final b = store.addPlanSpan(card, day(12, 7), endOf(12, 9));
      store.holdPlaces(); // b is held where it shows
      var layout = store.calendarLayout().layout;
      expect((layout.laneOf['span:$a'], layout.laneOf['span:$b']), (1, 0));
      store
        ..pinLane('span:$b', 1)
        ..updatePlanSpan(a, day(12, 2), endOf(12, 4));
      layout = store.calendarLayout().layout;
      expect((layout.laneOf['span:$a'], layout.laneOf['span:$b']), (1, 1));
      store.deletePlanSpan(a);
      expect(store.partGroups().first.planSpans.map((s) => s.id), [b]);
      store.clearLanePins();
      expect(store.partGroups().first.planSpans.single.lane, isNull);
    });

    test('the plan pace runs over the days left in all spans; between '
        'spans today asks nothing', () {
      store
        ..addPlanSpan(card, day(11, 30), endOf(12, 1)) // 2 days
        ..addPlanSpan(card, day(12, 5), endOf(12, 7)); // 3 days
      Pace pace() => store.paceOf(store.partGroups().first)!;

      var p = pace(); // 11/28: before the first
      expect((p.remaining, p.workDays, p.startsLater), (4, 5, true));
      expect(p.perDay, 4 / 5);
      expect(p.today, 0);

      now = DateTime(2026, 12, 3, 10); // between the two
      p = pace();
      expect((p.workDays, p.outsidePlan, p.today), (3, true, 0));

      now = DateTime(2026, 12, 6, 10); // inside the second
      p = pace();
      expect((p.workDays, p.outsidePlan, p.today), (2, false, 2));

      now = DateTime(2026, 12, 7, 10); // the last day of the last span
      p = pace();
      expect((p.workDays, p.outsidePlan, p.today), (1, false, 4));
      expect(p.end, endOf(12, 7).toUtc()); // the last span's end

      now = DateTime(2026, 12, 9, 10); // after the last
      p = pace();
      expect((p.workDays, p.behind, p.today), (0, true, 4));
    });

    test('the dashboard lists the cards planned for today', () {
      store
        ..addPlanSpan(card, day(11, 27), endOf(11, 29))
        ..addPlanSpan(card, day(12, 5), endOf(12, 7))
        ..setPartPlan(partB, lo, start: day(12, 1), end: endOf(12, 2));
      final plan = store.dashboard().todayPlan.single;
      expect(plan.group.partId, part);
      expect(plan.spanEnd, endOf(11, 29).toUtc());
      expect((plan.spanDay, plan.spanDays), (2, 3));
      expect(plan.remaining, 4);
      expect(plan.today, 4 / 5); // 2 days left here, 3 in the next span
    });

    test('spans go with their card, and undo brings them back', () async {
      final history = UndoHistory.attach(db);
      addTearDown(history.detach);
      store.addPlanSpan(card, day(12, 1), endOf(12, 3));
      await Future<void>.value();
      expect(history.undo(), isTrue);
      expect(store.partGroups().first.planSpans, isEmpty);
      expect(history.redo(), isTrue);
      expect(store.partGroups().first.planSpans, hasLength(1));

      store.deleteTasks([for (final t in store.partGroups().first.tasks) t.id]);
      expect(db.select('SELECT 1 FROM plan_spans'), isEmpty);
    });

    test('bench: 1,000 cards of three spans laid out', () {
      final work = store.createWork('대량');
      final genga = store.stages(work).firstWhere((s) => s.name == '원화').id;
      final ep = store.addEpisode(work, '1');
      for (var i = 0; i < 1000; i++) {
        final p = store.addPart(ep, 'P$i');
        store
          ..addCuts(ep, ['${10 + i}'], partId: p)
          ..addTasksForPart(p, genga);
        // Straight in: the layout is what is measured.
        for (var k = 0; k < 3; k++) {
          db.execute(
            'INSERT INTO plan_spans (part_id, stage_id, start_at, end_at) '
            'VALUES (?, ?, ?, ?);',
            [
              p,
              genga,
              DateTime(2026, 12, 1 + k * 5 + i % 3).millisecondsSinceEpoch,
              DateTime(2026, 12, 3 + k * 5 + i % 3).millisecondsSinceEpoch,
            ],
          );
        }
      }
      final sw = Stopwatch()..start();
      final layout = store.calendarLayout().layout;
      sw.stop();
      expect(layout.spans.length, greaterThanOrEqualTo(3000));
      // ignore: avoid_print
      print('layout, 1,000 cards × 3 spans: ${sw.elapsedMilliseconds}ms');
      expect(sw.elapsedMilliseconds, lessThan(5000));
    });
  });

  test('a span cannot end before it starts', () {
    final db = openAppDatabase(':memory:');
    addTearDown(db.close);
    final store = CatalogueStore(db);
    expect(
      () => store.addPlanSpan(
        'part:1:1',
        DateTime(2026, 12, 2),
        DateTime(2026, 12, 1),
      ),
      throwsArgumentError,
    );
    expect(Span('k', DateTime(2026), DateTime(2026)).group, 'k');
  });
}
