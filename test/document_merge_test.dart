import 'dart:io';

import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/models/lanes.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/document_codec.dart';
import 'package:anisched/src/services/document_merge.dart';
import 'package:anisched/src/services/document_rows.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'support/store_reads.dart';

/// Two devices edit one document; the second to save merges (유저
/// 2026-12-02): nothing either did is lost, a cell both changed takes the
/// later change.
void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('merge'));
  tearDown(() => tmp.deleteSync(recursive: true));

  var files = 0;
  String file(String tag) => '${tmp.path}/${files++}-$tag.anisched';

  /// One device: its working database, change log and clock.
  Future<_Device> device(String name, {String? from}) async {
    final d = _Device(name, file('$name-work'));
    if (from != null) {
      final copy = file('$name-in');
      File(from).copySync(copy);
      await prepareImport(copy);
      importDocumentInto(d.db, copy);
    }
    d.log.syncing = true;
    addTearDown(d.close);
    return d;
  }

  /// A device's save: stamped, written out, synced.
  String save(_Device d) {
    d.log.stamp(
      upTo: d.log.lastSeq,
      device: (id: d.name, name: d.name, platform: 'test'),
      now: d.now,
    );
    final out = file('${d.name}-out');
    exportDocumentSync(d.path, out);
    d.log.markSynced(d.log.lastSeq);
    return out;
  }

  /// [d] merges [remote] (another device's save) under its own changes.
  Future<MergeOutcome> merge(_Device d, String remote) async {
    final theirs = file('theirs');
    File(remote).copySync(theirs);
    await prepareImport(theirs);
    final mine = file('mine');
    exportDocumentSync(d.path, mine);
    return rebaseOnto(d.db, remotePath: theirs, localPath: mine);
  }

  /// A base both devices start from: a client, a work with one part of
  /// three cuts on LO.
  Future<(_Device, _Device, _Base)> pair() async {
    final a = await device('a');
    final s = a.store;
    final client = s.addClient('회사');
    final work = s.createWork('작품', clientId: client);
    final lo = s.stages(work).firstWhere((x) => x.name == 'LO').id;
    final episode = s.addEpisode(work, '1');
    final part = s.addPart(episode, 'A');
    final cuts = s.addCuts(episode, ['1', '2', '3'], partId: part).added;
    final tasks = s.addTasksForPart(part, lo);
    await Future<void>.value();
    final base = save(a);
    final b = await device('b', from: base);
    return (
      a,
      b,
      (
        client: client,
        work: work,
        lo: lo,
        episode: episode,
        part: part,
        cuts: cuts,
        tasks: tasks,
      ),
    );
  }

  test('different cells: both', () async {
    final (a, b, x) = await pair();
    await a.turn(() => a.store.renameClient(x.client, 'A사'));
    await b.turn(() => b.store.setClientColor(x.client, 0xFF112233));
    await merge(a, save(b));
    final c = a.store.clients().single;
    expect((c.name, c.color), ('A사', 0xFF112233));
  });

  test('the same cell: the later change, whichever side', () async {
    for (final aLater in [true, false]) {
      final (a, b, x) = await pair();
      a.now = DateTime(2026, 12, 2, aLater ? 11 : 10);
      b.now = DateTime(2026, 12, 2, aLater ? 10 : 11);
      await a.turn(() => a.store.renameClient(x.client, 'A사'));
      await b.turn(() => b.store.renameClient(x.client, 'B사'));
      final out = await merge(a, save(b));
      expect(a.store.clients().single.name, aLater ? 'A사' : 'B사');
      expect(out.kept, aLater ? 0 : 1);
    }
  });

  test('deleted there, changed here: back, with what it hangs from', () async {
    final (a, b, x) = await pair();
    // B takes the whole part away: tasks, cuts, episode, work go.
    await b.turn(() => b.store.deleteTasks(x.tasks));
    expect(b.store.works(), isEmpty);
    await a.turn(() => a.store.setTaskNote(x.tasks.first, '메모'));
    final out = await merge(a, save(b));
    expect(out.revived, greaterThan(0));
    final rows = a.store.taskRows(includeDone: true);
    expect(rows.map((t) => (t.id, t.note)), [(x.tasks.first, '메모')]);
    expect(a.store.works().single.title, '작품');
    expect(a.db.select('PRAGMA foreign_key_check;'), isEmpty);
  });

  test('deleted here, changed there: stays as they changed it', () async {
    final (a, b, x) = await pair();
    final other = a.store.addClient('다른');
    await Future<void>.value();
    final base = save(a);
    final b2 = await device('b2', from: base);
    await a.turn(() => a.store.deleteClient(other));
    await b2.turn(() => b2.store.renameClient(other, '살아남음'));
    await merge(a, save(b2));
    expect(a.store.clients().map((c) => c.name), containsAll(['회사', '살아남음']));
    expect(b, isNotNull);
    expect(x, isNotNull);
  });

  test('deleted here, a new row under it there: it stays', () async {
    final (a, b, x) = await pair();
    await a.turn(() => a.store.deleteTasks([x.tasks.last]));
    await b.turn(() => b.store.setStatus(x.tasks.last, TaskStatus.inProgress));
    await merge(a, save(b));
    final t = a.store
        .taskRows(includeDone: true)
        .firstWhere((t) => t.id == x.tasks.last);
    expect(t.status, TaskStatus.inProgress);
    expect(a.db.select('PRAGMA foreign_key_check;'), isEmpty);
  });

  test(
    'both made a row with the same id: two rows, references follow',
    () async {
      final (a, b, x) = await pair();
      late int aClient;
      late int aWork;
      await a.turn(() {
        aClient = a.store.addClient('A의 회사');
        aWork = a.store.createWork('A의 작품', clientId: aClient);
      });
      late int bClient;
      await b.turn(() => bClient = b.store.addClient('B의 회사'));
      expect(aClient, bClient, reason: 'the clash this is about');
      final out = await merge(a, save(b));
      expect(out.renumbered, greaterThan(0));
      final clients = {for (final c in a.store.clients()) c.name: c.id};
      expect(clients.keys.toSet(), {'회사', 'A의 회사', 'B의 회사'});
      expect(clients['B의 회사'], bClient, reason: 'theirs keeps its id');
      final work = a.store.works().firstWhere((w) => w.title == 'A의 작품');
      expect(work.clientId, clients['A의 회사']);
      expect(work.id, isNot(aWork == x.work ? -1 : -2));
    },
  );

  test('a new card\'s key in the lane pins and the row order follows its '
      'new id', () async {
    final (a, b, x) = await pair();
    late int aPart;
    await a.turn(() {
      aPart = a.store.addPart(x.episode, 'B');
      a.store
        ..addCuts(x.episode, ['10'], partId: aPart)
        ..addTasksForPart(aPart, x.lo)
        ..pinLane('part:$aPart:${x.lo}', 2)
        ..setGroupOrder(['part:$aPart:${x.lo}']);
    });
    late int bPart;
    await b.turn(() {
      bPart = b.store.addPart(x.episode, 'C');
      b.store
        ..addCuts(x.episode, ['20'], partId: bPart)
        ..addTasksForPart(bPart, x.lo);
    });
    expect(aPart, bPart);
    await merge(a, save(b));
    final parts = {
      for (final r in a.db.select('SELECT id, label FROM parts;'))
        r['label']: r['id'] as int,
    };
    expect(parts['C'], bPart);
    final mine = parts['B']!;
    expect(mine, isNot(bPart));
    final pins = {
      for (final r in a.db.select('SELECT group_key, lane FROM lane_pins;'))
        r['group_key']: r['lane'],
    };
    // Pinned under its new id (where the lanes then settle it is their
    // rule's business).
    expect(pins.keys, contains('part:$mine:${x.lo}'));
    expect(
      a.db
          .select('SELECT group_key FROM group_order;')
          .map((r) => r['group_key'] as String),
      contains('part:$mine:${x.lo}'),
    );
    expect(a.db.select('PRAGMA foreign_key_check;'), isEmpty);
  });

  test('the same cut number and the same task on both: one of each', () async {
    final (a, b, x) = await pair();
    await a.turn(() {
      final cut = a.store.addCut(x.episode, '50', partId: x.part);
      a.store.addTask(x.lo, cutId: cut);
    });
    b.now = b.now.add(const Duration(minutes: 1));
    await b.turn(() {
      final cut = b.store.addCut(x.episode, '50', partId: x.part);
      final t = b.store.addTask(x.lo, cutId: cut);
      b.store.setTaskNote(t, 'B 메모');
    });
    await merge(a, save(b));
    expect(
      a.db
          .select("SELECT COUNT(*) FROM cuts WHERE number = '50';")
          .single
          .columnAt(0),
      1,
    );
    final fifty = a.db.select(
      'SELECT t.note FROM tasks t JOIN cuts c ON c.id = t.cut_id '
      "WHERE c.number = '50';",
    );
    expect(fifty.single['note'], 'B 메모');
    expect(a.db.select('PRAGMA foreign_key_check;'), isEmpty);
  });

  test('one default preset: the later choice', () async {
    final (a, b, _) = await pair();
    final p = a.store.createPreset('P', ['LO']);
    final q = a.store.createPreset('Q', ['원화']);
    await Future<void>.value();
    final base = save(a);
    final b2 = await device('b2', from: base);
    a.now = DateTime(2026, 12, 2, 10);
    b2.now = DateTime(2026, 12, 2, 11);
    await a.turn(() => a.store.setDefaultPreset(p));
    await b2.turn(() => b2.store.setDefaultPreset(q));
    await merge(a, save(b2));
    expect(a.store.presets().where((x) => x.isDefault).map((x) => x.name), [
      'Q',
    ]);
    expect(b, isNotNull);
  });

  test('two bars in one lane on the same days: the later goes over', () async {
    final (a, b, x) = await pair();
    final key = 'part:${x.part}:${x.lo}';
    await a.turn(
      () => a.store.addPlanSpan(
        key,
        DateTime(2026, 12, 3),
        DateTime(2026, 12, 5),
        lane: 0,
      ),
    );
    await b.turn(
      () => b.store.addPlanSpan(
        key,
        DateTime(2026, 12, 4),
        DateTime(2026, 12, 6),
        lane: 0,
      ),
    );
    await merge(a, save(b));
    final lanes = [
      for (final r in a.db.select(
        'SELECT start_at, lane FROM plan_spans ORDER BY start_at;',
      ))
        r['lane'],
    ];
    expect(lanes, [0, overflowPin]);
  });

  // Until 2026-12-24 a card without a plan had a bar of its own, pinned
  // by its key in `lane_pins`; an app from before still writes those.
  test('an older app on the other device: its pins by card and the plans '
      'made here are both kept, either way round', () async {
    void old(_Device d, String card, int lane) => d.db.execute(
      'INSERT INTO lane_pins (group_key, lane) VALUES (?, ?) '
      'ON CONFLICT (group_key) DO UPDATE SET lane = excluded.lane;',
      [card, lane],
    );
    List<List<Object?>> pins(_Device d) => [
      for (final r in d.db.select(
        'SELECT group_key, lane FROM lane_pins ORDER BY group_key;',
      ))
        r.values,
    ];
    for (final oldSavesFirst in [true, false]) {
      final (a, b, x) = await pair();
      final key = 'part:${x.part}:${x.lo}';
      await b.turn(() => old(b, key, 1)); // b: the older app
      await a.turn(() => a.store.placeInPlan([key]));
      final plan = a.store.partGroups().single.planSpans.single;
      final (first, second) = oldSavesFirst ? (b, a) : (a, b);
      await merge(second, save(first));
      final kept = second.store.partGroups().single.planSpans.single;
      expect(
        (kept.start, kept.end, kept.lane),
        (plan.start, plan.end, plan.lane),
      );
      expect(pins(second), [
        [key, 1],
      ]);
      expect(second.store.board().unplaced, isEmpty);
      expect(second.store.board().layout.spans.map((s) => s.group), [key]);
    }
  });

  test('after a merge the log is what this device adds; again is the same', () async {
    final (a, b, x) = await pair();
    await a.turn(() => a.store.renameClient(x.client, 'A사'));
    await b.turn(() => b.store.renameWork(x.work, 'B작품'));
    final remote = save(b);
    await merge(a, remote);
    String dump(Database db) => [
      for (final t in tableNames(db))
        '$t ${db.select('SELECT * FROM "$t" ORDER BY rowid;').map((r) => r.values).toList()}',
    ].join('\n');
    final once = dump(a.db);
    expect(a.log.unsynced().map((r) => (r['tbl'], r['op'])).toList(), [
      ('clients', 'u'),
    ]);
    await merge(a, remote);
    expect(dump(a.db), once);
    // And B, merging A's save, ends where A is.
    final mine = save(a);
    await merge(b, mine);
    expect(a.store.clients().single.name, b.store.clients().single.name);
    expect(a.store.works().single.title, 'B작품');
    expect(b.store.works().single.title, 'B작품');
  });

  test('undo, then a merge: what is left after the undo', () async {
    final (a, b, x) = await pair();
    await a.turn(() => a.store.renameClient(x.client, '되돌림'));
    a.log.undo();
    await a.turn(() => a.store.renameWork(x.work, 'A작품'));
    await b.turn(() => b.store.setClientColor(x.client, 0xFF000000));
    await merge(a, save(b));
    expect(a.store.clients().single.name, '회사');
    expect(a.store.clients().single.color, 0xFF000000);
    expect(a.store.works().single.title, 'A작품');
    expect(a.log.canUndo, isFalse, reason: 'undo starts over');
  });

  test('a merge that cannot be made changes nothing', () async {
    final (a, _, x) = await pair();
    await a.turn(() => a.store.renameClient(x.client, 'A사'));
    final before = a.log.unsynced().length;
    final odd = file('odd');
    final other = sqlite3.open(odd)..execute('CREATE TABLE x (y);');
    other.close();
    final mine = file('mine');
    exportDocumentSync(a.path, mine);
    expect(
      () => rebaseOnto(a.db, remotePath: odd, localPath: mine),
      throwsA(anything),
    );
    expect(a.store.clients().single.name, 'A사');
    expect(a.log.unsynced(), hasLength(before));
  });

  test('a deadline extended on both: one revision, the later value', () async {
    final (a, b, x) = await pair();
    final task = x.tasks.first;
    a.store.setTaskDue(task, DateTime(2026, 12, 10));
    await Future<void>.value();
    final base = save(a);
    final b2 = await device('b2', from: base);
    a.now = DateTime(2026, 12, 2, 10);
    b2.now = DateTime(2026, 12, 2, 11);
    await a.turn(
      () => a.store.extendDue(DueTarget.task(task), DateTime(2026, 12, 12)),
    );
    await b2.turn(
      () => b2.store.extendDue(DueTarget.task(task), DateTime(2026, 12, 14)),
    );
    await merge(a, save(b2));
    final revisions = a.db.select(
      'SELECT revision, due_at FROM due_revisions WHERE task_id = ? '
      'ORDER BY revision;',
      [task],
    );
    expect(revisions.map((r) => r['revision']), [1, 2]);
    expect(
      revisions.last['due_at'],
      b2.db.select(
        'SELECT due_at FROM due_revisions WHERE task_id = ? '
        'AND revision = 2;',
        [task],
      ).single['due_at'],
    );
    expect(b, isNotNull);
  });

  test('a timer on both devices: the later start wins, the earlier stretch '
      'ends there', () async {
    final (a, b, x) = await pair();
    int ms(int h, int m) => DateTime(2026, 12, 2, h, m).millisecondsSinceEpoch;
    void stretch(_Device d, int from, int? to) => d.db.execute(
      'INSERT INTO work_intervals (started_at, stopped_at, task_id) '
      'VALUES (?, ?, ?);',
      [from, to, x.tasks.first],
    );
    await a.turn(() {
      stretch(a, ms(9, 0), ms(9, 30));
      stretch(a, ms(10, 0), null); // still running here
    });
    await b.turn(() {
      stretch(b, ms(9, 10), ms(9, 20));
      stretch(b, ms(10, 5), null); // and there, started later
    });
    await merge(a, save(b));
    final rows = [
      for (final r in a.db.select(
        'SELECT started_at, stopped_at FROM work_intervals '
        'ORDER BY started_at;',
      ))
        (r['started_at'], r['stopped_at']),
    ];
    expect(rows, [
      (ms(9, 0), ms(9, 10)),
      (ms(9, 10), ms(9, 20)),
      (ms(10, 0), ms(10, 5)),
      (ms(10, 5), null),
    ]);
  });

  test('every text column of the document is named: ids in it or not', () {
    final db = openAppDatabase(':memory:');
    addTearDown(db.close);
    final text = {
      for (final t in tableNames(db))
        for (final r in db.select(
          'SELECT name, type FROM pragma_table_info(?);',
          [t],
        ))
          if ((r['type'] as String).toUpperCase() == 'TEXT') '$t.${r['name']}',
    };
    expect(textColumns.keys.toSet(), text);
  });
}

typedef _Base = ({
  int client,
  int work,
  int lo,
  int episode,
  int part,
  List<int> cuts,
  List<int> tasks,
});

class _Device {
  _Device(this.name, this.path) {
    db = openAppDatabase(path);
    store = CatalogueStore(db, clock: () => now);
    log = UndoHistory.attach(db, clock: () => now);
  }

  final String name;
  final String path;
  DateTime now = DateTime(2026, 12, 2, 9);
  late final AppDatabase db;
  late final CatalogueStore store;
  late final UndoHistory log;

  Future<void> turn(void Function() writes) async {
    writes();
    await Future<void>.value();
  }

  Future<void> close() async {
    await log.detach();
    db.close();
  }
}
