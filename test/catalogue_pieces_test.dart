import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/services/catalogue/catalogue_db.dart';
import 'package:anisched/src/services/catalogue/writes/status_writes.dart';
import 'package:anisched/src/services/catalogue/writes/transactions.dart';
import 'package:anisched/src/services/schema.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

/// A piece stands with only the pieces it names: here the transaction by
/// itself, and the status rules on it.
class _Hooked extends CatalogueDb with Transactions {
  _Hooked(super.db);

  final heard = <String>[];

  @override
  void beforeCommit() {
    super.beforeCommit();
    heard.add('commit');
    db.execute("INSERT INTO clients (name) VALUES ('by the hook');");
  }

  @override
  void transactionEnded() {
    super.transactionEnded();
    heard.add('ended');
  }

  void add(String name) =>
      db.execute('INSERT INTO clients (name) VALUES (?);', [name]);

  List<Object?> get names => [
    for (final r in db.select('SELECT name FROM clients ORDER BY id;'))
      r['name'],
  ];
}

class _Status extends CatalogueDb with Transactions, StatusWrites {
  _Status(super.db);
}

void main() {
  late Database db;

  setUp(() {
    db = sqlite3.openInMemory();
    migrate(db);
  });
  tearDown(() => db.close());

  test('nested writes are one: the hooks run once, with the outermost', () {
    final s = _Hooked(db);
    s.batch(() {
      s.add('a');
      s.batch(() => s.add('b'));
    });
    expect(s.heard, ['commit', 'ended']);
    expect(s.names, ['a', 'b', 'by the hook']);
  });

  test('a throw undoes all of it, and the next write starts clean', () {
    final s = _Hooked(db);
    expect(
      () => s.batch(() {
        s.batch(() => s.add('a'));
        throw StateError('no');
      }),
      throwsStateError,
    );
    expect(s.names, isEmpty);
    expect(s.heard, ['ended']);
    s.batch(() => s.add('b'));
    expect(s.names, ['b', 'by the hook']);
    expect(s.heard, ['ended', 'commit', 'ended']);
  });

  test('the status rules need nothing but the transaction', () {
    db.execute('''
INSERT INTO works (id, title, created_at) VALUES (1, 'w', 0);
INSERT INTO work_stages (id, work_id, name, position) VALUES (1, 1, 'LO', 0);
INSERT INTO episodes (id, work_id, number, sort_key) VALUES (1, 1, '1', '1');
INSERT INTO cuts (id, episode_id, number, sort_key) VALUES (1, 1, '1', '1');
INSERT INTO tasks (id, stage_id, cut_id, received_at) VALUES (1, 1, 1, 0);
''');
    final s = _Status(db)..setStatus(1, TaskStatus.submitted);
    expect(s.requestRetake(1), 2);
    expect(
      db
          .select('SELECT status, submitted_at IS NOT NULL AS i FROM tasks;')
          .single
          .values,
      ['retake', 1],
    );
  });
}
