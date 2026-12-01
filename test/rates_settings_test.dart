import 'package:anisched/src/controllers/registration.dart';
import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:flutter_test/flutter_test.dart';

/// 유저 2026-12-01: the cut rate on the registration line and on the
/// card; a work's own settings in one place; presets and roles edited
/// on screen.
void main() {
  late AppDatabase db;
  late CatalogueStore store;
  late int work;
  late int episode;

  const lo = Rate(RateUnit.fixed, 3000);
  const genga = Rate(RateUnit.perSecond, 10000);

  setUp(() {
    db = openAppDatabase(':memory:');
    store = CatalogueStore(db, clock: () => DateTime(2026, 12, 1, 9));
    work = store.createWork('W');
    episode = store.addEpisode(work, '1');
  });

  tearDown(() => db.close());

  RegistrationDraft draft(
    String part,
    int start, {
    List<String> stages = const ['LO'],
    Map<String, Rate> rates = const {},
  }) => RegistrationDraft(
    workId: work,
    episodeId: episode,
    partLabel: part,
    stages: stages,
    cuts: CutDraft(start: start, count: 2),
    rates: rates,
  );

  group('the rate', () {
    test('typed when registering, it is the episode\'s for the stage: the '
        'rows and the card carry it, and the pay follows', () {
      register(
        store,
        draft('A', 1, stages: ['LO', '원화'], rates: {'LO': lo, '원화': genga}),
      );
      expect(store.episodeRates(episode), {'LO': lo, '원화': genga});
      final cards = {for (final g in store.partGroups()) g.stageName: g};
      expect((cards['LO']!.rate, cards['원화']!.rate), (lo, genga));
      expect(cards['LO']!.pay, 6000);
      final row = cards['LO']!.tasks.first;
      expect(
        (row.episodeRate, row.ownRate, row.rate, row.pay),
        (lo, null, lo, 3000),
      );
      // Per second with no length yet: no pay, the rate is there.
      expect(cards['원화']!.tasks.first.pay, isNull);
    });

    test('a stage with no rate typed keeps the one it has; another part of '
        'the episode shares it', () {
      register(store, draft('A', 1, rates: {'LO': lo}));
      register(store, draft('B', 10));
      final cards = {for (final g in store.partGroups()) g.partLabel: g};
      expect((cards['A']!.rate, cards['B']!.rate), (lo, lo));
      // Typed again for part B: it is the episode's, so part A follows.
      const more = Rate(RateUnit.fixed, 3500);
      register(store, draft('C', 20, rates: {'LO': more}));
      expect(store.partGroups().map((g) => g.rate).toSet(), {
        more,
      }, reason: 'one rate per episode × stage');
    });

    test('set on the card, cleared, and one cut\'s own over it', () {
      register(store, draft('A', 1));
      final card = store.partGroups().single;
      expect(card.rate, isNull);
      expect(card.tasks.first.pay, isNull);
      store.setEpisodeRate(card.episodeId, card.stageId, lo);
      expect(store.partGroups().single.rate, lo);
      final one = card.tasks.first.id;
      store.setTaskRate(one, const Rate(RateUnit.fixed, 5000));
      final rows = store.partGroups().single.tasks;
      expect(rows.map((t) => (t.rate!.amount, t.pay)), [
        (5000, 5000),
        (3000, 3000),
      ]);
      expect(rows.first.ownRate, const Rate(RateUnit.fixed, 5000));
      store.setEpisodeRate(card.episodeId, card.stageId, null);
      expect(store.partGroups().single.rate, isNull);
      expect(store.episodeRates(episode), isEmpty);
      expect(store.partGroups().single.tasks.map((t) => t.pay), [5000, null]);
      store.setTaskRate(one, null);
      expect(store.partGroups().single.pay, 0);
    });

    test('an amount below zero is not a rate', () {
      register(store, draft('A', 1));
      const bad = Rate(RateUnit.fixed, -1);
      final card = store.partGroups().single;
      expect(
        () => store.setEpisodeRate(card.episodeId, card.stageId, bad),
        throwsArgumentError,
      );
      expect(
        () => store.setTaskRate(card.tasks.first.id, bad),
        throwsArgumentError,
      );
      expect(
        () => register(store, draft('B', 10, rates: {'LO': bad})),
        throwsArgumentError,
      );
      // The registration that threw left nothing behind.
      expect(store.partGroups().map((g) => g.partLabel), ['A']);
      expect(store.parts(episode).map((p) => p.label), ['A']);
    });

    test('registering with its rates is one undo step', () async {
      final history = UndoHistory.attach(db);
      addTearDown(history.detach);
      await Future<void>.value();
      register(store, draft('A', 1, rates: {'LO': lo}));
      await Future<void>.value();
      expect(store.episodeRates(episode), {'LO': lo});
      expect(history.undo(), isTrue);
      expect(store.episodeRates(episode), isEmpty);
      expect(store.partGroups(), isEmpty);
      expect(history.canUndo, isFalse);
    });
  });

  group('a work\'s settings', () {
    test('read together, written one at a time', () {
      expect(store.workSettings(work), (
        currency: 'JPY',
        defaultRateUnit: RateUnit.fixed,
        ownRounding: null,
        rounding: store.settings.secondsRounding,
      ));
      store
        ..setWorkCurrency(work, 'KRW')
        ..setWorkDefaultRateUnit(work, RateUnit.perSecond)
        ..setWorkRounding(work, SecondsRounding.up);
      expect(store.workSettings(work), (
        currency: 'KRW',
        defaultRateUnit: RateUnit.perSecond,
        ownRounding: SecondsRounding.up,
        rounding: SecondsRounding.up,
      ));
      // The pickers' rows carry the same.
      final row = store.works().firstWhere((w) => w.id == work);
      expect(
        (row.currency, row.defaultRateUnit, row.rounding),
        ('KRW', RateUnit.perSecond, SecondsRounding.up),
      );
      expect(store.searchWorks('W').single.rounding, SecondsRounding.up);
      // Back to the document's rounding.
      store
        ..settings.secondsRounding = SecondsRounding.down
        ..setWorkRounding(work, null);
      final s = store.workSettings(work);
      expect((s.ownRounding, s.rounding), (null, SecondsRounding.down));
    });

    test('a currency is a three-letter code in capitals', () {
      for (final bad in ['', 'won', 'KR', 'KRWW', 'K₩N', ' JPY']) {
        expect(
          () => store.setWorkCurrency(work, bad),
          throwsArgumentError,
          reason: '"$bad"',
        );
      }
      expect(store.workSettings(work).currency, 'JPY');
    });
  });

  group('presets and roles', () {
    test('a preset comes with its stages; a new work copies them', () {
      final basic = store.presets().single;
      expect((basic.isDefault, basic.seedKey), (true, 'basic'));
      expect(basic.stages, defaultStageNames);
      final id = store.createPreset('작감용', ['LO/작감', '원화/작감']);
      store.setPresetStages(id, ['원화/작감', 'LO/작감', '리테이크']);
      final mine = store.presets().firstWhere((p) => p.id == id);
      expect(mine.stages, ['원화/작감', 'LO/작감', '리테이크']);
      final w = store.createWork('X', presetId: id);
      expect(store.stages(w).map((s) => s.name), mine.stages);
      // Editing the preset afterwards leaves the work as it was made.
      store.setPresetStages(id, ['LO/작감']);
      expect(store.stages(w), hasLength(3));
    });

    test('the default preset cannot go; another made the default can '
        'replace it; a renamed seed is the user\'s from then on', () {
      final basic = store.presets().single.id;
      expect(() => store.deletePreset(basic), throwsStateError);
      final other = store.createPreset('B', ['LO']);
      store.setDefaultPreset(other);
      expect(store.presets().first.id, other);
      store.deletePreset(basic);
      expect(store.presets().map((p) => p.name), ['B']);
      expect(() => store.setDefaultPreset(999), throwsArgumentError);
      expect(store.presets().single.isDefault, isTrue, reason: 'rolled back');
    });

    test('a role is a named set of stage names: edited, renamed (the seed '
        'key goes), deleted — works and their tasks are untouched', () {
      final seeded = store.roles();
      expect(seeded, isNotEmpty);
      expect(seeded.every((r) => r.seedKey != null), isTrue);
      final first = seeded.first;
      store.renameRole(first.id, '내 담당');
      final renamed = store.roles().first;
      expect(
        (renamed.id, renamed.name, renamed.seedKey),
        (first.id, '내 담당', null),
      );
      expect(renamed.stages, first.stages);
      store.setRoleStages(first.id, ['LO', 'LO', '원화']);
      expect(store.roles().firstWhere((r) => r.id == first.id).stages, [
        'LO',
        '원화',
      ], reason: 'once each');
      // The order is the user's: every role, once each.
      final ids = store.roles().map((r) => r.id).toList();
      store.reorderRoles(ids.reversed.toList());
      expect(store.roles().map((r) => r.id), ids.reversed);
      expect(
        () => store.reorderRoles(ids.skip(1).toList()),
        throwsArgumentError,
      );
      expect(() => store.reorderRoles([...ids, 999]), throwsArgumentError);
      expect(
        () => store.reorderRoles([ids.first, ...ids.skip(1), ids.first]),
        throwsArgumentError,
      );
      expect(store.roles().map((r) => r.id), ids.reversed, reason: 'kept');
      register(store, draft('A', 1));
      store.deleteRole(first.id);
      expect(store.roles().map((r) => r.id), isNot(contains(first.id)));
      expect(store.partGroups().single.total, 2);
      expect(store.stages(work).map((s) => s.name), contains('LO'));
    });
  });

  test('the reader answers the same', () async {
    register(store, draft('A', 1, rates: {'LO': lo}));
    final reader = SyncCatalogueReader(store);
    expect(await reader.workSettings(work), store.workSettings(work));
    expect(await reader.episodeRates(episode), {'LO': lo});
    final presets = await reader.presets();
    expect(presets.map((p) => (p.id, p.name, p.isDefault)), [(1, '기본', true)]);
    expect(presets.single.stages, store.presets().single.stages);
    expect((await reader.partGroups()).single.rate, lo);
  });
}
