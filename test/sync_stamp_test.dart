import 'dart:io';

import 'package:anisched/src/models/document.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/document_files.dart';
import 'package:anisched/src/services/document_rows.dart';
import 'package:anisched/src/services/document_session.dart';
import 'package:anisched/src/services/schema.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

/// v29 and the save's stamps (유저 2026-12-02, several devices on one
/// document): every row says when it last changed, the document lists the
/// devices that saved it, and this device's change log keeps what the
/// document does not have yet — and nothing more.
void main() {
  var now = DateTime(2026, 12, 2, 9);
  late Directory tmp;

  setUp(() {
    now = DateTime(2026, 12, 2, 9);
    tmp = Directory.systemTemp.createTempSync('sync_stamp');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  const ipad = (id: 'aa11', name: 'iPad', platform: 'ios');

  Future<void> turn(void Function() writes) async {
    writes();
    await Future<void>.value();
  }

  test('v29: every document table has changed_at; devices is there', () {
    final db = openAppDatabase(':memory:');
    addTearDown(db.close);
    for (final t in tableNames(db)) {
      expect(
        db
            .select('SELECT name FROM pragma_table_info(?);', [t])
            .map((r) => r['name']),
        contains(changedAtColumn),
        reason: '$t: a new table needs it too (a merge reads it)',
      );
    }
    expect(tableNames(db), contains('devices'));
  });

  test('v29 from v28: rows stay, unstamped', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    migrate(db, steps: migrations.where((m) => m.version <= 28).toList());
    db.execute("INSERT INTO clients (id, name) VALUES (1, '회사');");
    migrate(db);
    expect(db.userVersion, latestSchemaVersion);
    final row = db.select('SELECT name, changed_at FROM clients;').single;
    expect((row['name'], row['changed_at']), ('회사', null));
  });

  group('the change log and the stamps', () {
    late AppDatabase db;
    late CatalogueStore store;
    late UndoHistory log;

    setUp(() {
      db = openAppDatabase(':memory:');
      store = CatalogueStore(db, clock: () => now);
      log = UndoHistory.attach(db, clock: () => now, limit: 2)..syncing = true;
    });
    tearDown(() async {
      await log.detach();
      db.close();
    });

    int? changedAt(String table, int id) =>
        db.select('SELECT changed_at FROM "$table" WHERE id = ?;', [
              id,
            ]).single['changed_at']
            as int?;

    test('a save stamps the rows it changed, with their last change', () async {
      late int a;
      late int b;
      await turn(() => a = store.addClient('A'));
      await turn(() => b = store.addClient('B'));
      now = now.add(const Duration(minutes: 7));
      await turn(() => store.renameClient(a, 'A2'));
      final logged = log.unsynced().length;
      log.stamp(upTo: log.lastSeq, device: ipad, now: now);
      expect(changedAt('clients', a), now.millisecondsSinceEpoch);
      expect(
        changedAt('clients', b),
        DateTime(2026, 12, 2, 9).millisecondsSinceEpoch,
      );
      expect(log.unsynced(), hasLength(logged), reason: 'not a change');
      expect(log.canUndo, isTrue);
      // Undo after the stamps still puts the name back.
      expect(log.undo(), isTrue);
      expect(store.clients().firstWhere((c) => c.id == a).name, 'A');
    });

    test('the devices row: one per device, overwritten; long-gone ones '
        'leave', () async {
      db.execute(
        'INSERT INTO devices (id, name, platform, saved_at) VALUES '
        "('old', 'Phone', 'android', ?), ('recent', 'Mac', 'macos', ?);",
        [
          now.subtract(const Duration(days: 91)).millisecondsSinceEpoch,
          now.subtract(const Duration(days: 89)).millisecondsSinceEpoch,
        ],
      );
      await turn(() => store.addClient('A'));
      final edited = now.millisecondsSinceEpoch;
      now = now.add(const Duration(minutes: 1));
      log.stamp(upTo: log.lastSeq, device: ipad, now: now);
      log.markSynced(log.lastSeq);
      now = now.add(const Duration(minutes: 1));
      log.stamp(upTo: log.lastSeq, device: ipad, now: now);
      final rows = {
        for (final r in db.select('SELECT * FROM devices;'))
          r['id']: (r['name'], r['edited_at'], r['saved_at']),
      };
      expect(rows.keys.toSet(), {'aa11', 'recent'});
      expect(store.devices().map((d) => (d.name, d.editedAt, d.savedAt)), [
        (
          'iPad',
          DateTime.fromMillisecondsSinceEpoch(edited, isUtc: true),
          now.toUtc(),
        ),
        (
          'Mac',
          null,
          now.subtract(const Duration(days: 89, minutes: 2)).toUtc(),
        ),
      ], reason: 'the list the screens read, latest save first');
      expect(rows['aa11'], (
        'iPad',
        edited,
        now.millisecondsSinceEpoch,
      ), reason: 'no edit since: the last edit stays');
      expect(log.canUndo, isTrue);
      expect(log.unsynced(), isEmpty, reason: 'not a change either');
    });

    test('kept until the document has it, then only what undo needs', () async {
      for (final n in ['A', 'B', 'C', 'D']) {
        await turn(() => store.addClient(n));
      }
      // Undo keeps two steps, the document needs all four.
      expect(log.unsynced(), hasLength(4));
      log.markSynced(log.lastSeq);
      expect(log.unsynced(), isEmpty);
      final kept = db.select('SELECT COUNT(*) FROM local_changes;');
      expect(kept.single.columnAt(0), 2, reason: 'the two undo steps');
      expect(log.undo(), isTrue);
      expect(log.unsynced(), hasLength(1), reason: 'an undo is a change');
    });

    test('a restart keeps what the document lacks', () async {
      await turn(() => store.addClient('A'));
      await log.detach();
      log = UndoHistory.attach(db, clock: () => now)..syncing = true;
      expect(log.canUndo, isFalse);
      expect(log.unsynced(), hasLength(1));
      await turn(() => store.addClient('B'));
      expect(log.unsynced(), hasLength(2));
    });

    test('with no document to bring them to, only undo\'s', () async {
      log.syncing = false;
      for (final n in ['A', 'B', 'C']) {
        await turn(() => store.addClient(n));
      }
      expect(
        db.select('SELECT COUNT(*) FROM local_changes;').single.columnAt(0),
        2,
      );
    });
  });

  test('a save: stamps and this device in the document, the log emptied, '
      'still saved', () async {
    final working = '${tmp.path}/anisched.db';
    final db = openAppDatabase(working);
    final log = UndoHistory.attach(db, clock: () => now);
    final session = await DocumentSession.open(
      writer: db,
      workingPath: working,
      folder: tmp.path,
      files: const PathDocumentFiles(),
      clock: () => now,
      autosaveDelay: const Duration(hours: 1),
      device: ipad,
    );
    addTearDown(() async {
      await session.close();
      await log.detach();
      db.close();
    });
    Directory('${tmp.path}/cloud').createSync();
    final ref = DocumentRef(
      location: '${tmp.path}/cloud/a.anisched',
      name: 'a',
    );
    await session.saveAs(ref);
    expect(log.syncing, isTrue);
    final store = CatalogueStore(db, clock: () => now);
    late int c;
    await turn(() => c = store.addClient('A'));
    expect(log.unsynced(), hasLength(1));
    await session.save();
    expect(session.dirty, isFalse);
    expect(log.unsynced(), isEmpty);
    final doc = sqlite3.open(ref.location);
    addTearDown(doc.close);
    expect(
      doc
          .select('SELECT changed_at FROM clients WHERE id = ?;', [c])
          .single
          .columnAt(0),
      now.millisecondsSinceEpoch,
    );
    expect(
      doc.select('SELECT id, name, platform FROM devices;').single.values,
      ['aa11', 'iPad', 'ios'],
    );
    expect(localTableNames(doc), isEmpty);
  });
}
