import 'package:anisched/src/controllers/registration.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime(2026, 11, 27, 14);

CatalogueStore fresh() =>
    CatalogueStore(openAppDatabase(':memory:'), clock: () => now);

void main() {
  test('a shared pair stays two cuts; missing numbers count', () {
    final c = CutDraft(count: 10)
      ..toggleRemoved(['C003'])
      ..toggleShared(['C008', 'C007']);
    expect(c.cells.length, 10);
    expect(c.label('C007'), 'C007-008');
    expect(c.partner('C008'), 'C007');
    expect(c.total, 10 - 1);
    expect(c.canShare(['C007']), isTrue);
    expect(c.canShare(['C007', 'C001']), isFalse);
    c.toggleShared(['C008']);
    expect(c.shared, isEmpty);
  });

  test('cuts added and renamed by hand; clashes are found', () {
    final c = CutDraft(count: 3)
      ..add('BANK1')
      ..add('C002')
      ..rename('C001', 'C12A');
    // Renamed C12A: placed by its new number (유저 2026-11-28).
    expect(c.cells, ['C002', 'C003', 'C001', 'BANK1']);
    expect(c.nameOf('C001'), 'C12A');
    expect(c.clashes(), isEmpty);
    c.rename('C003', 'BANK1');
    expect(c.clashes(), {'C003', 'BANK1'});
    expect(c.clashes({'C002'}), containsAll(['C002']));
  });

  test('C012 registered, then 12 is the same cut: refused (유저 2026-11-28 '
      'bug)', () {
    final store = fresh();
    final w = store.createWork('W');
    final ep = store.addEpisode(w, '#01');
    RegistrationDraft draft(CutDraft cuts) =>
        RegistrationDraft(workId: w, episodeId: ep, stages: ['LO'], cuts: cuts);
    register(store, draft(CutDraft(start: 12, count: 1)));
    final again = CutDraft(start: 12, count: 1, prefix: '', width: 1);
    // The grid sees it before saving, and the store skips it.
    expect(again.clashes({'C012'}), {'12'});
    final skipped = register(store, draft(again));
    expect(skipped.tasks, isEmpty);
    expect(skipped.skipped, ['12']);
    expect(store.cuts(ep).map((c) => c.number), ['C012']);
  });

  test('register writes a part, cuts, tasks per stage and pairs', () {
    final store = fresh();
    final w = store.createWork('새벽의 정원');
    final ep = store.addEpisode(w, '#01');
    final cuts = CutDraft(count: 6)
      ..toggleRemoved(['C002'])
      ..toggleShared(['C005', 'C006'])
      ..add('BANK1');
    final due = DateTime(2026, 12, 20, 23, 59);
    register(
      store,
      RegistrationDraft(
        workId: w,
        episodeId: ep,
        partLabel: 'A',
        stages: ['LO', '원화'],
        cuts: cuts,
        dueAt: due,
      ),
    );
    final numbers = store.cuts(ep).map((c) => c.number).toList();
    expect(
      numbers,
      containsAll(['C001', 'C003', 'C004', 'C005', 'C006', 'BANK1']),
    );
    expect(numbers, isNot(contains('C002')));
    final groups = store.partGroups();
    expect(groups.map((g) => g.stageName).toSet(), {'LO', '원화'});
    // Six cuts, the shared pair C005-006 counting once (유저 2026-11-28).
    expect(groups.every((g) => g.total == 5), isTrue);
    expect(groups.every((g) => g.tasks.length == 6), isTrue);
    expect(groups.every((g) => g.dueAt!.isAtSameMomentAs(due)), isTrue);
  });

  test('cuts registered for 作監 take 原画 too: same cuts, new work; only '
      'a cut that has 原画 already clashes (유저 2026-11-29)', () {
    final store = fresh();
    final w = store.createWork('W');
    final ep = store.addEpisode(w, '#01');
    final due = DateTime(2026, 12, 10);
    register(
      store,
      RegistrationDraft(
        workId: w,
        episodeId: ep,
        partLabel: 'A',
        stages: ['LO/작감', '원화/작감'],
        cuts: CutDraft(count: 6),
        dueAt: due,
      ),
    );
    final tasksBefore = store.taskRows().length;
    RegistrationDraft genga(
      CutDraft cuts, {
      String part = 'A',
      DateTime? dueAt,
    }) => RegistrationDraft(
      workId: w,
      episodeId: ep,
      partLabel: part,
      stages: ['원화'],
      cuts: cuts,
      dueAt: dueAt,
    );

    final gengaDue = DateTime(2026, 12, 20);
    final some = genga(CutDraft(start: 2, count: 3), dueAt: gengaDue);
    expect(
      registrationPreview(
        store,
        episodeId: ep,
        cuts: some.cuts,
        stages: some.stages,
      ).values.map((p) => (p as CellReuse).stages),
      [
        ['원화'],
        ['원화'],
        ['원화'],
      ],
    );
    expect(register(store, some).tasks, hasLength(3));
    expect(store.cuts(ep), hasLength(6)); // the same cuts
    expect(store.taskRows().length, tasksBefore + 3);
    final card = store.partGroups().singleWhere((g) => g.stageName == '원화');
    expect(card.tasks.map((t) => t.cutNumber), ['C002', 'C003', 'C004']);
    // The 作監 cards keep their deadline; the new card has none given.
    expect(
      store
          .partGroups()
          .where((g) => g.stageName.endsWith('작감'))
          .map((g) => g.dueAt),
      [due.toUtc(), due.toUtc()],
    );

    // C003-C004 have 原画 now: they clash; C005 takes it; C007 is new.
    final more = genga(CutDraft(start: 3, count: 3)..add('C007'), part: 'B');
    final plan = registrationPreview(
      store,
      episodeId: ep,
      cuts: more.cuts,
      stages: more.stages,
    );
    expect(plan.values.map((p) => p.runtimeType), [
      CellClash,
      CellClash,
      CellReuse,
      CellNew,
    ]);
    // The clashing cells are skipped; the rest is registered.
    final done = register(store, more);
    expect(done.skipped, ['C003', 'C004']);
    expect(done.tasks, hasLength(2));
    expect(store.cuts(ep), hasLength(7));
    // C005 joined A's 原画 card: the card keeps the deadline it had.
    final gengaA = store.partGroups().singleWhere(
      (g) => g.stageName == '원화' && g.partLabel == 'A',
    );
    expect(gengaA.tasks, hasLength(4));
    expect(gengaA.dueAt, gengaDue.toUtc());
    expect(gengaA.kickoffAt, now.toUtc());
    // A reused cut stays in its part; the new one goes to B.
    final parts = {for (final p in store.parts(ep)) p.id: p.label};
    expect({
      for (final c in store.cuts(ep)) c.number: parts[c.partId],
    }, containsPair('C005', 'A'));
    expect({
      for (final c in store.cuts(ep)) c.number: parts[c.partId],
    }, containsPair('C007', 'B'));
  });

  test('names are matched by value, however they were typed', () {
    final store = fresh();
    final w = store.createWork('W');
    final ep = store.addEpisode(w, '#01');
    store.addCut(ep, 'C009');
    RegistrationDraft draft(CutDraft cuts) =>
        RegistrationDraft(workId: w, episodeId: ep, stages: ['LO'], cuts: cuts);
    // '9' is the cut already there: it takes LO, and LO twice is refused.
    final nine = CutDraft(count: 1)..rename('C001', '9');
    expect(register(store, draft(nine)).tasks, hasLength(1));
    expect(store.cuts(ep), hasLength(1));
    final twice = register(store, draft(nine));
    expect(twice.tasks, isEmpty);
    expect(twice.skipped, ['9']);
    // Typed 'c1' and 'c2' still pair as the grid said.
    register(
      store,
      draft(
        CutDraft(count: 3)
          ..rename('C001', 'c1')
          ..rename('C002', 'c2')
          ..toggleShared(['C001', 'C002']),
      ),
    );
    final rows = store.cuts(ep);
    expect(rows.map((c) => c.number), ['C001', 'C002', 'C003', 'C009']);
    expect(rows.first.sharedLabel, 'C001-002');
  });

  test('an existing part label is reused; clashing names change nothing', () {
    final store = fresh();
    final w = store.createWork('별빛 정류장');
    final ep = store.addEpisode(w, '#08');
    register(
      store,
      RegistrationDraft(
        workId: w,
        episodeId: ep,
        partLabel: 'B',
        stages: ['원화'],
        cuts: CutDraft(count: 2),
      ),
    );
    register(
      store,
      RegistrationDraft(
        workId: w,
        episodeId: ep,
        partLabel: 'B',
        stages: ['원화'],
        cuts: CutDraft(start: 3, count: 2),
      ),
    );
    expect(store.parts(ep).length, 1);
    expect(store.partGroups().single.total, 4);
    expect(
      register(
        store,
        RegistrationDraft(
          workId: w,
          episodeId: ep,
          stages: ['원화'],
          cuts: CutDraft(count: 1),
        ),
      ).skipped,
      ['C001'],
    );
    expect(store.cuts(ep).length, 4);
  });

  test('without a part every cut gets the deadline', () {
    final store = fresh();
    final w = store.createWork('별빛 정류장');
    final ep = store.addEpisode(w, '#08');
    final due = DateTime(2026, 12, 1, 23, 59);
    register(
      store,
      RegistrationDraft(
        workId: w,
        episodeId: ep,
        stages: ['원화'],
        cuts: CutDraft(start: 150, count: 3),
        dueAt: due,
      ),
    );
    final g = store.partGroups().single;
    expect(g.total, 3);
    expect(g.dueAt!.isAtSameMomentAs(due), isTrue);
  });

  test('a cut added past the run is its own cell; one inside it is not', () {
    final c = CutDraft(count: 3)
      ..add('C004')
      ..add('C003');
    expect(c.cells, ['C001', 'C002', 'C003', 'C004']);
  });

  test('taking out a mixed pick takes all out; an all-out pick comes back', () {
    final c = CutDraft(count: 3)..toggleRemoved(['C001']);
    c.toggleRemoved(['C001', 'C002']);
    expect(c.removed, {'C001', 'C002'});
    c.toggleRemoved(['C001', 'C002']);
    expect(c.removed, isEmpty);
  });

  test('each stage keeps its own dates; one left out takes the draft\'s', () {
    final store = fresh();
    final w = store.createWork('새벽의 정원');
    final ep = store.addEpisode(w, '#02');
    final loDue = DateTime(2026, 12, 10, 23, 59);
    final gengaDue = DateTime(2026, 12, 20, 23, 59);
    final gengaStart = DateTime(2026, 12, 8);
    for (final part in ['A', null]) {
      register(
        store,
        RegistrationDraft(
          workId: w,
          episodeId: ep,
          partLabel: part,
          stages: ['LO', '원화', '동화'],
          cuts: CutDraft(start: part == null ? 50 : 1, count: 3),
          dueAt: loDue,
          schedules: {
            'LO': (kickoffAt: null, dueAt: loDue),
            '원화': (kickoffAt: gengaStart, dueAt: gengaDue),
          },
        ),
      );
    }
    for (final kind in [GroupKind.part, GroupKind.noPart]) {
      final groups = store.partGroups().where((g) => g.kind == kind);
      DateTime? dueOf(String stage) =>
          groups.firstWhere((g) => g.stageName == stage).dueAt;
      bool same(DateTime? a, DateTime b) => a!.isAtSameMomentAs(b);
      expect(same(dueOf('LO'), loDue), isTrue, reason: '$kind');
      expect(same(dueOf('원화'), gengaDue), isTrue, reason: '$kind');
      expect(same(dueOf('동화'), loDue), isTrue, reason: '$kind: the draft\'s');
      expect(
        same(
          groups.firstWhere((g) => g.stageName == '원화').kickoffAt,
          gengaStart,
        ),
        isTrue,
        reason: '$kind',
      );
    }
  });

  // A number is its value (v20): what is typed — C012, 12 — is one cut;
  // the grid shows it in the notation.
  test('a typed number is its value, shown in the notation', () {
    final d = CutDraft(count: 0)..add('C012');
    final id = d.cells.single;
    expect(d.valueOf(id), '12');
    expect(d.shown(id), 'C012');
    expect(d.clashes({'12'}), {id}, reason: '「12」 again: the same cut');
    final e = CutDraft(count: 0)..add('12');
    expect(e.shown(e.cells.single), 'C012');
    expect(e.clashes({'C012'}), isNotEmpty);
  });
}
