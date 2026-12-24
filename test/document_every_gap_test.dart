import 'dart:io';

import 'package:anisched/src/models/document.dart';
import 'package:anisched/src/services/work_timer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/common.dart';
import 'package:sqlite3/sqlite3.dart';

import 'support/between_awaits.dart';
import 'support/device.dart';

/// Everything the session does, with something the user does in each gap
/// it leaves ([actBeforeStep]): never lost.
void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('gaps'));
  tearDown(() => tmp.deleteSync(recursive: true));

  T reading<T>(String path, T Function(CommonDatabase db) read) {
    final db = sqlite3.open(path, mode: OpenMode.readOnly);
    try {
      return read(db);
    } finally {
      db.close();
    }
  }

  bool has(CommonDatabase db, String where) =>
      db.select('SELECT 1 FROM $where LIMIT 1;').isNotEmpty;

  for (final job in _jobs) {
    test('while ${job.name}', () async {
      var steps = 1;
      for (var n = 0; n < steps; n++) {
        final root = Directory('${tmp.path}/$n')..createSync();
        final a = await _ready(root, job);
        late List<String> shows;
        steps = await actBeforeStep(n, () => shows = _act(a), () => job.run(a));
        final why = 'before step $n of $steps';
        bool all(CommonDatabase db) => shows.every((w) => has(db, w));
        if (job.replaces) {
          final kept = [
            all(a.db),
            for (final path in [
              _doc(root).location,
              for (final s in a.session.snapshots.list()) s.path,
            ])
              reading(path, all),
          ];
          expect(kept, contains(true), reason: why);
        } else {
          final expected = [
            ...shows,
            "clients WHERE name = 'first'",
            if (job.theirs) "clients WHERE name = 'theirs'",
          ];
          await a.session.save();
          for (final where in expected) {
            expect(has(a.db, where), isTrue, reason: '$why: $where');
            expect(
              reading(a.session.document!.location, (db) => has(db, where)),
              isTrue,
              reason: '$why: $where, in the document',
            );
          }
        }
        await a.stop();
        root.deleteSync(recursive: true);
      }
      expect(steps, greaterThan(1));
    });
  }
}

/// What the user does: takes back what can be, types, stops the timer and
/// starts it again. Answers the rows it shows by.
List<String> _act(TestDevice a) {
  final undone = a.log.canUndo;
  while (a.log.undo()) {}
  a.store.addClient('typed');
  final timer = WorkTimerStore(a.db, clock: () => a.now);
  final stopped = timer.stop() != null;
  timer.start();
  return [
    if (undone)
      "(SELECT COUNT(*) AS n FROM clients WHERE name = 'gone') "
          'WHERE n = 0',
    "clients WHERE name = 'typed'",
    if (stopped) 'work_intervals WHERE stopped_at IS NOT NULL',
    'work_intervals WHERE stopped_at IS NULL',
  ];
}

typedef _Job = ({
  String name,
  // Another device's newer version is in the document.
  bool theirs,
  // This device has something unsaved.
  bool mine,
  // Other rows take the place of the ones worked on.
  bool replaces,
  Future<void> Function(TestDevice a) run,
});

DocumentRef _doc(Directory root) =>
    DocumentRef(location: '${root.path}/doc.anisched', name: 'doc');

DocumentRef _other(TestDevice a) =>
    DocumentRef(location: '${a.root}/other.anisched', name: 'other');

final _jobs = <_Job>[
  (
    name: 'theirs is read in',
    theirs: true,
    mine: false,
    replaces: false,
    run: (a) => a.session.resume(),
  ),
  (
    name: 'theirs is merged',
    theirs: true,
    mine: true,
    replaces: false,
    run: (a) => a.session.resume(),
  ),
  (
    name: 'it is saved',
    theirs: false,
    mine: true,
    replaces: false,
    run: (a) => a.session.save(),
  ),
  (
    name: 'it is saved onto theirs',
    theirs: true,
    mine: true,
    replaces: false,
    run: (a) => a.session.save(),
  ),
  (
    name: 'the app is left',
    theirs: true,
    mine: true,
    replaces: false,
    run: (a) => a.session.flush(),
  ),
  (
    name: 'it is saved under another name',
    theirs: false,
    mine: true,
    replaces: false,
    run: (a) => a.session.saveAs(_other(a)),
  ),
  (
    name: 'the open document is opened again',
    theirs: false,
    mine: true,
    replaces: true,
    run: (a) => a.session.openDocument(a.session.document!),
  ),
  (
    name: 'its last written copy is put back',
    theirs: false,
    mine: true,
    replaces: true,
    run: (a) => a.session.restoreLastWritten(a.session.document!),
  ),
  for (final mine in [false, true]) ...[
    (
      name: 'another is opened${mine ? ', with an edit unsaved' : ''}',
      theirs: false,
      mine: mine,
      replaces: true,
      run: (a) => a.session.openDocument(_other(a)),
    ),
    (
      name: 'a new one is started${mine ? ', with an edit unsaved' : ''}',
      theirs: false,
      mine: mine,
      replaces: true,
      run: (a) => a.session.startUntitled(),
    ),
    (
      name: 'a snapshot is put back${mine ? ', with an edit unsaved' : ''}',
      theirs: false,
      mine: mine,
      replaces: true,
      run: (a) => a.session.restoreSnapshot(_other(a).location),
    ),
  ],
];

/// A device on a saved document, as [job] finds it.
Future<TestDevice> _ready(Directory root, _Job job) async {
  final a = await TestDevice.open(root, 'a');
  await a.session.saveAs(_other(a));
  a.store.addClient('first');
  WorkTimerStore(a.db, clock: () => a.now).start();
  a.log.clear(); // all of this stays
  await a.turn(() => a.store.addClient('gone'));
  await a.session.saveAs(_doc(root));
  if (job.theirs) {
    final b = await TestDevice.open(root, 'b');
    await b.session.openDocument(_doc(root));
    await b.turn(() => b.store.addClient('theirs'));
    await b.session.save();
  }
  if (job.mine) await a.turn(() => a.store.addClient('mine'));
  a.now = a.now.add(const Duration(minutes: 1));
  return a;
}
