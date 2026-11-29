import 'package:anisched/src/controllers/registration.dart';
import 'package:anisched/src/models/cut_numbers.dart';
import 'package:anisched/src/models/number_style.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

/// Scenes (신, 유저 2026-11-29): a work that numbers cuts by scene — every
/// scene from C001 again; `S1 C001` and `S2 C001` are two cuts.
void main() {
  const c3 = (prefix: 'C', digits: 3);

  test('a scene is stored as its value and read before the cut', () {
    expect(
      [storedScene('S1'), storedScene(' s01 '), storedScene('12a')],
      ['1', '1', '12A'],
    );
    expect((storedScene(null), storedScene('  ')), (null, null));
    expect(cutShown('1', '1', c3), 'S1 C001');
    expect(cutShown(null, '1', c3), 'C001');
    // By scene, then by number.
    final keys = [
      cutSortKeyIn('2', '1'),
      cutSortKeyIn('1', '10'),
      cutSortKeyIn('1', '2'),
    ]..sort();
    expect(keys, [
      cutSortKeyIn('1', '2'),
      cutSortKeyIn('1', '10'),
      cutSortKeyIn('2', '1'),
    ]);
    // Runs and shared pairs read within a scene.
    expect(
      formatCutNumbers(['S1 C001', 'S1 C002', 'S1 C003', 'S2 C001']),
      'S1 C001~S1 C003, S2 C001',
    );
    expect(sharedCutNumber('S1 C004', 'S1 C005'), 'S1 C004-005');
  });

  group('a work with scenes', () {
    late Database db;
    late CatalogueStore store;
    late int w;
    late int ep;
    setUp(() {
      db = openAppDatabase(':memory:');
      store = CatalogueStore(db, clock: () => DateTime(2026, 11, 29, 14));
      w = store.createWork('W');
      ep = store.addEpisode(w, '#01');
    });
    tearDown(() => db.close());

    RegistrationDraft block(String scene, int count, List<String> stages) =>
        RegistrationDraft(
          workId: w,
          episodeId: ep,
          partLabel: 'A',
          stages: stages,
          cuts: CutDraft(count: count, scene: scene),
        );

    test('is set once for the work', () {
      expect(store.workUsesScenes(w), isFalse);
      store.setWorkUsesScenes(w, true);
      expect(store.workUsesScenes(w), isTrue);
    });

    test('registers each scene from C001; a cut is its scene and number', () {
      store.setWorkUsesScenes(w, true);
      register(store, block('S1', 3, ['LO']));
      register(store, block('S2', 2, ['LO']));
      expect(store.cuts(ep), hasLength(5));
      final lo = store.partGroups().single;
      expect(lo.tasks.map((t) => t.cutNumber), [
        'S1 C001',
        'S1 C002',
        'S1 C003',
        'S2 C001',
        'S2 C002',
      ]);
      expect(lo.cutsLabel, 'S1 C001~S1 C003, S2 C001, S2 C002');

      // S2's C002 has LO: skipped; S1's C002 takes 원화 — the same cut.
      final plan = registrationPreview(
        store,
        episodeId: ep,
        cuts: CutDraft(start: 2, count: 1, scene: 'S2'),
        stages: ['LO'],
      );
      expect(plan.values.single, isA<CellClash>());
      final done = register(store, block('S1', 2, ['원화']));
      expect(done.tasks, hasLength(2));
      expect(store.cuts(ep), hasLength(5));
      // The same number in another scene is a new cut.
      register(store, block('S3', 1, ['LO']));
      expect(store.cuts(ep), hasLength(6));
    });

    test('the file keeps one live cut per scene and number', () {
      store.addCut(ep, 'C001', scene: 'S1');
      store.addCut(ep, 'C001', scene: 'S2');
      expect(
        () => store.addCut(ep, 'C001', scene: 's01'),
        throwsA(isA<SqliteException>()),
      );
      expect(store.cuts(ep).map((c) => c.scene), ['1', '2']);
      expect(store.removeCuts(ep, ['C001'], scene: 'S2'), isEmpty);
      expect(store.cuts(ep).map((c) => c.scene), ['1']);
      // The archive names the cut with its scene.
      expect(store.archived().single.label, '#01 S2 C001');
    });
  });
}
