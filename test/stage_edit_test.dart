import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:flutter_test/flutter_test.dart';

/// 유저 2026-12-01: a work's stages are edited on screen; the last role
/// cannot go.
void main() {
  late AppDatabase db;
  late CatalogueStore store;
  late int work;

  setUp(() {
    db = openAppDatabase(':memory:');
    store = CatalogueStore(db, clock: () => DateTime(2026, 12, 1, 9));
    work = store.createWork('W');
  });

  tearDown(() => db.close());

  List<String> names() => [for (final s in store.stages(work)) s.name];
  int stage(String name) =>
      store.stages(work).firstWhere((s) => s.name == name).id;

  group('a stage name', () {
    test('is trimmed, not blank, and once per work', () {
      final id = store.addStage(work, '  BG 설정 ');
      expect(names().last, 'BG 설정');
      for (final bad in ['', '   ', 'LO', ' LO ']) {
        expect(
          () => store.addStage(work, bad),
          throwsArgumentError,
          reason: '"$bad"',
        );
        expect(
          () => store.renameStage(id, bad),
          throwsArgumentError,
          reason: '"$bad"',
        );
      }
      // Its own name again is no clash; another work may share it.
      store.renameStage(id, 'BG 설정 ');
      expect(names().last, 'BG 설정');
      final other = store.createWork('X');
      store.addStage(other, 'BG 설정');
      expect(names().where((n) => n == 'LO'), hasLength(1));
    });

    test('a hidden stage frees its name; brought back, it must not clash', () {
      final end = store.addStage(work, '동화 체크');
      store.archive(ArchiveKind.stage, end);
      final again = store.addStage(work, '동화 체크');
      expect(() => store.restore(ArchiveKind.stage, end), throwsStateError);
      store.renameStage(again, '동화 체크 2');
      store.restore(ArchiveKind.stage, end);
      expect(names(), containsAll(['동화 체크', '동화 체크 2']));
    });

    test('renaming keeps the stage\'s work; roles are left as they are', () {
      final ep = store.addEpisode(work, '1');
      store.addTask(stage('LO'), cutId: store.addCut(ep, '1'));
      final role = store.roles().firstWhere((r) => r.stages.contains('LO'));
      store.renameStage(stage('LO'), '레이아웃');
      expect(store.partGroups().single.stageName, '레이아웃');
      expect(
        store.roles().firstWhere((r) => r.id == role.id).stages,
        contains('LO'),
      );
    });
  });

  group('deleting a stage', () {
    test('one that never had work goes, with its rates and dates', () async {
      final history = UndoHistory.attach(db);
      addTearDown(history.detach);
      final ep = store.addEpisode(work, '1');
      final part = store.addPart(ep, 'A');
      final bg = store.addStage(work, 'BG');
      store
        ..setEpisodeRate(ep, bg, const Rate(RateUnit.fixed, 100))
        ..setPartDue(part, bg, DateTime(2026, 12, 9))
        ..setPartKickoff(part, bg, DateTime(2026, 12, 2))
        ..pinLane('part:$part:$bg', 1);
      await Future<void>.value();
      store.deleteStage(bg);
      await Future<void>.value();
      expect(names(), isNot(contains('BG')));
      for (final table in [
        'episode_rates',
        'part_stage_dues',
        'part_stage_kickoffs',
        'due_revisions',
      ]) {
        expect(
          db.select('SELECT 1 FROM $table WHERE stage_id = ?;', [bg]),
          isEmpty,
          reason: table,
        );
      }
      expect(
        db.select('SELECT 1 FROM lane_pins WHERE group_key = ?;', [
          'part:$part:$bg',
        ]),
        isEmpty,
      );
      expect(history.undo(), isTrue);
      expect(names(), contains('BG'));
      expect(store.episodeRates(ep), {'BG': const Rate(RateUnit.fixed, 100)});
      // An id that is gone, again: nothing.
      store
        ..deleteStage(999)
        ..renameStage(999, 'x');
    });

    test('one with work (a put-away task, an item) cannot — it is hidden', () {
      final ep = store.addEpisode(work, '1');
      final lo = stage('LO');
      final task = store.addTask(lo, cutId: store.addCut(ep, '1'));
      store.archiveTasks([task]);
      expect(() => store.deleteStage(lo), throwsStateError);
      final conte = stage('콘티');
      store.addItem(ep, conte, 'A파트 콘티');
      expect(() => store.deleteStage(conte), throwsStateError);
      expect(names(), containsAll(['LO', '콘티']));
      // The screen asks the same rule before it offers delete or hide.
      expect(store.stagesWithWork(work), {lo, conte});
      final free = stage('원화');
      store.deleteStage(free);
      expect(names(), isNot(contains('원화')));
      store.archive(ArchiveKind.stage, lo);
      expect(store.stagesWithWork(work), {lo, conte}, reason: 'hidden too');
      expect(names(), isNot(contains('LO')));
    });
  });

  test('the last role cannot be deleted', () {
    final roles = store.roles();
    for (final r in roles.skip(1)) {
      store.deleteRole(r.id);
    }
    expect(store.roles(), hasLength(1));
    expect(() => store.deleteRole(roles.first.id), throwsStateError);
    expect(store.roles(), hasLength(1));
    store.deleteRole(999); // gone already: nothing
    final next = store.createRole('B', ['LO']);
    store.deleteRole(roles.first.id);
    expect(store.roles().single.id, next);
  });

  test('the reader has what the stage screen shows', () async {
    store.setStageKind(stage('LO'), StageKind.item);
    final reader = SyncCatalogueReader(store);
    expect(await reader.stages(work), store.stages(work));
    expect(await reader.stageKinds(work), store.stageKinds(work));
    final ep = store.addEpisode(work, '1');
    store.addTask(stage('원화'), cutId: store.addCut(ep, '1'));
    expect(await reader.stagesWithWork(work), {stage('원화')});
    expect(await reader.stagesWithWork(work), store.stagesWithWork(work));
  });
}
