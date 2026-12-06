import 'dart:io';

import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/models/dashboard.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/models/stats.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/document_codec.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  final now = DateTime(2026, 11, 27, 14);
  late Directory dir;
  late String path;
  late Database db;
  late CatalogueStore store;
  late int lo;
  late int ep;
  late int part;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('anisched-reader');
    path = '${dir.path}/app.db';
    db = openAppDatabase(path);
    store = CatalogueStore(db, clock: () => now);
    final w = store.createWork('별빛 정류장');
    ep = store.addEpisode(w, '#07');
    lo = store.stages(w).firstWhere((s) => s.name == 'LO').id;
    part = store.addPart(ep, 'B');
    for (final c in ['C1', 'C2', 'C3']) {
      store.addCut(ep, c, partId: part);
    }
    store
      ..setPartDue(part, lo, now.add(const Duration(days: 2)))
      ..addTasksForPart(part, lo);
  });

  tearDown(() {
    db.close();
    dir.deleteSync(recursive: true);
  });

  Future<BackgroundCatalogueReader> openReader() async {
    final r = await BackgroundCatalogueReader.open(
      path,
      writer: db,
      clock: () => now,
    );
    addTearDown(r.close);
    return r;
  }

  String describe(List<PartStageRow> groups) => [
    for (final g in groups)
      '${g.key} ${g.partLabel} ${g.stageName} ${g.handed}/${g.total} '
          '${g.status.name} ${g.dueAt}',
  ].join('\n');

  test('answers match the store on the main isolate', () async {
    final reader = await openReader();
    expect(describe(await reader.partGroups()), describe(store.partGroups()));
    final today = await reader.today();
    expect(today.entries.single.group.partLabel, 'B');
    expect(today.entries.single.pace!.remaining, 3);
    expect(today.cutsToday, store.today().cutsToday);
    expect(
      (await reader.stagePaces()).map((u) => u.stageName),
      store.stagePaces().map((u) => u.stageName),
    );
    expect((await reader.signals()).keys, store.signals().keys);
    // The board: the cards, signals, lanes and paces of the reads above,
    // in one answer.
    final board = await reader.board();
    expect(describe(board.groups), describe(store.partGroups()));
    expect(board.signals.keys, store.signals().keys);
    expect(board.layout.laneOf, store.calendarLayout().layout.laneOf);
    expect(board.unplaced, store.calendarLayout().unplaced);
    expect(
      board.paces.map((u) => u.stageName),
      store.stagePaces().map((u) => u.stageName),
    );
    // With finished work listed, the calendar lays it out too, after the
    // work in hand (trailing): the open cards keep their lanes.
    final all = await reader.board(includeDone: true);
    expect(describe(all.groups), describe(store.partGroups(includeDone: true)));
    for (final e in store.calendarLayout().layout.laneOf.entries) {
      expect(all.layout.laneOf[e.key], e.value, reason: e.key);
    }
    expect(
      all.layout.laneOf.keys.toSet().difference(
        store.calendarLayout().layout.laneOf.keys.toSet(),
      ),
      all.layout.trailing,
    );
    expect(await reader.works(), store.works());
    expect(await reader.episodes(1), store.episodes(1));
    expect(await reader.parts(ep), store.parts(ep));
    expect(await reader.cuts(ep), store.cuts(ep));
    expect(
      await reader.cuts(ep, includeArchived: true),
      store.cuts(ep, includeArchived: true),
    );
    expect(await reader.clients(), store.clients());
    // What the shell used to read on the store itself.
    expect(await reader.stages(1), store.stages(1));
    expect(await reader.stageKinds(1), store.stageKinds(1));
    expect(await reader.workUsesScenes(1), store.workUsesScenes(1));
    store.addRestDays(DateTime(2026, 12, 24));
    expect(await reader.restDays(), store.restDays());
    expect((await reader.restDays()).single.date, DateTime(2026, 12, 24));
    final rows = await reader.taskRows(includeDone: true);
    final own = store.taskRows(includeDone: true);
    expect(rows.length, own.length);
    for (var i = 0; i < rows.length; i++) {
      expect(rows[i].sameAs(own[i]), isTrue, reason: 'row ${own[i].id}');
    }
    expect(
      (await reader.taskRows()).map((t) => t.id),
      store.taskRows().map((t) => t.id),
    );
    final some = own.take(2).map((t) => t.id);
    expect(await reader.deletionSummary(some), store.deletionSummary(some));
    expect(await reader.weekHours(), store.weekHours());
    expect(await reader.dayIntervals(), store.dayIntervals());
    final taskIds = [for (final t in store.taskRows(includeDone: true)) t.id];
    expect(await reader.workedOn(taskIds), store.workedOn(taskIds));
    expect((await reader.runningTimer())?.id, store.runningTimer()?.id);
    expect(
      (await reader.intervalsOf(taskIds.first)).map((i) => i.id),
      store.intervalsOf(taskIds.first).map((i) => i.id),
    );
    expect(
      (await reader.tasksBeside(taskIds.first)).map((t) => t.id),
      store.tasksBeside(taskIds.first).map((t) => t.id),
    );
    final from = DateTime(2026, 10, 1);
    final to = DateTime(2026, 12, 1);
    // Arguments reach the store: a filter that matches nothing, a bucket.
    final viaReader = await reader.stats(
      from: from,
      to: to,
      bucket: StatsBucket.month,
      workId: 999,
    );
    final direct = store.stats(
      from: from,
      to: to,
      bucket: StatsBucket.month,
      workId: 999,
    );
    expect(viaReader.periods.length, direct.periods.length);
    expect(viaReader.total.cuts, direct.total.cuts);
    expect(
      (await reader.stats(from: from, to: to)).total.cuts,
      store.stats(from: from, to: to).total.cuts,
    );
    expect(await reader.holding(), store.holding());
    store.setTimerTarget(taskIds.first);
    expect(await reader.timerTarget(), taskIds.first);
    store.addEvent(episodeId: ep, date: DateTime(2026, 11, 28), title: 'E');
    final window = (from: DateTime(2026, 11), to: DateTime(2026, 12));
    expect(
      await reader.holidays(from: window.from, to: window.to),
      store.holidays(from: window.from, to: window.to),
    );
    expect(
      await reader.events(from: window.from, to: window.to),
      store.events(from: window.from, to: window.to),
    );
    expect(await reader.lanes(), store.lanes());
    final due = DueTarget.part(part, lo);
    expect(
      (await reader.dueRevisions(due)).map((r) => r.dueAt),
      store.dueRevisions(due).map((r) => r.dueAt),
    );
    store.handOff([taskIds.first]);
    expect(
      (await reader.partGroups(includeHandedOff: true)).single.total,
      store.partGroups(includeHandedOff: true).single.total,
    );
    expect(
      (await reader.partGroups()).single.total,
      store.partGroups().single.total,
    );
    expect(await reader.archived(), store.archived());
    expect(await reader.hasGroupOrder(), store.hasGroupOrder);
    expect(await reader.numberStyles(), store.numberStyles());
    expect(await reader.searchWorks('별'), store.searchWorks('별'));
    expect(await reader.searchClients(''), store.searchClients(''));
    expect(await reader.searchEpisodes(1, '07'), store.searchEpisodes(1, '07'));
    expect(
      (await reader.roles()).map((r) => '${r.name}:${r.stages}'),
      store.roles().map((r) => '${r.name}:${r.stages}'),
    );
    expect(
      (await reader.calendarLayout()).layout.laneOf,
      store.calendarLayout().layout.laneOf,
    );
  });

  test('a read after a write sees the write', () async {
    final reader = await openReader();
    expect((await reader.partGroups()).single.handed, 0);
    final id = store.partGroups().single.tasks.first.id;
    store.setStatus(id, TaskStatus.submitted);
    expect((await reader.partGroups()).single.handed, 1);
  });

  test('a read overtaken by a write is asked again, never stale', () async {
    final reader = await openReader();
    final before = reader.generation;
    final pending = reader.partGroups(); // in flight…
    final id = store.partGroups().single.tasks.first.id;
    store.setStatus(id, TaskStatus.submitted); // …when this lands
    expect(reader.generation, greaterThan(before));
    expect((await pending).single.handed, 1);
  });

  test('submitted units are hidden unless asked for', () async {
    final reader = await openReader();
    store.setStatusMany(
      store.partGroups().single.tasks.map((t) => t.id),
      TaskStatus.submitted,
    );
    expect(await reader.partGroups(), isEmpty);
    expect(await reader.partGroups(includeDone: true), hasLength(1));
  });

  test('a failing query fails its future, and the reader goes on', () async {
    final reader = await openReader();
    db.execute('ALTER TABLE parts RENAME TO parts_gone');
    await expectLater(
      reader.partGroups(),
      throwsA(isA<CatalogueReadException>()),
    );
    db.execute('ALTER TABLE parts_gone RENAME TO parts');
    expect(await reader.partGroups(), hasLength(1));
  });

  test('closing fails later reads; closing twice is fine', () async {
    final reader = await openReader();
    await reader.close();
    await reader.close();
    await expectLater(reader.partGroups(), throwsStateError);
  });

  test('a dead isolate leaves no read hanging', () async {
    final reader = await openReader();
    final reads = [for (var i = 0; i < 20; i++) reader.partGroups()];
    reader.debugKill();
    final outcomes = await Future.wait([
      for (final r in reads)
        r.then(
          (_) => 'ok',
          onError: (Object e) => e is StateError ? 'gone' : '$e',
        ),
    ]).timeout(const Duration(seconds: 5));
    expect(outcomes.toSet().difference({'ok', 'gone'}), isEmpty);
    await expectLater(reader.partGroups(), throwsStateError);
  });

  test('opening a missing file fails instead of hanging', () async {
    await expectLater(
      BackgroundCatalogueReader.open(
        '${dir.path}/missing.db',
        writer: db,
      ).timeout(const Duration(seconds: 5)),
      throwsA(isA<CatalogueReadException>()),
    );
  });

  test('the sync reader is the same API for tests', () async {
    final reader = SyncCatalogueReader(store);
    expect(describe(await reader.partGroups()), describe(store.partGroups()));
    await reader.close();
    await expectLater(reader.today(), throwsStateError);
  });

  group('the heavy reads are remembered until something is written', () {
    test(
      'the same question with nothing written gets the same answer; a '
      'write, an undo, a document opened or the next minute a new one',
      () async {
        var clock = now;
        final reader = await BackgroundCatalogueReader.open(
          path,
          writer: db,
          clock: () => clock,
        );
        addTearDown(reader.close);
        final history = UndoHistory.attach(db);
        addTearDown(history.detach);

        final first = await reader.board();
        expect(identical(await reader.board(), first), isTrue);
        expect(describe(first.groups), describe(store.partGroups()));
        // Another question is another answer; both are kept.
        final all = await reader.board(includeDone: true);
        expect(identical(all, first), isFalse);
        expect(identical(await reader.board(), first), isTrue);
        expect(identical(await reader.board(includeDone: true), all), isTrue);

        // A write.
        final task = first.groups.single.tasks.first.id;
        store.setStatus(task, TaskStatus.submitted);
        await Future<void>.value();
        final written = await reader.board();
        expect(identical(written, first), isFalse);
        expect(written.groups.single.handed, 1);
        expect(describe(written.groups), describe(store.partGroups()));

        // Undo.
        expect(history.undo(), isTrue);
        final undone = await reader.board();
        expect(identical(undone, written), isFalse);
        expect(undone.groups.single.handed, 0);

        // The clock: the next minute asks again (deadlines move with it).
        clock = now.add(const Duration(minutes: 1));
        final later = await reader.board();
        expect(identical(later, undone), isFalse);
        expect(identical(await reader.board(), later), isTrue);

        // A document opened into the working database.
        final other = '${dir.path}/other.db';
        final otherDb = openAppDatabase(other);
        CatalogueStore(otherDb).createWork('다른 문서');
        otherDb.close();
        final doc = '${dir.path}/other.anisched';
        await exportDocument(other, doc);
        await prepareImport(doc);
        importDocumentInto(db, doc);
        final opened = await reader.board();
        expect(identical(opened, later), isFalse);
        expect(opened.groups, isEmpty);
      },
    );

    test('after a write the cards that show the same come back as the '
        'same objects; the changed card is new', () async {
      final other = store.addPart(ep, 'C');
      store
        ..addCut(ep, 'C7', partId: other)
        ..addTasksForPart(other, lo)
        ..setPartPlan(
          part,
          lo,
          start: now,
          end: now.add(const Duration(days: 1)),
        );
      final reader = await openReader();
      final before = await reader.board();
      PartGroup card(ScheduleBoard b, int p) =>
          b.groups.singleWhere((g) => g.partId == p);

      store.setStatus(card(before, other).tasks.single.id, TaskStatus.retake);
      final after = await reader.board();
      expect(identical(after, before), isFalse);
      expect(identical(card(after, part), card(before, part)), isTrue);
      expect(identical(card(after, other), card(before, other)), isFalse);
      expect(card(after, other).status, TaskStatus.retake);
      final keyB = card(before, part).key;
      expect(identical(after.signals[keyB], before.signals[keyB]), isTrue);
      // No bar moved: the lanes are the ones drawn.
      expect(identical(after.layout, before.layout), isTrue);

      // A bar moved: new lanes, and that card is new.
      store.setPartPlan(
        part,
        lo,
        start: now.add(const Duration(days: 3)),
        end: now.add(const Duration(days: 4)),
      );
      final moved = await reader.board();
      expect(identical(moved.layout, after.layout), isFalse);
      expect(identical(card(moved, part), card(after, part)), isFalse);
      expect(identical(card(moved, other), card(after, other)), isTrue);
      // What it gives is still what the store reads.
      expect(describe(moved.groups), describe(store.partGroups()));
    });

    test('TaskRow.sameAs compares every field of the row', () {
      final src = File('lib/src/models/progress.dart').readAsStringSync();
      final row = src.substring(
        src.indexOf('class TaskRow {'),
        src.indexOf('extension TaskStatusRules'),
      );
      final fields = RegExp(
        r'^  final [^;=]*?(\w+);',
        multiLine: true,
      ).allMatches(row).map((m) => m[1]!).toSet();
      expect(fields.length, greaterThan(45));
      final same = row.substring(row.indexOf('bool sameAs(TaskRow o)'));
      final body = same.substring(0, same.indexOf(';'));
      expect(
        [
          for (final f in fields)
            if (!body.contains('o.$f')) f,
        ],
        isEmpty,
        reason: 'fields TaskRow.sameAs leaves out',
      );
    });

    test('the dashboard and the statistics tree too', () async {
      final reader = await openReader();
      final from = DateTime(2026, 11);
      final to = DateTime(2026, 12);
      final dash = await reader.dashboard();
      final tree = await reader.statsTree(from: from, to: to);
      expect(identical(await reader.dashboard(), dash), isTrue);
      expect(
        identical(await reader.statsTree(from: from, to: to), tree),
        isTrue,
      );
      // Another range is another question.
      expect(
        identical(await reader.statsTree(from: from, to: DateTime(2027)), tree),
        isFalse,
      );
      store.addCut(ep, 'C9', partId: part);
      expect(identical(await reader.dashboard(), dash), isFalse);
      expect(
        identical(await reader.statsTree(from: from, to: to), tree),
        isFalse,
      );
    });

    test('a failed read is not remembered', () async {
      final memo = ReadMemo();
      var calls = 0;
      Future<int> read() async => ++calls == 1 ? throw StateError('x') : calls;
      await expectLater(memo.remember('k', 0, now, read), throwsStateError);
      expect(await memo.remember('k', 0, now, read), 2);
      expect(await memo.remember('k', 0, now, read), 2);
    });

    test('the web reader remembers by the store\'s revision', () async {
      final reader = SyncCatalogueReader(store, remember: true);
      final first = await reader.board();
      expect(identical(await reader.board(), first), isTrue);
      store.addCut(ep, 'C9', partId: part);
      expect(identical(await reader.board(), first), isFalse);
      // Without it (the tests' reader) every read is fresh.
      final plain = SyncCatalogueReader(store);
      expect(identical(await plain.board(), await plain.board()), isFalse);
    });
  });
}
