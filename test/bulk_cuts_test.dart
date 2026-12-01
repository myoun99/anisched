import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/models/cut_numbers.dart';
import 'package:anisched/src/models/number_style.dart';
import 'package:anisched/src/models/stage_names.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'support/store_reads.dart';

void main() {
  late Database db;
  late CatalogueStore store;

  setUp(() {
    db = openAppDatabase(':memory:');
    store = CatalogueStore(db, clock: () => DateTime(2026, 11, 27, 14));
  });
  tearDown(() => db.close());

  List<String> numbers(int ep) => store.cuts(ep).map((c) => c.number).toList();
  int stage(int w, String name) =>
      store.stages(w).firstWhere((s) => s.name == name).id;

  test('a work, an episode and its cuts in one call', () {
    final r = store.createWorkWithCuts(
      '극장판',
      '본편',
      'C001~C005, C007',
      partLabel: 'A',
    );
    expect(numbers(r.episodeId), [
      'C001',
      'C002',
      'C003',
      'C004',
      'C005',
      'C007',
    ]);
    expect(store.parts(r.episodeId).single.plannedCutCount, 6);
    expect(store.works().single.title, '극장판');
  });

  test('unreadable input creates nothing', () {
    expect(
      () => store.createWorkWithCuts('W', '#1', 'C1~C3, C9~C2'),
      throwsA(isA<CutNumbersException>()),
    );
    expect(store.works(), isEmpty);
  });

  test('missing numbers out, shared cuts, renumbering', () {
    final w = store.createWork('W');
    final r = store.addEpisodeWithCuts(w, '#1', 'C010~C016', partLabel: 'B');
    final lo = stage(w, 'LO');
    store.addTasksForPart(r.partId!, lo);

    // 결번: C013 does not exist after all.
    expect(store.removeCuts(r.episodeId, ['C013', 'C099']), ['C099']);
    expect(numbers(r.episodeId), [
      'C010',
      'C011',
      'C012',
      'C014',
      'C015',
      'C016',
    ]);

    // C014–C016 are one shared cut: linked, each keeping its own row.
    final ids = {for (final c in store.cuts(r.episodeId)) c.number: c.id};
    final head = store.linkSharedCuts([
      ids['C016']!,
      ids['C014']!,
      ids['C015']!,
    ]);
    expect(head, ids['C014']);
    expect(numbers(r.episodeId).last, 'C016');
    final rows = store.partGroups().single.tasks;
    expect(rows, hasLength(6));
    expect({
      for (final t in rows) t.unitLabel: t.sharedLabel,
    }, containsPair('C015', 'C014-016'));
    expect(rows.firstWhere((t) => t.unitLabel == 'C010').sharedLabel, isNull);

    // Swap two numbers in one go.
    store.renumberCuts({ids['C010']!: 'C011', ids['C011']!: 'C010'});
    expect(numbers(r.episodeId).take(2), ['C010', 'C011']);
    expect(
      store.cuts(r.episodeId).first.id,
      ids['C011'],
    ); // the old C011 is now C010
    // A clash changes nothing.
    expect(() => store.renumberCuts({ids['C010']!: 'C012'}), throwsStateError);
    expect(numbers(r.episodeId).first, 'C010');
  });

  test('shared cut numbers', () {
    expect(sharedCutNumber('C012', 'C014'), 'C012-014');
    expect(sharedCutNumber('C012', 'X3'), 'C012-X3');
  });

  test('clients, works and episodes can be edited', () {
    final c = store.addClient('A사');
    store
      ..renameClient(c, 'A스튜디오')
      ..setClientClosingDay(c, 25);
    expect(store.clients().single, (
      id: c,
      name: 'A스튜디오',
      closingDay: 25,
      color: null,
      inUse: false,
    ));
    final w = store.createWork('가제');
    store
      ..renameWork(w, '본제')
      ..setWorkClient(w, c)
      ..setWorkCurrency(w, 'KRW');
    expect(store.works().single, (
      id: w,
      title: '본제',
      currency: 'KRW',
      clientId: c,
      color: null,
      defaultRateUnit: RateUnit.fixed,
      rounding: null,
      inUse: false,
    ));
    final ep = store.addEpisode(w, '#1');
    store.renameEpisode(ep, '#01', title: '시작');
    expect(store.episodes(w).single, (
      id: ep,
      number: '#01',
      title: '시작',
      inUse: false,
    ));
  });

  test('1500 cuts: create, assign a stage, list', () {
    final w = store.createWork('W');
    final sw = Stopwatch()..start();
    final r = store.addEpisodeWithCuts(
      w,
      '극장판',
      'C0001~C1500',
      partLabel: 'All',
    );
    final tCreate = sw.elapsedMilliseconds;
    store.addTasksForPart(r.partId!, stage(w, '원화'));
    final tTasks = sw.elapsedMilliseconds - tCreate;
    final groups = store.partGroups();
    final tRead = sw.elapsedMilliseconds - tCreate - tTasks;
    expect(groups.single.total, 1500);
    // ignore: avoid_print
    print('1500 cuts: create ${tCreate}ms, tasks ${tTasks}ms, read ${tRead}ms');
    expect(sw.elapsedMilliseconds, lessThan(5000));
  });

  test('shared cuts keep their own lengths and pay', () {
    final w = store.createWork('W');
    final r = store.addEpisodeWithCuts(w, '#1', 'C1~C3', partLabel: 'A');
    final genga = stage(w, '원화');
    store
      ..setEpisodeRate(r.episodeId, genga, const Rate(RateUnit.perSecond, 1000))
      ..setCutLength(r.cutIds[0], 2000)
      ..setCutLength(r.cutIds[1], 3000)
      ..setCutLength(r.cutIds[2], 4000)
      ..addTasksForPart(r.partId!, genga)
      ..linkSharedCuts([r.cutIds[1], r.cutIds[2]]);
    final g = store.partGroups().single;
    expect(g.pay, 2000 + 3000 + 4000);
    expect(g.tasks.map((t) => t.sharedLabel), [null, 'C002-003', 'C002-003']);
  });

  test('leaving a shared group; the group re-forms or dissolves', () {
    final w = store.createWork('W');
    final r = store.addEpisodeWithCuts(w, '#1', 'C1~C4', partLabel: 'A');
    store.addTasksForPart(r.partId!, stage(w, 'LO'));
    final ids = r.cutIds;
    Map<String, String?> labels() => {
      for (final t in store.partGroups().single.tasks)
        t.unitLabel: t.sharedLabel,
    };
    store.linkSharedCuts([ids[0], ids[1], ids[2]]);
    expect(labels()['C002'], 'C001-003');
    // The first cut leaves: C2 leads C2–C3.
    store.unlinkSharedCut(ids[0]);
    expect(labels(), {
      'C001': null,
      'C002': 'C002-003',
      'C003': 'C002-003',
      'C004': null,
    });
    // Re-linking a member moves it into the new group.
    store.linkSharedCuts([ids[2], ids[3]]);
    expect(labels(), {
      'C001': null,
      'C002': null,
      'C003': 'C003-004',
      'C004': 'C003-004',
    });
    store.unlinkSharedCut(ids[3]);
    expect(labels().values.toSet(), {null});
    expect(() => store.linkSharedCuts([ids[0]]), throwsArgumentError);
  });

  test('start + count input, grid removal', () {
    expect(cutNumberRun(start: 98, count: 3), ['C098', 'C099', 'C100']);
    expect(cutNumberRun(start: 1, count: 2, prefix: '', width: 1), ['1', '2']);
    expect(() => cutNumberRun(start: 1, count: -1), throwsRangeError);
    final w = store.createWork('W');
    final ep = store.addEpisode(w, '#1');
    final added = store.addCuts(ep, cutNumberRun(start: 100, count: 5)).added;
    store.removeCutIds([added[1], added[3]]);
    expect(numbers(ep), ['C100', 'C102', 'C104']);
  });

  test('roles: picking one creates its stages\' tasks', () {
    expect(store.roles().map((r) => r.name), [
      '원화',
      '연출',
      '작감',
      '총작감',
      '콘티',
      '동화',
      '시아게',
      '캐릭터디자인',
      '감독',
      '총감독',
      '액션작감',
      '동화검사',
      '셀검사',
      '러프원',
    ]);
    expect(store.roles()[1].stages, ['LO/연출', '원화/연출']);
    final byName = {for (final r in store.roles()) r.name: r.stages};
    expect(byName['액션작감'], ['LO/액션', '원화/액션']);
    expect(byName['감독'], ['콘티/감독', 'LO/감독', '원화/감독']);
    // Every seeded role uses names of the two axes; 리테이크 is in none.
    for (final r in store.roles()) {
      for (final s in r.stages) {
        expect(stageLabelOf(s), isNotNull, reason: '${r.name}: $s');
        expect(s, isNot(StageExtra.retake.korean));
      }
    }
    expect(store.roles().first.stages, ['LO', '원화']);
    final w = store.createWork('W');
    final r = store.addEpisodeWithCuts(w, '#1', 'C1~C3', partLabel: 'B');
    final genga = store.roles().first.id;
    final made = store.applyRole(genga, workId: w, partId: r.partId);
    expect(made, hasLength(6)); // 3 cuts × LO, 원화
    expect(store.partGroups().map((g) => g.stageName).toSet(), {'LO', '원화'});
    // Applying again adds nothing.
    expect(store.applyRole(genga, workId: w, partId: r.partId), isEmpty);
    // A role with a stage the work lacks adds that stage to the work.
    final niwon = store.createRole('2원', ['2원']);
    final solo = store.addCut(r.episodeId, 'C9');
    expect(store.applyRole(niwon, workId: w, cutIds: [solo]), hasLength(1));
    expect(store.stages(w).last.name, '2원');
    // Edit and remove roles.
    store
      ..renameRole(niwon, '제2원화')
      ..setRoleStages(niwon, ['2원', '2원', '동화']);
    final edited = store.roles().last;
    expect((edited.id, edited.name), (niwon, '제2원화'));
    expect(edited.stages, ['2원', '동화']);
    store.deleteRole(niwon);
    expect(store.roles(), hasLength(14));
  });

  test('seeded roles carry a key for the screens; the user\'s own name '
      'drops it', () {
    final roles = store.roles();
    expect(roles, hasLength(14));
    expect(roles.where((r) => r.seedKey == null), isEmpty);
    final genga = roles.firstWhere((r) => r.seedKey == 'key');
    expect(genga.name, '원화');
    store.renameRole(genga.id, '원화 담당');
    expect(store.roles().firstWhere((r) => r.id == genga.id).seedKey, isNull);
    final mine = store.createRole('내 담당', ['LO']);
    expect(store.roles().firstWhere((r) => r.id == mine).seedKey, isNull);
  });

  test('checkboxes: tasks from a list of stages; a role ticks its boxes', () {
    final w = store.createWork('W');
    final r = store.addEpisodeWithCuts(w, '#1', 'C1~C2', partLabel: 'B');
    final lo = stage(w, 'LO');
    // "LO only" is not a role: just tick LO.
    expect(store.addTasksForStages([lo], partId: r.partId), hasLength(2));
    final sakkan = store.roles().firstWhere((x) => x.name == '작감').id;
    final ids = store.roleStageIds(sakkan, w);
    expect(
      ids.map((id) => store.stages(w).firstWhere((s) => s.id == id).name),
      ['LO/작감', '원화/작감'],
    );
    expect(
      store.addTasksForStages([lo, ...ids], partId: r.partId),
      hasLength(4), // LO already there
    );
  });

  test('cut and episode numbers follow the document styles', () {
    final w = store.createWork('W');
    expect(store.numberStyles(), (
      cut: (prefix: 'C', digits: 3),
      episode: (prefix: '#', digits: 2),
    ));
    expect(formatCutNumber(1, store.settings.cutStyle), 'C001');
    expect(formatEpisodeNumber(7, store.settings.episodeStyle), '#07');
    final ep = store.addEpisode(w, '#1');
    store.addCutRun(ep, start: 98, count: 3);
    expect(numbers(ep), ['C098', 'C099', 'C100']);

    // One setting for every work; the two styles are separate.
    store.settings
      ..cutStyle = (prefix: '', digits: 4)
      ..episodeStyle = (prefix: 'EP', digits: 3);
    expect(formatCutNumber(12, store.settings.cutStyle), '0012');
    expect(formatEpisodeNumber(7, store.settings.episodeStyle), 'EP007');
    final other = store.addEpisode(store.createWork('V'), '#1');
    store.addCutRun(other, start: 1, count: 2);
    expect(numbers(other), ['0001', '0002']);
    expect(
      () => store.settings.cutStyle = (prefix: 'C', digits: 0),
      throwsRangeError,
    );
    expect(
      () => store.settings.episodeStyle = (prefix: '#', digits: 9),
      throwsRangeError,
    );
  });

  test('a shared pair is one cut in progress and pace, two in pay '
      '(유저 2026-11-28)', () {
    final w = store.createWork('W');
    final r = store.addEpisodeWithCuts(w, '#1', 'C1~C3', partLabel: 'B');
    final lo = stage(w, 'LO');
    store
      ..settings.restWeekdays = {}
      ..setEpisodeRate(r.episodeId, lo, const Rate(RateUnit.fixed, 2500))
      ..addTasksForPart(r.partId!, lo)
      ..setPartDue(r.partId!, lo, DateTime(2026, 11, 28))
      ..linkSharedCuts([r.cutIds[1], r.cutIds[2]]);

    // Registration keeps every cut's own row.
    expect(store.cuts(r.episodeId), hasLength(3));
    var g = store.partGroups().single;
    expect(g.tasks, hasLength(3));
    expect(g.tasks.map((t) => t.sharedLabel), [null, 'C002-003', 'C002-003']);
    // The card: two cuts. The pay: three.
    expect((g.total, g.toSubmit), (2, 2));
    expect(g.pay, 7500);
    // Pace: two cuts over today and tomorrow.
    expect(paceOf(store, g)!.remaining, 2);
    expect(paceOf(store, g)!.perDay, 1);

    // One cut of the pair handed in hands in the pair: 1 of 2.
    store.setStatus(g.tasks[1].id, TaskStatus.submitted);
    g = store.partGroups(includeDone: true).single;
    expect(g.tasks.map((t) => t.status), [
      TaskStatus.received,
      TaskStatus.submitted,
      TaskStatus.submitted,
    ]);
    expect((g.handed, g.total), (1, 2));
    expect(paceOf(store, g)!.remaining, 1);

    // The recent pace counts the pair once; money counts each cut.
    expect(store.usualPaces().singleWhere((u) => u.stageName == 'LO').cuts, 1);
    store.setStatusMany(g.tasks.map((t) => t.id), TaskStatus.submitted);
    expect(store.monthlyTotals(2026, 11)['JPY']!.total, 7500);
    final stats = store.stats(from: DateTime(2026, 11), to: DateTime(2026, 12));
    expect(stats.total.handed, 2);
    expect(stats.total.earned['JPY'], 7500);
  });

  test('a shared pair is one cut per stage in the statistics', () {
    final w = store.createWork('W');
    final r = store.addEpisodeWithCuts(w, '#1', 'C1~C2', partLabel: 'B');
    store.linkSharedCuts(r.cutIds);
    final ids = [
      for (final name in ['LO', '원화'])
        ...store.addTasksForPart(r.partId!, stage(w, name)),
    ];
    store.setStatusMany(ids, TaskStatus.submitted);
    final stats = store.stats(from: DateTime(2026, 11), to: DateTime(2026, 12));
    expect(stats.total.handed, 2); // the pair once in LO, once in 원화
  });

  test('an archived cut of a shared group keeps its status', () {
    final w = store.createWork('W');
    final r = store.addEpisodeWithCuts(w, '#1', 'C1~C2', partLabel: 'B');
    final lo = stage(w, 'LO');
    store
      ..addTasksForPart(r.partId!, lo)
      ..linkSharedCuts(r.cutIds)
      ..archive(ArchiveKind.cut, r.cutIds[1]);
    final live = store.partGroups().single.tasks.single.id;
    store.setStatus(live, TaskStatus.submitted);
    expect(
      db
          .select('SELECT status FROM tasks ORDER BY id')
          .map((row) => row['status']),
      ['submitted', 'received'],
    );
  });

  test('retaking one cut of a shared pair retakes the pair, each paid at '
      'its own rate (유저 2026-11-28)', () {
    final w = store.createWork('W');
    final r = store.addEpisodeWithCuts(w, '#1', 'C1~C2', partLabel: 'B');
    final lo = stage(w, 'LO');
    store
      ..setEpisodeRate(r.episodeId, lo, const Rate(RateUnit.fixed, 2500))
      ..addTasksForPart(r.partId!, lo)
      ..linkSharedCuts(r.cutIds);
    final tasks = store.partGroups().single.tasks.map((t) => t.id).toList();
    store.setStatus(tasks.first, TaskStatus.submitted);

    expect(store.requestRetake(tasks.first, paidAmount: 2500), 2);
    final g = store.partGroups().single;
    expect(g.tasks.map((t) => (t.status, t.take)), [
      (TaskStatus.retake, 2),
      (TaskStatus.retake, 2),
    ]);
    expect(store.payFor(tasks.first), 5000);
    expect(store.payFor(tasks.last), 5000);
    expect(g.pay, 10000);
  });

  test('the cut list shows shared groups and, on request, archived cuts', () {
    final w = store.createWork('W');
    final r = store.addEpisodeWithCuts(w, '#1', 'C1~C4');
    final ids = r.cutIds;
    store
      ..linkSharedCuts([ids[1], ids[2]])
      ..removeCutIds([ids[3]]);
    var rows = store.cuts(r.episodeId);
    expect(rows.map((c) => c.number), ['C001', 'C002', 'C003']);
    expect(rows.map((c) => c.sharedHeadCutId), [null, ids[1], ids[1]]);
    expect(rows.map((c) => c.sharedLabel), [null, 'C002-003', 'C002-003']);
    expect(rows.every((c) => !c.archived), isTrue);

    rows = store.cuts(r.episodeId, includeArchived: true);
    expect(rows.map((c) => (c.number, c.archived)), [
      ('C001', false),
      ('C002', false),
      ('C003', false),
      ('C004', true),
    ]);
    store.restore(ArchiveKind.cut, ids[3]);
    expect(store.cuts(r.episodeId).last.number, 'C004');
  });
}
