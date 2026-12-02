// Timings on a large synthetic document, to compare before and after a
// change. Not part of `flutter test` (it is slow on purpose); run it with
//   flutter test tool/bench/bench_test.dart
// and read the table it prints. Numbers are the median of [runs] runs, in
// milliseconds, on a file database (WAL), as the app uses it.

import 'dart:io';

import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/models/stats.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/document_codec.dart';
import 'package:anisched/src/services/document_merge.dart';
import 'package:anisched/src/services/schema.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

const runs = 5;
const works = 20;
const episodes = 5;
const parts = 4;
const cutsPerPart = 25; // 20 × 5 × 4 × 25 = 10,000 cuts
// LO and 원화 on every cut: 20,000 tasks.

final now = DateTime(2026, 11, 27, 14);

void main() {
  test('bench', () async {
    final dir = Directory.systemTemp.createTempSync('anisched-bench');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/bench.db';
    final rows = <(String, double)>[];
    double median(List<double> xs) => (xs..sort())[xs.length ~/ 2];
    double time(void Function() f) {
      final sw = Stopwatch()..start();
      f();
      return sw.elapsedMicroseconds / 1000;
    }

    Future<double> timeAsync(Future<void> Function() f) async {
      final sw = Stopwatch()..start();
      await f();
      return sw.elapsedMicroseconds / 1000;
    }

    void bench(String name, void Function() f) {
      f(); // warm-up
      rows.add((name, median([for (var i = 0; i < runs; i++) time(f)])));
    }

    // ---- build ----
    var db = openAppDatabase(path);
    var store = CatalogueStore(db, clock: () => now);
    final build = time(() => _fill(store));
    final tasks = db.select('SELECT COUNT(*) AS n FROM tasks').first['n'];
    final cuts = db.select('SELECT COUNT(*) AS n FROM cuts').first['n'];
    rows.add(('build ($tasks tasks, $cuts cuts)', build));

    // ---- reads on the main isolate (the store) ----
    bench('taskRows', () => store.taskRows());
    bench('partGroups', () => store.partGroups());
    bench('calendarLayout', () => store.calendarLayout());
    bench('today', () => store.today());
    bench('signals', () => store.signals());
    bench('stagePaces', () => store.stagePaces());
    bench(
      'stats (year, month buckets)',
      () => store.stats(
        from: DateTime(2026),
        to: DateTime(2027),
        bucket: StatsBucket.month,
      ),
    );
    bench(
      'statsTree (year, $cuts cuts)',
      () => store.statsTree(from: DateTime(2026), to: DateTime(2027)),
    );
    // What a schedule tab loads again after every write: three reads of
    // the tasks, or one.
    bench('reload: partGroups + signals + calendarLayout + stagePaces', () {
      store
        ..partGroups()
        ..signals()
        ..calendarLayout()
        ..stagePaces();
    });
    bench('reload: board (one read)', () => store.board());
    bench('dashboard', () => store.dashboard());
    final stretches = db
        .select('SELECT COUNT(*) AS n FROM work_intervals')
        .first['n'];
    bench(
      'workTime (year, $stretches stretches)',
      () => store.workTime(from: DateTime(2026), to: DateTime(2027)),
    );
    bench('workDay (one day)', () => store.workDay(day: now));
    bench(
      'events + holidays (a month)',
      () => store
        ..events(from: DateTime(2026, 11), to: DateTime(2026, 12))
        ..holidays(from: DateTime(2026, 11), to: DateTime(2026, 12)),
    );

    // ---- one date write, as a bar dropped after a drag ----
    final part = db.select('SELECT id FROM parts LIMIT 1').first['id'] as int;
    final stage =
        db.select('SELECT id FROM work_stages LIMIT 1').first['id'] as int;
    store
      ..clearLanePins()
      ..clearGroupOrder();
    rows.add((
      'date write, first (holds every place)',
      time(
        () => store.setPartDue(part, stage, now.add(const Duration(days: 3))),
      ),
    ));
    var day = 4;
    bench(
      'date write, places held',
      () => store.setPartDue(part, stage, now.add(Duration(days: day++))),
    );

    // A date write after some other write (a status, the timer): the
    // bars are read again to see what the changed one now meets.
    final between =
        db.select('SELECT id FROM tasks LIMIT 1').first['id'] as int;
    bench('date write after another write', () {
      store.setStatus(between, TaskStatus.inProgress);
      store.setPartDue(part, stage, now.add(Duration(days: day++)));
    });

    // ---- the same writes with the undo history recording ----
    final history = UndoHistory.attach(db);
    bench(
      'date write, places held, with undo history',
      () => store.setPartDue(part, stage, now.add(Duration(days: day++))),
    );
    final undoTask =
        db.select('SELECT id FROM tasks LIMIT 1').first['id'] as int;
    bench('status write, with undo history', () {
      store.setStatus(undoTask, TaskStatus.inProgress);
      store.setStatus(undoTask, TaskStatus.received);
    });
    await history.detach();
    bench('status write, no history', () {
      store.setStatus(undoTask, TaskStatus.inProgress);
      store.setStatus(undoTask, TaskStatus.received);
    });
    UndoHistory.attach(db);
    // One step of many rows: a whole part's tasks deleted, then undone.
    final bigPart =
        db.select('SELECT id FROM parts LIMIT 1 OFFSET 7').first['id'] as int;
    final partTasks = [
      for (final r in db.select(
        'SELECT t.id FROM tasks t JOIN cuts c ON c.id = t.cut_id '
        'WHERE c.part_id = ?',
        [bigPart],
      ))
        r['id'] as int,
    ];
    rows.add((
      'delete a part (${partTasks.length} tasks), with undo history',
      time(() => store.deleteTasks(partTasks)),
    ));
    await Future<void>.value();
    rows.add(('undo that delete', time(() => UndoHistory.of(db)!.undo())));
    await UndoHistory.of(db)!.detach();

    // ---- every card's plan in three spans (v23) ----
    db.execute('''
INSERT INTO plan_spans (part_id, stage_id, start_at, end_at)
SELECT part_id, stage_id, end_at + k * 432000000, end_at + k * 432000000 + 172800000
FROM plan_spans, (SELECT 1 AS k UNION ALL SELECT 2);''');
    final spans = db.select('SELECT COUNT(*) AS n FROM plan_spans').first['n'];
    bench('calendarLayout ($spans spans)', () => store.calendarLayout());
    bench('partGroups ($spans spans)', () => store.partGroups());

    // ---- document out and in ----
    final out = '${dir.path}/out.anisched';
    rows.add((
      'save (export, VACUUM INTO)',
      median([
        for (var i = 0; i < 3; i++)
          await timeAsync(() => exportDocument(path, out)),
      ]),
    ));
    final copy = '${dir.path}/in.anisched';
    rows.add((
      'open (check + migrate + replace rows)',
      median([
        for (var i = 0; i < 3; i++)
          await timeAsync(() async {
            File(out).copySync(copy);
            await prepareImport(copy);
            importDocumentInto(db, copy);
          }),
      ]),
    ));

    // ---- start: open the file, the reader, the first read ----
    db.close();
    final start = <double>[];
    for (var i = 0; i < 3; i++) {
      start.add(
        await timeAsync(() async {
          db = openAppDatabase(path);
          final reader = await BackgroundCatalogueReader.open(path, writer: db);
          await reader.partGroups();
          await reader.close();
          db.close();
        }),
      );
    }
    rows.add(('start: open + reader + first partGroups', median(start)));
    final boot = <double>[];
    for (var i = 0; i < 3; i++) {
      boot.add(
        await timeAsync(() async {
          db = openAppDatabase(path);
          final reader = await BackgroundCatalogueReader.open(path, writer: db);
          await reader.close();
          db.close();
        }),
      );
    }
    rows.add((
      'start: open + reader ready (before the first frame)',
      median(boot),
    ));
    db = openAppDatabase(path);
    store = CatalogueStore(db, clock: () => now);
    final reader = await BackgroundCatalogueReader.open(path, writer: db);
    rows.add((
      'reader partGroups (isolate round trip)',
      median([
        for (var i = 0; i < runs; i++) await timeAsync(reader.partGroups),
      ]),
    ));
    rows.add((
      'reader statsTree (isolate round trip)',
      median([
        for (var i = 0; i < 3; i++)
          await timeAsync(
            () => reader.statsTree(from: DateTime(2026), to: DateTime(2027)),
          ),
      ]),
    ));
    await reader.close();
    db.close();

    // ---- v28: a v27 document of the same size loses its pay ----
    rows.add(('migrate v27 → v28 (rebuilds tasks, retakes)', _v28(tasks)));

    // ignore: avoid_print
    print(
      [
        '| measure | ms |',
        '|---|---:|',
        for (final (name, ms) in rows) '| $name | ${ms.toStringAsFixed(1)} |',
      ].join('\n'),
    );
  }, timeout: const Timeout(Duration(minutes: 10)));

  // 유저 2026-12-02: several devices, and nothing piling up — what the
  // change log costs a save, and what the stamps cost the document.
  test('sync: save cost and document size', () async {
    final dir = Directory.systemTemp.createTempSync('anisched-sync');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/w.db';
    final db = openAppDatabase(path);
    final store = CatalogueStore(db, clock: () => now);
    _fill(store);
    final out = '${dir.path}/out.anisched';
    final lines = <String>[];
    double ms(void Function() f) {
      final times = <double>[];
      for (var i = 0; i < runs; i++) {
        final sw = Stopwatch()..start();
        f();
        times.add(sw.elapsedMicroseconds / 1000);
      }
      return (times..sort())[runs ~/ 2];
    }

    void row(String name, double time, int size) => lines.add(
      '| $name | ${time.toStringAsFixed(1)} | ${(size / 1024).round()} |',
    );
    var size = 0;
    row(
      'save, no change log',
      ms(() => size = exportDocumentSync(path, out).size),
      size,
    );
    final log = UndoHistory.attach(db, clock: () => now)..syncing = true;
    final ids = [
      for (final r in db.select('SELECT id FROM tasks LIMIT 1000;'))
        r['id'] as int,
    ];
    for (final id in ids) {
      store.setStatus(id, TaskStatus.inProgress);
      await Future<void>.value();
    }
    final logged = db
        .select('SELECT COUNT(*) FROM local_changes;')
        .single
        .columnAt(0);
    row(
      'save, $logged log rows left out (DROP + VACUUM)',
      ms(() => size = exportDocumentSync(path, out).size),
      size,
    );
    const device = (id: 'bench', name: 'Bench', platform: 'linux');
    final stamp = Stopwatch()..start();
    log.stamp(upTo: log.lastSeq, device: device, now: now);
    stamp.stop();
    row(
      'stamp 1,000 changed tasks + save',
      stamp.elapsedMicroseconds / 1000 +
          ms(() => size = exportDocumentSync(path, out).size),
      size,
    );
    log.markSynced(log.lastSeq);
    // The worst case: every row of every table changed since v29.
    db.execute('BEGIN');
    for (final r in db.select(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'local_%';",
    )) {
      db.execute('UPDATE "${r['name']}" SET changed_at = ?;', [
        now.millisecondsSinceEpoch,
      ]);
    }
    db.execute('COMMIT');
    row(
      'every row stamped + save',
      ms(() => size = exportDocumentSync(path, out).size),
      size,
    );
    // A merge: the other device's save under 1,000 changes of this one.
    final theirs = '${dir.path}/theirs.anisched';
    exportDocumentSync(path, theirs);
    for (final id in ids) {
      store.setTaskNote(id, 'n$id');
      await Future<void>.value();
    }
    final mine = '${dir.path}/mine.anisched';
    final merging = Stopwatch()..start();
    exportDocumentSync(path, mine);
    final merged = rebaseOnto(db, remotePath: theirs, localPath: mine);
    merging.stop();
    row(
      'merge: snapshot + rebase of ${merged.replayed} changes',
      merging.elapsedMicroseconds / 1000,
      0,
    );
    // And one whose changes move bars: the lanes are settled again.
    final theirs2 = '${dir.path}/theirs2.anisched';
    exportDocumentSync(path, theirs2);
    final cards = db.select(
      'SELECT part_id, stage_id FROM part_stage_dues LIMIT 20;',
    );
    for (final c in cards) {
      store.setPartDue(
        c['part_id'] as int,
        c['stage_id'] as int,
        now.add(const Duration(days: 9)),
      );
      await Future<void>.value();
    }
    final merging2 = Stopwatch()..start();
    exportDocumentSync(path, mine);
    final moved = rebaseOnto(db, remotePath: theirs2, localPath: mine);
    merging2.stop();
    row(
      'merge: ${moved.replayed} deadline changes (lanes settled again)',
      merging2.elapsedMicroseconds / 1000,
      0,
    );
    await log.detach();
    db.close();
    // ignore: avoid_print
    print(['| sync | ms | KiB |', '|---|---:|---:|', ...lines].join('\n'));
  }, timeout: const Timeout(Duration(minutes: 10)));
}

