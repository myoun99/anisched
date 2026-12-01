import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

/// 유저 2026-12-01: a work's own stage list is edited from its line's ⚙
/// (12); the register's stage checks are the picked work's stages and
/// the roles' (11).
final now = DateTime(2026, 11, 27, 14);

Future<CatalogueStore> pumpRegister(WidgetTester t) async {
  t.view.physicalSize = const Size(1280, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final store = sampleCatalogue(now);
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: AppShell(
        initialView: AppView.register,
        reader: SyncCatalogueReader(store),
        store: store,
        clock: () => now,
      ),
    ),
  );
  await t.pumpAndSettle();
  return store;
}

void main() {
  testWidgets('⚙ on a work\'s line: its stages renamed, added, ordered, '
      'given a kind, taken out', (t) async {
    final store = await pumpRegister(t);
    final work = store.works().firstWhere((w) => w.title == '별빛 정류장');
    List<String> names() => [for (final s in store.stages(work.id)) s.name];
    final before = names();
    await t.tap(find.byKey(const Key('pick-work')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(Key('work-settings-${work.id}')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('work-stages')), findsOneWidget);
    expect(find.text('이 작품의 공정'), findsOneWidget);
    final id = 'work-${work.id}';
    final n = before.length;

    // Added on the empty line, with Enter.
    await t.enterText(find.byKey(Key('item-$id-$n-name')), '촬영');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(names(), [...before, '촬영']);

    // Renamed in place.
    await t.enterText(find.byKey(Key('item-$id-$n-name')), '촬영 체크');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(names().last, '촬영 체크');

    // Its kind: a list of names.
    final added = store.stages(work.id).last.id;
    expect(store.stageKinds(work.id)[added], StageKind.cut);
    await t.ensureVisible(find.byKey(Key('work-stage-kind-$added')));
    await t.tap(find.byKey(Key('work-stage-kind-$added')));
    await t.pumpAndSettle();
    expect(store.stageKinds(work.id)[added], StageKind.item);

    // Dragged up two lines.
    final from = t.getCenter(find.byKey(Key('item-$id-$n-grip')));
    final to = t.getCenter(find.byKey(Key('item-$id-${n - 2}-grip')));
    final g = await t.startGesture(from);
    await t.pump(const Duration(milliseconds: 50));
    for (var i = 1; i <= 8; i++) {
      await g.moveTo(from + (to - from) * (i / 8) - const Offset(0, 20));
      await t.pump(const Duration(milliseconds: 20));
    }
    await g.up();
    await t.pumpAndSettle();
    expect(names(), [...before.take(n - 2), '촬영 체크', ...before.skip(n - 2)]);

    // Taken out: never had work, so deleted for good — as ✕ says.
    expect(
      t.widget<IconButton>(find.byKey(Key('item-$id-${n - 2}-drop'))).tooltip,
      '지우기 (작업 없음)',
    );
    await t.tap(find.byKey(Key('item-$id-${n - 2}-drop')));
    await t.pumpAndSettle();
    expect(names(), before);
    expect(find.byKey(const Key('stage-hidden')), findsNothing);
    expect(
      store.db.select('SELECT 1 FROM work_stages WHERE name = ?;', ['촬영 체크']),
      isEmpty,
    );

    // A name it already has: refused, and said.
    await t.enterText(find.byKey(Key('item-$id-1-name')), before.first);
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(names(), before);
    expect(find.byKey(Key('item-$id-1-error')), findsOneWidget);
    expect(find.text('이미 있는 이름이거나 빈 이름입니다'), findsOneWidget);

    // One with work: hidden instead, and said.
    final used = store
        .stages(work.id)
        .firstWhere(
          (s) => store.db.select('SELECT 1 FROM tasks WHERE stage_id = ?;', [
            s.id,
          ]).isNotEmpty,
        );
    final at = names().indexOf(used.name);
    await t.ensureVisible(find.byKey(Key('item-$id-$at-drop')));
    String tip(int i) =>
        t.widget<IconButton>(find.byKey(Key('item-$id-$i-drop'))).tooltip!;
    expect(tip(at), '숨기기 (작업은 남음)');
    await t.tap(find.byKey(Key('item-$id-$at-drop')));
    await t.pumpAndSettle();
    expect(names(), isNot(contains(used.name)));
    expect(find.byKey(const Key('stage-hidden')), findsOneWidget);
    expect(
      store.db.select('SELECT archived_at FROM work_stages WHERE id = ?;', [
        used.id,
      ]).single['archived_at'],
      isNotNull,
    );
    await t.tap(find.byKey(const Key('work-stages-done')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('work-stages')), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('the stage checks: the roles\' alone, then with the picked '
      'work\'s own', (t) async {
    final store = await pumpRegister(t);
    final work = store.works().firstWhere((w) => w.title == '별빛 정류장');
    final own = store.addStage(work.id, '촬영');
    final roleStages = {for (final r in store.roles()) ...r.stages};
    expect(roleStages.contains('촬영'), isFalse);
    // Every stage shown, not only the checked ones.
    await t.tap(find.byKey(const Key('fold-stages')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('stage-촬영')), findsNothing);
    await t.tap(find.byKey(const Key('pick-work')));
    await t.pumpAndSettle();
    await t.tap(find.text('별빛 정류장').last);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('stage-촬영')), findsOneWidget);
    expect(own, isPositive);
  });

  testWidgets('the last role cannot be deleted', (t) async {
    t.view.physicalSize = const Size(412, 915);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = sampleCatalogue(now);
    final roles = store.roles();
    for (final r in roles.skip(1)) {
      store.deleteRole(r.id);
    }
    final last = roles.first.id;
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AppShell(
          initialView: AppView.settings,
          reader: SyncCatalogueReader(store),
          store: store,
          clock: () => now,
        ),
      ),
    );
    await t.pumpAndSettle();
    final bin = find.descendant(
      of: find.byKey(Key('roles-line-$last')),
      matching: find.byKey(Key('preset-delete-$last')),
    );
    await t.ensureVisible(bin);
    expect(t.widget<IconButton>(bin).onPressed, isNull);
    expect(
      find
          .ancestor(of: bin, matching: find.byType(Tooltip))
          .evaluate()
          .any((e) => (e.widget as Tooltip).message == '하나는 남겨 둡니다'),
      isTrue,
    );
  });

  testWidgets('a stage with items but no task: ✕ says it hides', (t) async {
    final store = await pumpRegister(t);
    final work = store.works().firstWhere((w) => w.title == '별빛 정류장');
    final stage = store.addStage(work.id, '설정');
    final episode = store.episodes(work.id).first.id;
    store.addItem(episode, stage, '리코');
    expect(
      store.db.select('SELECT 1 FROM tasks WHERE stage_id = ?;', [stage]),
      isEmpty,
    );
    await t.tap(find.byKey(const Key('pick-work')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(Key('work-settings-${work.id}')));
    await t.pumpAndSettle();
    final at = store.stages(work.id).indexWhere((s) => s.id == stage);
    final drop = find.byKey(Key('item-work-${work.id}-$at-drop'));
    await t.ensureVisible(drop);
    expect(t.widget<IconButton>(drop).tooltip, '숨기기 (작업은 남음)');
  });
}
