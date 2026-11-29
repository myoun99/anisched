import 'package:anisched/src/controllers/registration.dart';
import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/schema.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

/// Work that is not per cut (유저 2026-11-29): the named items of a stage
/// in an episode — 콘티 (one or more), the characters of 캐릭터디자인.
void main() {
  final now = DateTime(2026, 11, 29, 14);

  test('콘티 and 캐릭터디자인 are item stages; the rest per cut', () {
    final store = CatalogueStore(openAppDatabase(':memory:'));
    final w = store.createWork('W');
    final kinds = store.stageKinds(w);
    String kindOf(String name) =>
        kinds[store.stages(w).firstWhere((s) => s.name == name).id]!.name;
    expect(
      (kindOf('콘티'), kindOf('캐릭터디자인'), kindOf('LO')),
      ('item', 'item', 'cut'),
    );
    final bg = store.addStage(w, 'BG 설정');
    expect(store.stageKinds(w)[bg], StageKind.cut);
    store.setStageKind(bg, StageKind.item);
    expect(store.stageKinds(w)[bg], StageKind.item);
  });

  test('characters registered as items make one card of the episode × '
      'stage; a name with work already is skipped', () {
    final db = openAppDatabase(':memory:');
    addTearDown(db.close);
    final store = CatalogueStore(db, clock: () => now);
    final w = store.createWork('W');
    final ep = store.addEpisode(w, '#01');
    final due = DateTime(2026, 12, 5);
    ItemDraft draft(List<String> labels) => ItemDraft(
      workId: w,
      episodeId: ep,
      stage: '캐릭터디자인',
      items: [for (final l in labels) ItemEntry(l)],
      dueAt: due,
    );

    var done = registerItems(store, draft(['주인공', ' 히로인 ', '', '주인공']));
    expect(done.tasks, hasLength(2));
    expect(done.skipped, ['주인공']); // twice in the list
    final cd = store.stages(w).firstWhere((s) => s.name == '캐릭터디자인').id;
    var card = store.partGroups().single;
    expect(card.kind, GroupKind.items);
    expect(card.key, 'items:$ep:$cd');
    expect(card.itemLabels, ['주인공', '히로인']);
    expect((card.total, card.toSubmit), (2, 2));
    expect(card.dueAt, due.toUtc());
    expect(card.kickoffAt, now.toUtc());

    done = registerItems(store, draft(['히로인', '악당']));
    expect(done.skipped, ['히로인']);
    card = store.partGroups().single;
    expect(card.itemLabels, ['주인공', '히로인', '악당']);
    store.setStatus(card.tasks.first.id, TaskStatus.submitted);
    expect(store.partGroups().single.handed, 1);

    // The card goes with its last work, and its items with it.
    store.deleteTasks([for (final t in card.tasks) t.id]);
    expect(store.items(ep, cd), isEmpty);
    expect(store.partGroups(), isEmpty);
  });

  test('each item takes its own rate and memo from the register screen', () {
    final db = openAppDatabase(':memory:');
    addTearDown(db.close);
    final store = CatalogueStore(db, clock: () => now);
    final w = store.createWork('W');
    final ep = store.addEpisode(w, '#01');
    final conte = store.stages(w).firstWhere((s) => s.name == '콘티').id;
    store.setEpisodeRate(ep, conte, const Rate(RateUnit.fixed, 50000));
    registerItems(
      store,
      ItemDraft(
        workId: w,
        episodeId: ep,
        stage: '콘티',
        items: const [
          ItemEntry('A파트', rate: Rate(RateUnit.fixed, 80000), memo: '1~120'),
          ItemEntry('B파트'),
        ],
      ),
    );
    final tasks = store.partGroups().single.tasks;
    expect(tasks.map((t) => (t.itemLabel, t.pay, t.note)), [
      ('A파트', 80000, '1~120'),
      ('B파트', 50000, null),
    ]);
  });

  test('v25: storyboards become items of their stage; their cards, pins, '
      'order and plans move to the episode × stage', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    migrate(db, steps: migrations.where((m) => m.version <= 24).toList());
    for (final sql in [
      "INSERT INTO works (title, currency, created_at) VALUES ('W', 'JPY', 0)",
      'INSERT INTO work_stages (work_id, name, position) VALUES '
          "(1, '콘티', 0), (1, '콘티/감독', 1), (1, 'LO', 2)",
      "INSERT INTO episodes (work_id, number, sort_key) VALUES (1, '1', '')",
      "INSERT INTO storyboards (episode_id, label) VALUES (1, 'A파트'), "
          "(1, 'B파트')",
      '''
INSERT INTO tasks (id, stage_id, storyboard_id) VALUES
  (1, 1, 1), (2, 1, 2), (3, 2, 1)''',
      "INSERT INTO lane_pins VALUES ('storyboard:1', 2), ('storyboard:2', 3)",
      "INSERT INTO group_order VALUES ('storyboard:2', 4), ('storyboard:1', 7)",
      'INSERT INTO plan_spans (task_id, start_at, end_at) VALUES (1, 10, 20)',
    ]) {
      db.execute(sql);
    }

    migrate(db);

    expect(
      db
          .select(
            'SELECT id, episode_id, stage_id, label FROM items ORDER BY id',
          )
          .map((r) => r.values),
      [
        [1, 1, 1, 'A파트'],
        [2, 1, 1, 'B파트'],
        [3, 1, 2, 'A파트'], // A's 콘티/감독 work: an item of its own
      ],
    );
    expect(
      db.select('SELECT item_id FROM tasks ORDER BY id').map((r) => r.values),
      [
        [1],
        [2],
        [3],
      ],
    );
    expect(
      db
          .select('SELECT name, kind FROM work_stages ORDER BY id')
          .map((r) => r['kind']),
      ['item', 'item', 'cut'],
    );
    expect(
      db
          .select('SELECT group_key, lane FROM lane_pins ORDER BY group_key')
          .map((r) => r.values),
      [
        ['items:1:1', 2], // the first storyboard's pin
      ],
    );
    expect(
      db
          .select('SELECT group_key, position FROM group_order')
          .map((r) => r.values)
          .toSet(),
      {
        ['items:1:1', 4], // the earlier place
      },
    );
    expect(
      db
          .select(
            'SELECT part_id, episode_id, stage_id, task_id FROM plan_spans',
          )
          .map((r) => r.values),
      [
        [null, 1, 1, null],
      ],
    );
    // And the store reads it: one 콘티 card with both parts.
    final store = CatalogueStore(db);
    final conte = store.partGroups().firstWhere((g) => g.stageId == 1);
    expect(conte.itemLabels, ['A파트', 'B파트']);
    expect(conte.planSpans, hasLength(1));
  });
}