/// 20 works × 5 episodes × 4 parts × 25 cuts, LO and 원화 on each, with
/// deadlines, plans, statuses, timer stretches and events spread around.
void fillForProbe(CatalogueStore store) => _fill(store);

void _fill(CatalogueStore store) {
  final db = store.db;
  db.execute('BEGIN');
  var n = 0;
  for (var w = 0; w < works; w++) {
    final client = store.addClient('회사 $w', color: 0xFF000000 + w);
    final work = store.createWork('작품 $w', clientId: client);
    final stages = [
      for (final s in store.stages(work))
        if (s.name == 'LO' || s.name == '원화') s.id,
    ];
    for (var e = 0; e < episodes; e++) {
      final ep = store.addEpisode(work, '#${e + 1}');
      for (var p = 0; p < parts; p++) {
        final part = store.addPart(ep, String.fromCharCode(65 + p));
        store.addCuts(
          ep,
          [for (var c = 0; c < cutsPerPart; c++) 'C${p * cutsPerPart + c + 1}'],
          partId: part,
          lengthMs: 3000,
        );
        for (final s in stages) {
          final ids = store.addTasksForPart(part, s);
          final offset = (w * 7 + e * 3 + p) % 60 - 20;
          db
            ..execute(
              'INSERT INTO part_stage_dues (part_id, stage_id, due_at) '
              'VALUES (?, ?, ?);',
              [part, s, now.add(Duration(days: offset)).millisecondsSinceEpoch],
            )
            ..execute(
              'INSERT INTO plan_spans (part_id, stage_id, start_at, '
              'end_at) VALUES (?, ?, ?, ?);',
              [
                part,
                s,
                now.add(Duration(days: offset - 10)).millisecondsSinceEpoch,
                now.add(Duration(days: offset - 1)).millisecondsSinceEpoch,
              ],
            );
          for (final id in ids) {
            final status = switch (n++ % 6) {
              0 || 1 || 2 => TaskStatus.submitted,
              3 => TaskStatus.inProgress,
              4 => TaskStatus.retake,
              _ => TaskStatus.received,
            };
            if (status != TaskStatus.received) store.setStatus(id, status);
            if (n % 4 == 0) {
              // Straight in: the timer refuses overlaps, and this is data.
              final at = now.subtract(Duration(minutes: 30 * (n ~/ 4) + 60));
              db.execute(
                'INSERT INTO work_intervals (started_at, stopped_at, task_id) '
                'VALUES (?, ?, ?);',
                [
                  at.millisecondsSinceEpoch,
                  at.add(const Duration(minutes: 25)).millisecondsSinceEpoch,
                  id,
                ],
              );
            }
          }
        }
      }
      store.addEvent(
        episodeId: ep,
        date: now.add(Duration(days: e)),
        title: '아후레코',
      );
    }
  }
  store.addRestDays(DateTime(2026, 12, 29), end: DateTime(2027, 1, 3));
  db.execute('COMMIT');
}

