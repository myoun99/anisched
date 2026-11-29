import 'dart:io';

import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/schema.dart';
import 'package:anisched/src/services/settings_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('a fresh database migrates to the latest version', () {
    final db = openAppDatabase(':memory:');
    addTearDown(db.close);
    expect(db.userVersion, latestSchemaVersion);
    expect(
      db.select("SELECT name FROM sqlite_master WHERE name = 'work_intervals'"),
      hasLength(1),
    );
  });

  test('migrating twice is a no-op', () {
    final db = openAppDatabase(':memory:');
    addTearDown(db.close);
    migrate(db);
    expect(db.userVersion, latestSchemaVersion);
  });

  test('only pending steps run, in order', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    final ran = <int>[];
    Migration step(int v) => Migration(v, (_) => ran.add(v));
    migrate(db, steps: [step(1)]);
    migrate(db, steps: [step(1), step(2), step(3)]);
    expect(ran, [1, 2, 3]);
    expect(db.userVersion, 3);
  });

  test('a failing step rolls back and keeps the last good version', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    final steps = [
      Migration(1, (db) => db.execute('CREATE TABLE a (x);')),
      Migration(2, (db) {
        db.execute('CREATE TABLE b (x);');
        throw StateError('boom');
      }),
    ];
    expect(() => migrate(db, steps: steps), throwsStateError);
    expect(db.userVersion, 1);
    expect(
      db.select("SELECT name FROM sqlite_master WHERE name = 'b'"),
      isEmpty,
    );
  });

  test('a file from a newer build is refused', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    db.userVersion = latestSchemaVersion + 1;
    expect(() => migrate(db), throwsA(isA<SchemaTooNewException>()));
  });

  test('gaps in migration versions are rejected', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    expect(
      () => migrate(db, steps: [Migration(1, (_) {}), Migration(3, (_) {})]),
      throwsStateError,
    );
  });

  test('a file on disk reopens at the latest version', () {
    final dir = Directory.systemTemp.createTempSync('anisched');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/app.db';
    openAppDatabase(path).close();
    final db = openAppDatabase(path);
    addTearDown(db.close);
    expect(db.userVersion, latestSchemaVersion);
  });

  test('a v1 file upgrades to the latest and keeps its timer rows', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    migrate(db, steps: migrations.sublist(0, 1));
    db.execute('INSERT INTO work_intervals (started_at) VALUES (42);');
    migrate(db);
    expect(db.userVersion, latestSchemaVersion);
    expect(db.select('SELECT started_at FROM work_intervals'), hasLength(1));
    expect(
      db.select("SELECT name FROM sqlite_master WHERE name = 'tasks'"),
      hasLength(1),
    );
  });

  test('the app database opens with foreign keys on', () {
    final db = openAppDatabase(':memory:');
    addTearDown(db.close);
    expect(db.select('PRAGMA foreign_keys;').first.values.first, 1);
  });

  test('v14: old submitted and old done (checked OK) are both submitted', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    migrate(db, steps: migrations.where((m) => m.version <= 13).toList());
    db
      ..execute(
        "INSERT INTO works (title, currency, created_at) VALUES ('W', 'JPY', 0)",
      )
      ..execute(
        "INSERT INTO work_stages (work_id, name, position) VALUES (1, 'LO', 0)",
      )
      ..execute(
        "INSERT INTO episodes (work_id, number, sort_key) VALUES (1, '#1', '1')",
      )
      ..execute(
        "INSERT INTO cuts (episode_id, number, sort_key) VALUES (1, 'C1', 'c1'), (1, 'C2', 'c2'), (1, 'C3', 'c3')",
      )
      ..execute('''
INSERT INTO tasks (stage_id, cut_id, status, submitted_at, done_at)
        VALUES (1, 1, 'submitted', 100, NULL), (1, 2, 'done', 100, 200),
               (1, 3, 'in_progress', NULL, NULL)''');
    migrate(db);
    expect(
      db
          .select('SELECT status, submitted_at, done_at FROM tasks ORDER BY id')
          .map((r) => (r['status'], r['submitted_at'], r['done_at'])),
      [
        ('submitted', 100, 100),
        ('submitted', 100, 100),
        ('in_progress', null, null),
      ],
    );
    final preset = db
        .select(
          'SELECT i.name FROM stage_preset_items i JOIN stage_presets p '
          "ON p.id = i.preset_id WHERE p.name = '기본' ORDER BY i.position",
        )
        .map((r) => r['name']);
    expect(preset, [
      '콘티', '콘티/감독', 'LO', 'LO/연출', 'LO/작감', 'LO/총작감', //
      '원화', '원화/연출', '원화/작감', '원화/총작감', //
      '동화', '동화/동검', '시아게', '시아게/셀검', '리테이크', '캐릭터디자인',
    ]);
  });

  test('v15: the format works use most becomes the document cut style', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    migrate(db, steps: migrations.where((m) => m.version <= 14).toList());
    db.execute(
      'INSERT INTO works (title, currency, created_at, cut_prefix, cut_digits) '
      "VALUES ('A', 'JPY', 0, '', 4), ('B', 'JPY', 0, '', 4), "
      "('C', 'JPY', 0, 'C', 3)",
    );
    migrate(db);
    expect(
      db
          .select("SELECT value FROM settings WHERE key = 'cut_style'")
          .single['value'],
      '{"prefix":"","digits":4}',
    );
    expect(
      db.select('PRAGMA table_info(works)').map((r) => r['name']),
      isNot(contains('cut_prefix')),
    );
  });

  test('v16: numbers become values; clashes and names stay as typed', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    migrate(db, steps: migrations.where((m) => m.version <= 15).toList());
    db
      ..execute(
        "INSERT INTO works (title, currency, created_at) VALUES ('W', 'JPY', 0)",
      )
      ..execute(
        'INSERT INTO episodes (work_id, number, sort_key) '
        "VALUES (1, '#07', ''), (1, 'SP', '')",
      )
      ..execute('''
INSERT INTO cuts (episode_id, number, sort_key, archived_at) VALUES
  (1, 'C012A', '', NULL), (1, 'BANK1', '', NULL),
  (1, 'C1', '', NULL), (1, 'C001', '', NULL),
  (1, 'C5', '', NULL), (1, 'C005', '', 9)''');
    migrate(db);
    expect(
      db
          .select('SELECT number FROM episodes ORDER BY id')
          .map((r) => r['number']),
      ['7', 'SP'],
    );
    expect(
      db.select('SELECT number FROM cuts ORDER BY id').map((r) => r['number']),
      ['12A', 'BANK1', 'C1', 'C001', '5', 'C005'],
    );
    expect(
      db
          .select(
            'SELECT s.stage_name FROM role_stages s JOIN roles r '
            "ON r.id = s.role_id WHERE r.name = '감독' ORDER BY s.position",
          )
          .map((r) => r['stage_name']),
      ['콘티/감독', 'LO/감독', '원화/감독'],
    );
  });

  test('v18: every day of a days-off range becomes a global rest event', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    migrate(db, steps: migrations.where((m) => m.version <= 17).toList());
    db.execute(
      'INSERT INTO days_off (start_date, end_date, note) VALUES '
      "('2026-12-30', '2027-01-01', '여행'), ('2026-12-24', '2026-12-24', NULL)",
    );
    migrate(db);
    expect(
      db
          .select(
            'SELECT day, title, episode_id, rest FROM events ORDER BY day',
          )
          .map((r) => (r['day'], r['title'], r['episode_id'], r['rest'])),
      [
        ('2026-12-24', '', null, 1),
        ('2026-12-30', '여행', null, 1),
        ('2026-12-31', '여행', null, 1),
        ('2027-01-01', '여행', null, 1),
      ],
    );
    expect(
      db.select("SELECT name FROM sqlite_master WHERE name = 'days_off'"),
      isEmpty,
    );
  });

  test('v20: numbers typed with another prefix become values; clashes '
      'keep their names and are recorded', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    migrate(db, steps: migrations.where((m) => m.version <= 19).toList());
    db
      ..execute(
        "INSERT INTO settings (key, value) VALUES ('cut_style', "
        '\'{"prefix":"#","digits":3}\');',
      )
      ..execute(
        "INSERT INTO works (title, currency, created_at) VALUES ('W', 'JPY', 0)",
      )
      ..execute(
        "INSERT INTO episodes (work_id, number, sort_key) VALUES (1, '1', '')",
      )
      ..execute('''
INSERT INTO cuts (episode_id, number, sort_key) VALUES
  (1, 'C012', ''), (1, ' c 13a', ''), (1, 'C014', ''), (1, '14', ''),
  (1, 'BANK1', '')''');
    migrate(db);
    expect(
      db.select('SELECT number FROM cuts ORDER BY id').map((r) => r['number']),
      ['12', '13A', 'C014', '14', 'BANK1'],
    );
    final settings = SettingsStore(db);
    expect(settings.numberClashes, [
      (kind: 'cut', id: 3, number: 'C014', value: '14'),
    ]);
  });

  test('v19: existing events stay episode or global events', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    migrate(db, steps: migrations.where((m) => m.version <= 18).toList());
    db.execute(
      'INSERT INTO events (episode_id, day, title, rest) '
      "VALUES (NULL, '2026-12-24', '휴가', 1);",
    );
    migrate(db);
    expect(
      db
          .select('SELECT episode_id, part_id, stage_id, title FROM events')
          .map((r) => r.values),
      [
        [null, null, null, '휴가'],
      ],
    );
  });

  test('v15: works on the default format write no setting', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    migrate(db, steps: migrations.where((m) => m.version <= 14).toList());
    db.execute(
      'INSERT INTO works (title, currency, created_at, cut_prefix, cut_digits) '
      "VALUES ('A', 'JPY', 0, '', 4), ('B', 'JPY', 0, 'C', 3)", // tie: newest
    );
    migrate(db);
    expect(
      db.select("SELECT * FROM settings WHERE key = 'cut_style'"),
      isEmpty,
    );
  });

  test('v14: old 「… 수정」 stage names become work/checker everywhere', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    migrate(db, steps: migrations.where((m) => m.version <= 13).toList());
    db
      ..execute(
        "INSERT INTO works (title, currency, created_at) VALUES ('W', 'JPY', 0)",
      )
      ..execute(
        'INSERT INTO work_stages (work_id, name, position) VALUES '
        "(1, 'LO 작감 수정', 0), (1, '콘티 체크', 1), (1, '내 공정', 2)",
      );
    final roleNames = db
        .select(
          "SELECT stage_name FROM role_stages WHERE stage_name LIKE '% 수정'",
        )
        .length;
    migrate(db);
    expect(
      db
          .select('SELECT name FROM work_stages ORDER BY position')
          .map((r) => r['name']),
      ['LO/작감', '콘티/감독', '내 공정'],
    );
    expect(roleNames, greaterThan(0)); // v13 roles used the old names
    expect(
      db.select(
        "SELECT stage_name FROM role_stages WHERE stage_name LIKE '% 수정'",
      ),
      isEmpty,
    );
    expect(
      db.select("SELECT name FROM stage_preset_items WHERE name LIKE '% 수정'"),
      isEmpty,
    );
  });

  // v22 (2026-11-28 유저: 완료와 제출 합침): a task left at 'done' is
  // submitted, handed in when it was done.
  test('v22: done tasks become submitted with their done time and deadline', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    migrate(db, steps: migrations.where((m) => m.version <= 21).toList());
    const due = 5000;
    for (final sql in [
      "INSERT INTO works (title, currency, created_at) VALUES ('W', 'JPY', 0)",
      "INSERT INTO work_stages (work_id, name, position) VALUES (1, 'LO', 0)",
      "INSERT INTO episodes (work_id, number, sort_key) VALUES (1, '1', '')",
      '''
INSERT INTO cuts (episode_id, number, sort_key) VALUES
  (1, '1', ''), (1, '2', ''), (1, '3', ''), (1, '4', '')''',
      '''
INSERT INTO tasks (id, stage_id, cut_id, status, received_at, due_at,
                   submitted_at, done_at) VALUES
  (1, 1, 1, 'done', 100, $due, NULL, 2000),
  (2, 1, 2, 'done', 300, $due, NULL, NULL),
  (3, 1, 3, 'submitted', 100, $due, 1500, 1500),
  (4, 1, 4, 'in_progress', 100, $due, NULL, 1800)''',
      'INSERT INTO work_intervals (started_at, stopped_at, task_id) VALUES '
          '(1900, NULL, 1)',
    ]) {
      db.execute(sql);
    }

    migrate(db);

    final rows = {
      for (final r in db.select(
        'SELECT id, status, submitted_at, submitted_due_at FROM tasks;',
      ))
        r['id'] as int: (
          r['status'] as String,
          r['submitted_at'] as int?,
          r['submitted_due_at'] as int?,
        ),
    };
    expect(rows, {
      1: ('submitted', 2000, due), // handed in when it was done
      2: ('submitted', 300, due), // no done time: when it came in
      3: ('submitted', 1500, null), // already handed in: untouched
      4: ('in_progress', null, null), // never was done: untouched
    });
    expect(db.select("SELECT 1 FROM tasks WHERE status = 'done'"), isEmpty);
    // A timer on it stops, as at any hand-in.
    expect(
      db.select('SELECT stopped_at FROM work_intervals').single['stopped_at'],
      isNotNull,
    );
  });

  test('v24: seeded roles and the 기본 preset take their keys; a role '
      'the user named stays unkeyed', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    migrate(db, steps: migrations.where((m) => m.version <= 23).toList());
    db
      ..execute("UPDATE roles SET name = '원화 담당' WHERE name = '원화';")
      ..execute("INSERT INTO roles (name, position) VALUES ('내 담당', 99);");
    migrate(db);
    final keys = {
      for (final r in db.select('SELECT name, seed_key FROM roles'))
        r['name'] as String: r['seed_key'] as String?,
    };
    expect(keys['원화 담당'], isNull);
    expect(keys['내 담당'], isNull);
    expect(keys['작감'], 'animation-director');
    expect(keys['러프원'], 'rough-key');
    expect(
      db.select('SELECT seed_key FROM stage_presets').single['seed_key'],
      'basic',
    );
  });
}
