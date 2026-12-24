import 'dart:io';

import 'package:anisched/src/models/document.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/document_codec.dart';
import 'package:anisched/src/services/schema.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'support/store_reads.dart';

/// Opening a document an older app wrote (유저 2026-11-28 bug: a v18 file
/// from the tablet would not open in the v20 app), and what a file that
/// is not a document says about itself.
void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('anisched-upgrade'));
  tearDown(() => dir.deleteSync(recursive: true));

  int ms(int day, [int hour = 10]) =>
      DateTime(2026, 11, day, hour).millisecondsSinceEpoch;

  /// A v18 document with what a user would have made: shared cuts, a cut
  /// handed off, archived ones, retakes, deadline revisions, holds, plans,
  /// timer stretches, rates, events of an episode, global and days off,
  /// lane pins and order — and numbers typed with a C under a # style,
  /// one of them clashing with a live value.
  String v18Document() {
    final path = '${dir.path}/tablet.anisched';
    final db = sqlite3.open(path);
    migrate(db, steps: migrations.where((m) => m.version <= 18).toList());
    db.execute('PRAGMA application_id = $documentApplicationId');
    for (final sql in [
      "INSERT INTO settings (key, value) VALUES ('cut_style', "
          '\'{"prefix":"#","digits":3}\'), (\'timer_target\', \'3\')',
      "INSERT INTO clients VALUES (1, '회사', 25, NULL, 4278255360)",
      "INSERT INTO works VALUES (1, 1, '작품', 'JPY', 0, NULL, 'up', 'fixed')",
      "INSERT INTO work_stages VALUES (1, 1, 'LO', 0, NULL), "
          "(2, 1, '원화', 1, NULL)",
      "INSERT INTO episodes VALUES (1, 1, '1', '', NULL, NULL), "
          "(2, 1, '#02', '', NULL, NULL)",
      "INSERT INTO parts VALUES (1, 1, 'A', 'a', 6, NULL, NULL)",
      '''
INSERT INTO cuts (id, episode_id, number, sort_key, length_ms, part_id,
                  shared_with, archived_at) VALUES
  (1, 1, '12', '', 3000, 1, NULL, NULL),
  (2, 1, 'C012', '', 3000, 1, NULL, NULL),
  (3, 1, 'C013', '', 3000, 1, NULL, 5),
  (4, 1, '13', '', 3000, 1, NULL, NULL),
  (5, 1, ' c14 ', '', 3000, 1, NULL, NULL),
  (6, 1, '15', '', 3000, 1, 5, NULL)''',
      "INSERT INTO storyboards VALUES (1, 1, '콘티', NULL)",
      "INSERT INTO episode_rates VALUES (1, 1, 'fixed', 3000)",
      '''
INSERT INTO tasks (id, stage_id, cut_id, storyboard_id, status, received_at,
                   submitted_at, done_at, archived_at, handed_off_at,
                   wait_state)
VALUES
  (1, 1, 1, NULL, 'submitted', ${ms(1)}, ${ms(5)}, ${ms(5)}, NULL, NULL, NULL),
  (2, 1, 2, NULL, 'received', ${ms(1)}, NULL, NULL, NULL, NULL, 1),
  (3, 1, 4, NULL, 'retake', ${ms(1)}, ${ms(6)}, ${ms(6)}, NULL, NULL, NULL),
  (4, 1, 5, NULL, 'done', ${ms(1)}, NULL, ${ms(7)}, NULL, NULL, NULL),
  (5, 1, 6, NULL, 'done', ${ms(1)}, NULL, ${ms(7)}, NULL, NULL, NULL),
  (6, 2, 1, NULL, 'received', ${ms(1)}, NULL, NULL, NULL, ${ms(8)}, NULL),
  (7, 1, 3, NULL, 'received', ${ms(1)}, NULL, NULL, ${ms(9)}, NULL, NULL),
  (8, 1, NULL, 1, 'in_progress', ${ms(1)}, NULL, NULL, NULL, NULL, NULL)''',
      'INSERT INTO retakes (task_id, take, received_at, paid, amount) '
          'VALUES (3, 2, ${ms(7)}, 1, 1500)',
      'INSERT INTO work_intervals (started_at, stopped_at, task_id) VALUES '
          '(${ms(2)}, ${ms(2, 12)}, 1), (${ms(3)}, ${ms(3, 11)}, 8)',
      'INSERT INTO part_stage_dues VALUES (1, 1, ${ms(30)})',
      'INSERT INTO part_stage_plans VALUES (1, 1, ${ms(20)}, ${ms(28)})',
      'INSERT INTO part_stage_kickoffs VALUES (1, 1, ${ms(1)})',
      "INSERT INTO part_stage_waits VALUES (1, 2, 'BG', NULL, ${ms(4)})",
      'INSERT INTO due_revisions (part_id, stage_id, task_id, revision, '
          'due_at, created_at) VALUES (1, 1, NULL, 1, ${ms(25)}, ${ms(1)}), '
          '(1, 1, NULL, 2, ${ms(30)}, ${ms(10)}), '
          '(NULL, NULL, 3, 1, ${ms(26)}, ${ms(1)})',
      '''
INSERT INTO events (episode_id, day, time_min, title, note, rest) VALUES
  (1, '2026-12-01', NULL, '아후레코', NULL, 0),
  (NULL, '2026-12-05', 600, '회의', '메모', 0),
  (NULL, '2026-12-29', NULL, '', NULL, 1)''',
      "INSERT INTO lane_pins VALUES ('part:1:1', 1)",
      "INSERT INTO group_order VALUES ('part:1:1', 0)",
    ]) {
      db.execute(sql);
    }
    db.close();
    return path;
  }

  test('a v18 document full of a user\'s work opens in this version', () {
    final doc = v18Document();
    final writer = openAppDatabase('${dir.path}/working.db');
    addTearDown(writer.close);
    final store = CatalogueStore(writer, clock: () => DateTime(2026, 11, 28));
    store.createWork('지금 있던 것');
    final history = UndoHistory.attach(writer);
    addTearDown(history.detach);

    prepareImportSync(doc);
    importDocumentInto(writer, doc);

    expect(writer.userVersion, latestSchemaVersion);
    expect(writer.select('PRAGMA foreign_key_check;'), isEmpty);
    expect(store.works().single.title, '작품');
    // Numbers became values; the clash kept both names and was recorded.
    expect(
      writer
          .select('SELECT number FROM cuts ORDER BY id')
          .map((r) => r['number']),
      ['12', 'C012', 'C013', '13', '14', '15'],
    );
    expect(store.settings.numberClashes.map((c) => c.number), ['C012']);
    expect(store.episodes(1).map((e) => e.number), ['#01', '#02']);
    // The chain through v22 and v23: done is submitted at its done time;
    // the part's plan is one span, on its pinned lane.
    expect(
      writer
          .select('SELECT status, submitted_at FROM tasks WHERE id IN (4, 5)')
          .map((r) => (r['status'], r['submitted_at'])),
      [('submitted', ms(7)), ('submitted', ms(7))],
    );
    expect(
      writer
          .select(
            'SELECT part_id, stage_id, start_at, end_at, lane '
            'FROM plan_spans',
          )
          .map((r) => r.values),
      [
        [1, 1, ms(20), ms(28), 1],
      ],
    );
    // Everything reads.
    expect(store.partGroups(includeHandedOff: true), isNotEmpty);
    expect(store.today().entries, isNotEmpty);
    store
      ..signals()
      ..calendarLayout()
      ..stats(from: DateTime(2026, 11), to: DateTime(2026, 12))
      ..statsTree(from: DateTime(2026, 11), to: DateTime(2026, 12));
    final events = store.events(from: DateTime(2026, 12), to: DateTime(2027));
    expect(events[1]!.single.title, '아후레코');
    expect(events[null]!.map((e) => e.rest), [false, true]);
    expect(store.cardEvents(from: DateTime(2026), to: DateTime(2027)), isEmpty);
    expect(store.timerTarget(), 3);
    // Not a step to undo back from.
    expect(history.canUndo, isFalse);
  });

  // Every version there has been, from the first with a catalogue: a row
  // in every table it had, each column filled, opened here.
  group('a document of any past version opens with what it held', () {
    /// Puts row 1 in [table]: every column a value of its type, a column
    /// that points at another table at that one's row 1.
    void fill(Database db, String table) {
      final fks = {
        for (final r in db.select(
          'SELECT "from" FROM pragma_foreign_key_list(?);',
          [table],
        ))
          r['from'],
      };
      final cols = db.select(
        'SELECT name, type, dflt_value FROM pragma_table_info(?);',
        [table],
      );
      final sql =
          db.select('SELECT sql FROM sqlite_master WHERE name = ?;', [
                table,
              ]).single['sql']
              as String;
      Object? value(Row c) {
        final name = c['name'] as String;
        // One of the words the table takes there, where it names them.
        final words = RegExp('\\b$name IN \\(\\s*\'([^\']+)\'').firstMatch(sql);
        if (words != null) return words[1];
        if (name == 'id' || fks.contains(name)) return 1;
        if (name == 'take') return 2;
        if (name == 'paid') return 1;
        if (name.contains('archived')) return null;
        if (name.contains('handed_off')) return null;
        final (type, dflt) = (c['type'], c['dflt_value']);
        if (dflt is String && dflt != 'NULL') {
          return dflt.startsWith("'")
              ? dflt.substring(1, dflt.length - 1)
              : num.tryParse(dflt);
        }
        if (name.endsWith('_at') || name.endsWith('_until')) return ms(3);
        if (name.endsWith('date') || name == 'day') return '2026-11-03';
        return type == 'TEXT' ? 'x' : 1;
      }

      // A cut's task, not an item's; a plan of the part's, not a cut's.
      final skip = switch (table) {
        'tasks' => {'item_id', 'storyboard_id', 'shared_with'},
        'cuts' => {'shared_with'},
        'plan_spans' || 'due_revisions' => {'task_id', 'episode_id'},
        'events' => {'part_id', 'stage_id'},
        _ => const <String>{},
      };
      final used = [
        for (final c in cols)
          if (!skip.contains(c['name'])) c,
      ];
      db.execute(
        'INSERT INTO "$table" (${used.map((c) => '"${c['name']}"').join(', ')}) '
        'VALUES (${List.filled(used.length, '?').join(', ')});',
        [for (final c in used) value(c)],
      );
    }

    for (var v = 2; v < latestSchemaVersion; v++) {
      test('v$v', () {
        final path = '${dir.path}/v$v.anisched';
        final old = sqlite3.open(path);
        migrate(old, steps: migrations.take(v).toList());
        old.execute('PRAGMA application_id = $documentApplicationId;');
        old.execute('PRAGMA foreign_keys = OFF;');
        final empty = [
          for (final r in old.select(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            "AND name NOT LIKE 'sqlite_%' AND name <> 'settings';",
          ))
            if (old.select('SELECT 1 FROM "${r['name']}" LIMIT 1;').isEmpty)
              r['name'] as String,
        ];
        expect(empty, containsAll(['works', 'cuts', 'tasks']));
        for (final table in empty) {
          fill(old, table);
        }
        expect(old.select('PRAGMA foreign_key_check;'), isEmpty);
        old.close();

        final writer = openAppDatabase('${dir.path}/working.db');
        addTearDown(writer.close);
        prepareImportSync(path);
        importDocumentInto(writer, path);
        expect(writer.userVersion, latestSchemaVersion);
        expect(writer.select('PRAGMA foreign_key_check;'), isEmpty);
        expect(writer.select('PRAGMA integrity_check;').single.values, ['ok']);

        final now = DateTime(2026, 11, 28);
        final store = CatalogueStore(writer, clock: () => now);
        expect(store.works().single.title, 'x');
        final rows = store.taskRows(includeDone: true);
        expect(rows.map((t) => t.cutId), contains(1));
        store
          ..dashboard()
          ..stats(from: DateTime(2026, 11), to: DateTime(2026, 12))
          ..workTime(from: DateTime(2026, 11), to: DateTime(2026, 12));
        // And is saved and read again as it is.
        final out = '${dir.path}/out.anisched';
        exportDocumentSync('${dir.path}/working.db', out);
        prepareImportSync(out);
        importDocumentInto(writer, out);
        expect(
          store.taskRows(includeDone: true).map((t) => t.id),
          rows.map((t) => t.id),
        );
        expect(store.board(includeDone: true).groups, isNotEmpty);
      });
    }
  });

  group('a file that is not a document says what it is', () {
    NotADocumentException refusal(String path) {
      try {
        prepareImportSync(path);
      } on NotADocumentException catch (e) {
        return e;
      }
      fail('accepted $path');
    }

    test('empty (a cloud file not downloaded yet)', () {
      final path = '${dir.path}/empty.anisched';
      File(path).writeAsBytesSync(const []);
      final e = refusal(path);
      expect((e.kind, e.size), (NotADocumentKind.empty, 0));
    });

    test('cut short, or not SQLite at all', () {
      final whole = File(v18Document()).readAsBytesSync();
      final cut = '${dir.path}/cut.anisched';
      File(cut).writeAsBytesSync(whole.sublist(0, 10));
      final e = refusal(cut);
      expect(
        (e.kind, e.size, e.head!.length),
        (NotADocumentKind.notSqlite, 10, 10),
      );
      final text = '${dir.path}/note.anisched';
      File(text).writeAsStringSync('hello, this is not a database at all');
      expect(refusal(text).kind, NotADocumentKind.notSqlite);
      expect(refusal(text).toString(), contains('head=68656c6c6f'));
    });

    test('another app\'s database, a blank one, a damaged one', () {
      final other = '${dir.path}/other.db';
      sqlite3.open(other)
        ..execute('CREATE TABLE notes (id INTEGER PRIMARY KEY, body TEXT)')
        ..close();
      final e = refusal(other);
      expect((e.kind, e.applicationId), (NotADocumentKind.foreignApp, 0));

      final blank = '${dir.path}/blank.db';
      sqlite3.open(blank)
        ..execute('PRAGMA user_version = 0')
        ..execute('CREATE TABLE t (x)')
        ..execute('DROP TABLE t')
        ..close();
      expect(refusal(blank).kind, NotADocumentKind.empty);

      final bytes = File(v18Document()).readAsBytesSync();
      for (var i = 4096; i < bytes.length; i++) {
        bytes[i] = 0x5a;
      }
      final broken = '${dir.path}/broken.anisched';
      File(broken).writeAsBytesSync(bytes);
      expect(refusal(broken).kind, NotADocumentKind.damaged);
    });
  });
}