/// A v27 document on disk with [n] tasks (a rate each, a paid retake on
/// one in ten) and their timer time, then v28 over it: milliseconds.
double _v28(int n) {
  final dir = Directory.systemTemp.createTempSync('v28_bench');
  try {
    final db = sqlite3.open('${dir.path}/doc.sqlite')
      ..execute('PRAGMA journal_mode = WAL;')
      ..execute('PRAGMA foreign_keys = ON;');
    migrate(db, steps: migrations.where((m) => m.version <= 27).toList());
    db
      ..execute('BEGIN;')
      ..execute("INSERT INTO works (id, title, created_at) VALUES (1, 'W', 0);")
      ..execute(
        'INSERT INTO work_stages (id, work_id, name, position) '
        "VALUES (1, 1, 'LO', 0);",
      )
      ..execute(
        'INSERT INTO episodes (id, work_id, number, sort_key) '
        "VALUES (1, 1, '1', '1');",
      );
    final cut = db.prepare(
      'INSERT INTO cuts (id, episode_id, number, sort_key) VALUES (?, 1, ?, ?);',
    );
    final task = db.prepare(
      'INSERT INTO tasks (id, stage_id, cut_id, status, rate_unit, '
      "rate_amount) VALUES (?, 1, ?, 'received', 'fixed', 3000);",
    );
    final retake = db.prepare(
      'INSERT INTO retakes (task_id, take, paid, amount) VALUES (?, 2, 1, 500);',
    );
    final interval = db.prepare(
      'INSERT INTO work_intervals (started_at, stopped_at, task_id) '
      'VALUES (0, 60000, ?);',
    );
    for (var i = 1; i <= n; i++) {
      cut.execute([i, '$i', '$i'.padLeft(10, '0')]);
      task.execute([i, i]);
      if (i % 10 == 0) retake.execute([i]);
      interval.execute([i]);
    }
    db.execute('COMMIT;');
    final sw = Stopwatch()..start();
    migrate(db);
    final ms = sw.elapsedMicroseconds / 1000;
    expect(db.select('SELECT COUNT(*) AS n FROM tasks;').single['n'], n);
    db.close();
    return ms;
  } finally {
    dir.deleteSync(recursive: true);
  }
}
