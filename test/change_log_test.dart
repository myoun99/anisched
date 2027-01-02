import 'dart:convert';
import 'dart:io';

import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/document_codec.dart';
import 'package:anisched/src/services/document_rows.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

/// This device's change log (`local_changes`): what undo runs on, and
/// (later) what a merge with another device's copy replays. It lives in
/// the working database and never goes out with the document.
void main() {
  var now = DateTime(2026, 12, 2, 9);
  late Directory dir;
  late String work; // the working database's file
  late AppDatabase db;
  late CatalogueStore store;
  late UndoHistory history;

  Future<void> turn(void Function() writes) async {
    writes();
    await Future<void>.value();
  }

  setUp(() {
    now = DateTime(2026, 12, 2, 9);
    dir = Directory.systemTemp.createTempSync('change_log');
    work = '${dir.path}/work.sqlite';
    db = openAppDatabase(work);
    store = CatalogueStore(db, clock: () => now);
    history = UndoHistory.attach(db, clock: () => now);
  });

  tearDown(() async {
    await history.detach();
    db.close();
    dir.deleteSync(recursive: true);
  });

  List<Map<String, Object?>> log() => [
    for (final r in db.select('SELECT * FROM local_changes ORDER BY seq;'))
      {for (final k in r.keys) k: r[k]},
  ];

  test('each row written: its table, what happened, before and after, '
      'when', () async {
    late int client;
    await turn(() => client = store.addClient('회사'));
    now = now.add(const Duration(minutes: 5));
    await turn(() => store.renameClient(client, '스튜디오'));
    now = now.add(const Duration(minutes: 5));
    await turn(() => store.deleteClient(client));
    final rows = log().where((r) => r['tbl'] == 'clients').toList();
    expect(rows.map((r) => r['op']), ['i', 'u', 'd']);
    Map<String, Object?> image(Object? json) =>
        jsonDecode(json! as String) as Map<String, Object?>;
    expect(image(rows[0]['new'])['name'], '회사');
    expect(rows[0]['old'], isNull);
    expect(
      (image(rows[1]['old'])['name'], image(rows[1]['new'])['name']),
      ('회사', '스튜디오'),
    );
    expect(image(rows[2]['old'])['id'], client);
    expect(rows[2]['new'], isNull);
    expect(rows.map((r) => r['row_old'] ?? r['row_new']).toSet(), {client});
    expect(rows.map((r) => r['at']), [
      DateTime(2026, 12, 2, 9).millisecondsSinceEpoch,
      DateTime(2026, 12, 2, 9, 5).millisecondsSinceEpoch,
      DateTime(2026, 12, 2, 9, 10).millisecondsSinceEpoch,
    ]);
    // And undo puts it all back through the same log.
    for (var i = 0; i < 3; i++) {
      expect(history.undo(), isTrue);
    }
    expect(store.clients(), isEmpty);
    expect(history.redo(), isTrue);
    expect(store.clients().single.name, '회사');
  });

  test('a number is never handed out twice', () async {
    await turn(() => store.addClient('A'));
    final first = log().last['seq']! as int;
    history.undo();
    history.clear();
    expect(log(), isEmpty);
    await turn(() => store.addClient('B'));
    expect(log().single['seq']! as int, greaterThan(first + 1));
  });

  test('the written document has none of it, and is no bigger', () async {
    final w = store.createWork('작품');
    await turn(() {
      for (var i = 0; i < 200; i++) {
        store.addEpisode(w, '$i');
      }
    });
    expect(log(), hasLength(greaterThan(200)));
    final out = '${dir.path}/doc.anisched';
    final withLog = exportDocumentSync(work, out);
    final doc = sqlite3.open(out);
    expect(localTableNames(doc), isEmpty);
    expect(tableNames(doc), tableNames(db));
    expect(
      doc.select('SELECT COUNT(*) FROM episodes;').single.columnAt(0),
      200,
    );
    doc.close();
    history.clear();
    db.execute('DROP TABLE local_changes;');
    db.execute('DROP TABLE local_saves;');
    db.execute('DROP TABLE local_seq;');
    db.execute('DROP TABLE local_sync;');
    final without = exportDocumentSync(work, '${dir.path}/b.anisched');
    expect(withLog.size, without.size);
  });

  test('the log\'s own writes are not the document\'s', () async {
    var heard = 0;
    final sub = documentUpdates(db).listen((_) => heard++);
    addTearDown(sub.cancel);
    await turn(() => store.addClient('A'));
    expect(heard, 1, reason: 'the client, not its log row');
    heard = 0;
    history.clear();
    db.execute('UPDATE local_seq SET n = n + 1;');
    expect(heard, 0);
  });

  test('reading a document in keeps this device\'s tables, empties the '
      'log', () async {
    await turn(() => store.addClient('A'));
    final out = '${dir.path}/doc.anisched';
    exportDocumentSync(work, out);
    await turn(() => store.addClient('B'));
    await prepareImport(out);
    importDocumentInto(db, out);
    expect(store.clients().map((c) => c.name), ['A']);
    expect(localTableNames(db), [
      'local_changes',
      'local_saves',
      'local_seq',
      'local_sync',
    ]);
    expect(log(), isEmpty);
    expect(history.canUndo, isFalse);
    await turn(() => store.addClient('C'));
    expect(history.undo(), isTrue, reason: 'still recording');
  });
}
