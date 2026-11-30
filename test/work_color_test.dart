import 'package:anisched/src/models/work_time.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/schema.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

/// A work's own colour (유저 2026-11-30): set or not, any opaque ARGB.
void main() {
  late AppDatabase db;
  late CatalogueStore store;
  final now = DateTime(2026, 11, 28, 14);
  late int client;
  late int own; // a work with its own colour
  late int plain; // a work that shows its client's
  late int loose; // no colour, no client
  late Map<int, int> task;

  const green = 0xFF22AA44;
  const blue = 0xFF112233;

  setUp(() {
    db = openAppDatabase(':memory:');
    store = CatalogueStore(db, clock: () => now);
    client = store.addClient('회사', color: blue);
    own = store.createWork('작품A', clientId: client, color: green);
    plain = store.createWork('작품B', clientId: client);
    loose = store.createWork('작품C');
    task = {
      for (final w in [own, plain, loose])
        w: store.addTask(
          store.stages(w).firstWhere((s) => s.name == 'LO').id,
          cutId: store.addCut(store.addEpisode(w, '1'), '1'),
        ),
    };
    for (final (i, w) in [own, plain, loose].indexed) {
      final start = DateTime(2026, 11, 28, 9 + i);
      db.execute(
        'INSERT INTO work_intervals (started_at, stopped_at, task_id) '
        'VALUES (?, ?, ?);',
        [
          start.millisecondsSinceEpoch,
          start.add(const Duration(minutes: 30)).millisecondsSinceEpoch,
          task[w],
        ],
      );
    }
  });

  tearDown(() => db.close());

  int? colorOf(int work) => store.works().firstWhere((w) => w.id == work).color;

  test('the work rows carry the colour; set, change and clear', () {
    expect([own, plain, loose].map(colorOf), [green, null, null]);
    expect(
      store.searchWorks('작품A').single.color,
      green,
      reason: 'the picker rows too',
    );
    store.setWorkColor(plain, 0xFFFFFFFF);
    expect(colorOf(plain), 0xFFFFFFFF);
    store.setWorkColor(own, null);
    expect(colorOf(own), isNull);
    expect(store.clients().single.color, blue, reason: 'the client keeps its');
  });

  test('only an opaque ARGB is a colour', () {
    for (final bad in [0x00FFFFFF, 0x80112233, 0x112233, -1, 0x1FF112233]) {
      expect(
        () => store.setWorkColor(own, bad),
        throwsArgumentError,
        reason: bad.toRadixString(16),
      );
      expect(
        () => store.setClientColor(client, bad),
        throwsArgumentError,
        reason: 'client ${bad.toRadixString(16)}',
      );
      expect(
        () => store.addClient('Y', color: bad),
        throwsArgumentError,
        reason: 'new client ${bad.toRadixString(16)}',
      );
      expect(
        () => store.createWork('X', color: bad),
        throwsArgumentError,
        reason: bad.toRadixString(16),
      );
    }
    expect(colorOf(own), green);
    expect(store.works(), hasLength(3), reason: 'no work was made');
    expect(store.clients().single.color, blue, reason: 'nor a client');
    store.setWorkColor(own, 0xFF000000);
    expect(colorOf(own), 0xFF000000, reason: 'black is a colour');
  });

  test('the cards, their rows and the statistics tree carry it', () {
    final cards = {for (final g in store.partGroups()) g.workId: g};
    expect([own, plain, loose].map((w) => cards[w]!.workColor), [
      green,
      null,
      null,
    ]);
    expect([own, plain, loose].map((w) => cards[w]!.clientColor), [
      blue,
      blue,
      null,
    ], reason: 'the client colour is not replaced');
    expect(cards[own]!.tasks.single.workColor, green);
    expect(store.board().groups.map((g) => g.workColor).toSet(), {green, null});

    final root = store.statsTree(
      from: DateTime(2026, 11),
      to: DateTime(2026, 12),
    );
    final works = {
      for (final c in root.children)
        for (final w in c.children) w.label: w,
    };
    expect(['작품A', '작품B', '작품C'].map((t) => works[t]!.workColor), [
      green,
      null,
      null,
    ]);
    final a = works['작품A']!;
    expect((a.clientColor, a.children.single.workColor), (blue, green));
    expect(root.children.map((c) => c.workColor).toSet(), {null});

    // The statistics' own rows per work and per client.
    final stats = store.stats(from: DateTime(2026, 11), to: DateTime(2026, 12));
    expect(
      {for (final w in stats.works) w.label: (w.workColor, w.clientColor)},
      {'작품A': (green, blue), '작품B': (null, blue), '작품C': (null, null)},
    );
    expect(
      {for (final c in stats.clients) c.label: (c.workColor, c.clientColor)},
      {'회사': (null, blue), null: (null, null)},
    );
    expect(stats.total.workColor, isNull);
    expect(stats.stages.map((s) => s.workColor).toSet(), {null});
  });

  test('work time: a work is its colour, else its client\'s, else none', () {
    WorkTime read() => store.workTime(
      from: DateTime(2026, 11, 28),
      to: DateTime(2026, 11, 29),
    );
    Map<String, int?> byWork(WorkTime t) => {
      for (final k in t.keys(WorkTimeBy.work)) k.label: k.color,
    };
    final time = read();
    expect(byWork(time), {'작품A': green, '작품B': blue, '작품C': null});
    expect(time.keys(WorkTimeBy.client).map((k) => k.color).toSet(), {
      blue,
      null,
    }, reason: 'a client is its own colour');
    expect(
      time.parts(time.days.single, WorkTimeBy.work).map((p) => p.key.color),
      containsAll([green, blue, null]),
    );
    final day = store.workDay(day: DateTime(2026, 11, 28));
    expect(
      {
        for (final s in day.stretches)
          s.workTitle: (s.workColor, s.clientColor),
      },
      {'작품A': (green, blue), '작품B': (null, blue), '작품C': (null, null)},
    );

    store.setWorkColor(own, null);
    expect(byWork(read())['작품A'], blue, reason: 'back to the client\'s');
    store.setClientColor(client, null);
    expect(byWork(read()), {'작품A': null, '작품B': null, '작품C': null});
  });

  test('a colour change is one undo step', () async {
    final history = UndoHistory.attach(db);
    addTearDown(history.detach);
    store.setWorkColor(own, 0xFFABCDEF);
    await Future<void>.value();
    store.setWorkColor(plain, green);
    await Future<void>.value();
    expect((colorOf(own), colorOf(plain)), (0xFFABCDEF, green));
    expect(history.undo(), isTrue);
    expect((colorOf(own), colorOf(plain)), (0xFFABCDEF, null));
    expect(history.undo(), isTrue);
    expect(colorOf(own), green);
    expect(history.redo(), isTrue);
    expect(colorOf(own), 0xFFABCDEF);
  });

  test('v27: the works of an older document have no colour', () {
    final old = sqlite3.openInMemory();
    addTearDown(old.close);
    migrate(old, steps: migrations.where((m) => m.version <= 26).toList());
    old
      ..execute('INSERT INTO clients (name, color) VALUES (\'회사\', $blue);')
      ..execute(
        'INSERT INTO works (client_id, title, currency, created_at) '
        "VALUES (1, 'W', 'JPY', 0);",
      );
    migrate(old);
    expect(latestSchemaVersion, greaterThanOrEqualTo(27));
    final row = old.select('SELECT color, title FROM works;').single;
    expect((row['color'], row['title']), (null, 'W'));
    expect(old.select('SELECT color FROM clients;').single['color'], blue);
  });
}
