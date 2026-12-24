import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/models/holidays.dart';
import 'package:anisched/src/models/work_time.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/store_reads.dart';

/// Timer time by work day (유저 2026-11-30: the 「작업 시간」 card).
void main() {
  late AppDatabase db;
  late CatalogueStore store;
  final now = DateTime(2026, 11, 28, 14); // a Saturday
  late int lo;
  late int genga;
  late int workA;
  late int workB;
  late int client;
  late List<int> a;
  late List<int> b;
  late int partA;

  void interval(DateTime start, Duration length, int? task) => db.execute(
    'INSERT INTO work_intervals (started_at, stopped_at, task_id) '
    'VALUES (?, ?, ?);',
    [
      start.millisecondsSinceEpoch,
      start.add(length).millisecondsSinceEpoch,
      task,
    ],
  );

  const h = Duration(hours: 1);

  setUp(() {
    db = openAppDatabase(':memory:');
    store = CatalogueStore(db, clock: () => now)
      ..settings.dayStartMinutes = 5 * 60;
    client = store.addClient('회사', color: 0xFF112233);
    workA = store.createWork('작품A', clientId: client);
    workB = store.createWork('작품B');
    lo = store.stages(workA).firstWhere((s) => s.name == 'LO').id;
    genga = store.stages(workB).firstWhere((s) => s.name == '원화').id;
    final epA = store.addEpisode(workA, '7');
    partA = store.addPart(epA, 'A');
    store.addCuts(epA, ['1', '2'], partId: partA);
    a = store.addTasksForPart(partA, lo);
    final epB = store.addEpisode(workB, '1');
    b = [store.addTask(genga, cutId: store.addCut(epB, '5'))];

    // Fri 27: A/LO 10:00–12:00 · Fri 23:00 → Sat 06:00 on B/원화 (across
    // the 5:00 day start) · Sat 28: A/LO 09:00–10:00 · no task 11:00–11:30.
    interval(DateTime(2026, 11, 27, 10), h * 2, a[0]);
    interval(DateTime(2026, 11, 27, 23), h * 7, b[0]);
    interval(DateTime(2026, 11, 28, 9), h, a[1]);
    interval(DateTime(2026, 11, 28, 11), h ~/ 2, null);
    store
      ..settings.holidayCountry = HolidayCountry.japan
      ..addRestDays(DateTime(2026, 11, 26));
  });

  tearDown(() => db.close());

  test('a stretch is cut at the day start, wherever midnight falls', () {
    final pieces = splitByWorkDay(
      DateTime(2026, 11, 27, 23),
      DateTime(2026, 11, 28, 6),
      5 * 60,
    ).toList();
    expect(pieces.map((p) => (p.day, p.end.difference(p.start))), [
      (DateTime(2026, 11, 27), h * 6),
      (DateTime(2026, 11, 28), h),
    ]);
    // With days turning at midnight, at midnight.
    expect(
      splitByWorkDay(
        DateTime(2026, 11, 27, 23),
        DateTime(2026, 11, 28, 6),
        0,
      ).map((p) => p.end.difference(p.start)),
      [h, h * 6],
    );
  });

  test('each day\'s time, split by stage, by work and by client; the sum '
      'is the statistics\' worked time', () {
    final from = DateTime(2026, 11, 23);
    final to = DateTime(2026, 11, 30);
    final t = store.workTime(from: from, to: to);
    expect(t.days.map((d) => d.day.day), [23, 24, 25, 26, 27, 28, 29]);
    final fri = t.days[4];
    final sat = t.days[5];
    expect((fri.total, sat.total), (h * 8, h * 2 + h ~/ 2));
    expect(fri.split(WorkTimeBy.stage), {'stage:LO': h * 2, 'stage:원화': h * 6});
    expect(sat.split(WorkTimeBy.stage), {
      'stage:원화': h,
      'stage:LO': h,
      WorkTimeKey.none: h ~/ 2,
    });
    expect(sat.split(WorkTimeBy.work), {
      'work:$workB': h,
      'work:$workA': h,
      WorkTimeKey.none: h ~/ 2,
    });
    // Work with no client and time on no task: one key.
    expect(sat.split(WorkTimeBy.client), {
      WorkTimeKey.none: h + h ~/ 2,
      'client:$client': h,
    });
    // Every split of every day adds up to the day.
    for (final d in t.days) {
      for (final by in WorkTimeBy.values) {
        expect(
          d.split(by).values.fold(Duration.zero, (x, y) => x + y),
          d.total,
        );
      }
    }
    // The keys: most time first, named, with the client's colour.
    expect(t.keys(WorkTimeBy.stage).map((k) => (k.id, k.label, k.total)), [
      ('stage:원화', '원화', h * 7),
      ('stage:LO', 'LO', h * 3),
      (WorkTimeKey.none, '', h ~/ 2),
    ]);
    final byClient = t.keys(WorkTimeBy.client);
    expect(byClient.map((k) => k.id), [WorkTimeKey.none, 'client:$client']);
    expect((byClient.last.label, byClient.last.color), ('회사', 0xFF112233));
    expect(
      t.keys(WorkTimeBy.work).firstWhere((k) => k.id == 'work:$workA').color,
      0xFF112233,
    );

    // A day's parts for a stacked bar: the keys' order, with names.
    expect(t.parts(sat, WorkTimeBy.stage).map((p) => (p.key.label, p.worked)), [
      ('원화', h),
      ('LO', h),
      ('', h ~/ 2),
    ]);
    // What each day is: Sat and Sun rest; a day off wins; a holiday shows.
    expect(t.days.map((d) => d.kind.name), [
      'holiday', // 11/23 근로감사의 날 (Japan)
      'plain',
      'plain',
      'off',
      'plain',
      'rest',
      'rest',
    ]);
    expect(t.days.first.holiday, isNotNull);

    expect(t.total, store.stats(from: from, to: to).total.worked);
    // And the dashboard's today is that day's total.
    expect(store.dashboard().workedToday, sat.total);
    // A range that cuts the long stretch counts its own part only.
    final friday = store.workTime(
      from: DateTime(2026, 11, 27),
      to: DateTime(2026, 11, 28),
    );
    expect(friday.total, h * 8);
    expect(
      friday.total,
      store
          .stats(from: DateTime(2026, 11, 27), to: DateTime(2026, 11, 28))
          .total
          .worked,
    );
  });

  test('a work day is named by the date it starts on, as rest days and '
      'holidays are', () {
    // Sat 02:00 is still Friday's work day (the day starts at 5:00).
    interval(DateTime(2026, 11, 21, 2), h, a[0]);
    final t = store.workTime(
      from: DateTime(2026, 11, 20),
      to: DateTime(2026, 11, 22),
    );
    expect(t.days.map((d) => (d.day.weekday, d.total)), [
      (DateTime.friday, h),
      (DateTime.saturday, Duration.zero),
    ]);
  });

  test('one day in full: its stretches, clipped, and the time per card', () {
    final d = store.workDay(day: DateTime(2026, 11, 28, 12));
    expect(
      (d.day, d.start, d.end),
      (
        DateTime(2026, 11, 28),
        DateTime(2026, 11, 28, 5),
        DateTime(2026, 11, 29, 5),
      ),
    );
    expect(d.stretches.map((s) => (s.start.toLocal().hour, s.length)), [
      (5, h), // the night's stretch, from the day start
      (9, h),
      (11, h ~/ 2),
    ]);
    final card = store.partGroups().firstWhere((g) => g.partId == partA).key;
    final first = d.stretches[1];
    expect(
      (first.card, first.unitLabel, first.stageName),
      (card, 'C002', 'LO'),
    );
    expect(
      (first.workTitle, first.episodeNumber, first.clientName),
      ('작품A', '#07', '회사'),
    );
    expect(d.stretches.last.card, isNull);
    expect(d.cards.map((c) => (c.card, c.worked)), [
      (store.partGroups().firstWhere((g) => g.workId == workB).key, h),
      (card, h),
      (null, h ~/ 2),
    ]);
    expect(d.total, h * 2 + h ~/ 2);
    // Today when no day is given; a running timer counts to now.
    db.execute(
      'INSERT INTO work_intervals (started_at, task_id) VALUES (?, ?);',
      [DateTime(2026, 11, 28, 13).millisecondsSinceEpoch, a[0]],
    );
    final today = store.workDay();
    expect(
      (today.stretches.last.running, today.stretches.last.length),
      (true, h),
    );
  });

  test('the daily goal is kept with the document, none by default, and '
      'undone like any write', () async {
    expect(store.settings.dailyGoalMinutes, isNull);
    expect(store.workTime(from: now, to: now).goal, isNull);
    final history = UndoHistory.attach(db);
    addTearDown(history.detach);
    store.settings.dailyGoalMinutes = 8 * 60;
    expect(store.workTime(from: now, to: now).goal, h * 8);
    await Future<void>.value();
    expect(history.undo(), isTrue);
    expect(store.settings.dailyGoalMinutes, isNull);
    expect(history.redo(), isTrue);
    store.settings.dailyGoalMinutes = null;
    expect(store.settings.dailyGoalMinutes, isNull);
    expect(() => store.settings.dailyGoalMinutes = 0, throwsRangeError);
  });

  test('the reader remembers both reads until a write', () async {
    final reader = SyncCatalogueReader(store, remember: true);
    final from = DateTime(2026, 11);
    final to = DateTime(2026, 12);
    final t = await reader.workTime(from: from, to: to);
    final d = await reader.workDay(day: now);
    expect(identical(await reader.workTime(from: from, to: to), t), isTrue);
    expect(identical(await reader.workDay(day: now), d), isTrue);
    store.setStatus(a[0], TaskStatus.inProgress);
    expect(identical(await reader.workTime(from: from, to: to), t), isFalse);
    expect(identical(await reader.workDay(day: now), d), isFalse);
  });

  test('narrowed to a client or a work like the statistics: only that '
      'time, the same sum', () {
    final from = DateTime(2026, 11, 23);
    final to = DateTime(2026, 11, 30);
    final byWork = store.workTime(from: from, to: to, workId: workB);
    expect(byWork.days, hasLength(7), reason: 'every day, worked or not');
    expect(byWork.total, h * 7);
    expect(byWork.keys(WorkTimeBy.work).map((k) => k.id), ['work:$workB']);
    expect(byWork.keys(WorkTimeBy.stage).map((k) => k.id), ['stage:원화']);
    expect((byWork.days[4].total, byWork.days[5].total), (h * 6, h));

    final byClient = store.workTime(from: from, to: to, clientId: client);
    expect(byClient.total, h * 3, reason: 'no time without a task or client');
    expect(byClient.keys(WorkTimeBy.client).single.id, 'client:$client');
    expect(byClient.keys(WorkTimeBy.work).single.id, 'work:$workA');

    // The same figure as the statistics, whatever the filter.
    for (final (c, w) in [(null, workA), (null, workB), (client, null)]) {
      expect(
        store.workTime(from: from, to: to, clientId: c, workId: w).total,
        store.stats(from: from, to: to, clientId: c, workId: w).total.worked,
        reason: 'client $c work $w',
      );
    }
    expect(
      store.workTime(from: from, to: to, clientId: client, workId: workB).total,
      Duration.zero,
      reason: 'both: that work of that client',
    );
    // A deleted (archived) task is out of a narrowed read, as there.
    store.archive(ArchiveKind.task, a[0]);
    expect(
      store.workTime(from: from, to: to, workId: workA).total,
      store.stats(from: from, to: to, workId: workA).total.worked,
    );
    expect(store.workTime(from: from, to: to, workId: workA).total, h);
  });

  test(
    'a day narrowed the same way; the reader keeps each filter apart',
    () async {
      final sat = store.workDay(day: now, workId: workA);
      expect(sat.stretches.map((s) => (s.workId, s.length)), [(workA, h)]);
      expect(sat.cards.single.worked, h);
      expect(store.workDay(day: now, clientId: client).total, h);
      expect(store.workDay(day: now).total, h * 2 + h ~/ 2);

      final reader = SyncCatalogueReader(store, remember: true);
      final from = DateTime(2026, 11, 23);
      final to = DateTime(2026, 11, 30);
      final all = await reader.workTime(from: from, to: to);
      final one = await reader.workTime(from: from, to: to, workId: workB);
      expect((all.total, one.total), (h * 10 + h ~/ 2, h * 7));
      expect(
        identical(
          await reader.workTime(from: from, to: to, workId: workB),
          one,
        ),
        isTrue,
      );
      expect(
        (await reader.workDay(day: now, workId: workA)).total,
        h,
        reason: 'not the unfiltered day it may have kept',
      );
    },
  );
}
