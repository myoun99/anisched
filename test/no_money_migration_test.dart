import 'dart:io';

import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/schema.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

/// v28 (유저 2026-12-01): pay leaves the document — rates, paid retakes'
/// amounts, currency, rounding, closing days — and everything else stays.
void main() {
  /// A document as v27 left it, with money everywhere and the rows that
  /// must outlive it.
  Database v27() {
    final db = sqlite3.openInMemory()..execute('PRAGMA foreign_keys = ON;');
    migrate(db, steps: migrations.where((m) => m.version <= 27).toList());
    db.execute('''
INSERT INTO clients (id, name, closing_day) VALUES (1, '회사', 20);
INSERT INTO works (id, client_id, title, currency, seconds_rounding,
                   default_rate_unit, created_at, color)
  VALUES (1, 1, 'W', 'KRW', 'up', 'per_second', 0, 4278190335);
INSERT INTO work_stages (id, work_id, name, position) VALUES (1, 1, 'LO', 0);
INSERT INTO episodes (id, work_id, number, sort_key) VALUES (1, 1, '1', '1');
INSERT INTO parts (id, episode_id, label, sort_key) VALUES (1, 1, 'A', 'a');
INSERT INTO cuts (id, episode_id, part_id, number, sort_key, length_ms)
  VALUES (1, 1, 1, '1', '1', 2500), (2, 1, 1, '2', '2', NULL);
INSERT INTO episode_rates (episode_id, stage_id, unit, amount)
  VALUES (1, 1, 'fixed', 3000);
INSERT INTO tasks (id, stage_id, cut_id, status, received_at, submitted_at,
                   rate_unit, rate_amount, note, kickoff_at, wait_state)
  VALUES (1, 1, 1, 'retake', 10, 20, 'fixed', 5000, '메모', 5, 1),
         (2, 1, 2, 'received', 11, NULL, NULL, NULL, NULL, NULL, NULL);
INSERT INTO retakes (task_id, take, received_at, due_at, paid, amount, note)
  VALUES (1, 2, 30, 40, 1, 1000, '다시');
INSERT INTO work_intervals (started_at, stopped_at, task_id)
  VALUES (100, 3700, 1);
INSERT INTO due_revisions (task_id, revision, due_at, created_at)
  VALUES (1, 1, 50, 0);
INSERT INTO plan_spans (task_id, start_at, end_at) VALUES (1, 60, 70);
INSERT INTO settings (key, value) VALUES ('seconds_rounding', 'exact'),
  ('day_start_minutes', '300');
''');
    return db;
  }

  List<String> columns(Database db, String table) => [
    for (final r in db.select('PRAGMA table_info("$table");'))
      r['name'] as String,
  ];

  bool exists(Database db, String table) => db.select(
    "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?;",
    [table],
  ).isNotEmpty;

  test('the money goes; tasks, retakes, lengths and time stay', () {
    final db = v27();
    addTearDown(db.close);
    migrate(db);
    expect(db.userVersion, latestSchemaVersion);
    expect(exists(db, 'episode_rates'), isFalse);
    expect(
      columns(db, 'tasks'),
      isNot(anyOf(contains('rate_unit'), contains('rate_amount'))),
    );
    expect(
      columns(db, 'retakes'),
      isNot(anyOf(contains('paid'), contains('amount'))),
    );
    expect(
      columns(db, 'works'),
      isNot(
        anyOf(
          contains('currency'),
          contains('seconds_rounding'),
          contains('default_rate_unit'),
        ),
      ),
    );
    expect(columns(db, 'clients'), isNot(contains('closing_day')));
    expect(
      db.select('SELECT key FROM settings ORDER BY key;').map((r) => r['key']),
      ['day_start_minutes'],
    );

    // What stays, as it was.
    final task = db.select('SELECT * FROM tasks WHERE id = 1;').single;
    expect(
      (
        task['status'],
        task['submitted_at'],
        task['note'],
        task['kickoff_at'],
        task['wait_state'],
      ),
      ('retake', 20, '메모', 5, 1),
    );
    expect(db.select('SELECT COUNT(*) AS n FROM tasks;').single['n'], 2);
    final retake = db.select('SELECT * FROM retakes;').single;
    expect(
      (retake['task_id'], retake['take'], retake['due_at'], retake['note']),
      (1, 2, 40, '다시'),
    );
    expect(
      db
          .select('SELECT length_ms FROM cuts ORDER BY id;')
          .map((r) => r.columnAt(0)),
      [2500, null],
    );
    expect(
      db
          .select(
            'SELECT task_id, stopped_at - started_at AS ms '
            'FROM work_intervals;',
          )
          .single
          .values,
      [1, 3600],
    );
    expect(
      db.select('SELECT task_id FROM due_revisions;').single.columnAt(0),
      1,
    );
    expect(db.select('SELECT task_id FROM plan_spans;').single.columnAt(0), 1);
    final work = db.select('SELECT title, color FROM works;').single;
    expect((work['title'], work['color']), ('W', 4278190335));

    // The indexes and views are back, and the store reads the document.
    final indexes = {
      for (final r in db.select(
        "SELECT name FROM sqlite_master WHERE type = 'index' "
        "AND tbl_name = 'tasks' AND sql IS NOT NULL;",
      ))
        r['name'],
    };
    expect(indexes, containsAll(['tasks_cut', 'tasks_live_cut']));
    expect(db.select('SELECT COUNT(*) AS n FROM live_tasks;').single['n'], 2);
    final store = CatalogueStore(db, clock: () => DateTime(2026, 12, 1));
    final g = store.partGroups(includeDone: true).single;
    expect((g.total, g.tasks.first.take, g.tasks.first.lengthMs), (2, 2, 2500));
    expect(store.workDay(day: DateTime(1970)).stretches, isNotNull);

    // Foreign keys are on again, and every row still has what it points at.
    expect(db.select('PRAGMA foreign_keys;').single.columnAt(0), 1);
    expect(db.select('PRAGMA foreign_key_check;'), isEmpty);
    expect(db.select('PRAGMA integrity_check;').single.columnAt(0), 'ok');
  });

  test('a failure halfway leaves the document as it was', () {
    final db = v27();
    addTearDown(db.close);
    String dump() => [
      for (final r in db.select(
        'SELECT name, sql FROM sqlite_master WHERE sql IS NOT NULL '
        'ORDER BY name;',
      ))
        '${r['name']}: ${r['sql']}\n'
            '${r['sql'].toString().startsWith('CREATE TABLE') ? db.select('SELECT * FROM "${r['name']}" ORDER BY rowid;').map((x) => x.values).toList() : ''}',
    ].join('\n');
    final before = dump();
    final real = migrations.singleWhere((m) => m.version == 28);
    expect(real.rebuildsTables, isTrue);
    final failing = Migration(28, (db) {
      real.apply(db);
      throw StateError('the disk is full');
    }, rebuildsTables: true);
    expect(
      () => migrate(
        db,
        steps: [...migrations.where((m) => m.version <= 27), failing],
      ),
      throwsStateError,
    );
    expect(db.userVersion, 27);
    expect(dump(), before);
    expect(db.select('PRAGMA foreign_keys;').single.columnAt(0), 1);
    // And it goes through on the next try.
    migrate(db);
    expect(db.userVersion, latestSchemaVersion);
  });

  test('a step that would leave a row pointing at nothing is refused', () {
    final db = v27();
    addTearDown(db.close);
    final broken = Migration(28, (db) {
      db.execute('DELETE FROM tasks WHERE id = 1;'); // its retake, time …
    }, rebuildsTables: true);
    expect(
      () => migrate(
        db,
        steps: [...migrations.where((m) => m.version <= 27), broken],
      ),
      throwsStateError,
    );
    expect(db.userVersion, 27);
    expect(db.select('SELECT COUNT(*) AS n FROM tasks;').single['n'], 2);
  });

  test('a document file is migrated in place, safely', () {
    final dir = Directory.systemTemp.createTempSync('v28');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/doc.sqlite';
    final mem = v27();
    mem.execute("VACUUM INTO '$path';");
    mem.close();
    final db = sqlite3.open(path)..execute('PRAGMA foreign_keys = ON;');
    migrate(db);
    db.close();
    final again = sqlite3.open(path);
    addTearDown(again.close);
    expect(again.userVersion, latestSchemaVersion);
    expect(again.select('SELECT COUNT(*) AS n FROM tasks;').single['n'], 2);
    expect(again.select('PRAGMA integrity_check;').single.columnAt(0), 'ok');
  });
}
