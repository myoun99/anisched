import 'package:anisched/src/controllers/registration.dart';
import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:flutter_test/flutter_test.dart';

/// 유저 2026-12-01: presets and roles edited on screen; registering is
/// one write.
void main() {
  late AppDatabase db;
  late CatalogueStore store;
  late int work;
  late int episode;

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
  }) => RegistrationDraft(
    workId: work,
    episodeId: episode,
    partLabel: part,
    stages: stages,
    cuts: CutDraft(start: start, count: 2),
  );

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

  test('registering is one undo step', () async {
    final history = UndoHistory.attach(db);
    addTearDown(history.detach);
    await Future<void>.value();
    register(store, draft('A', 1));
    await Future<void>.value();
    expect(store.partGroups().single.total, 2);
    expect(history.undo(), isTrue);
    expect(store.partGroups(), isEmpty);
    expect(store.parts(episode), isEmpty);
    expect(history.canUndo, isFalse);
  });

  test('a registration that throws leaves nothing behind', () {
    register(store, draft('A', 1));
    // The blank stage name fails after part B and its cuts are made.
    expect(
      () => register(store, draft('B', 10, stages: const ['LO', ' '])),
      throwsArgumentError,
    );
    expect(store.parts(episode).map((p) => p.label), ['A']);
    expect(store.cuts(episode), hasLength(2));
  });

  test('the reader answers the same', () async {
    final reader = SyncCatalogueReader(store);
    final presets = await reader.presets();
    expect(presets.map((p) => (p.id, p.name, p.isDefault)), [(1, '기본', true)]);
    expect(presets.single.stages, store.presets().single.stages);
  });
}
