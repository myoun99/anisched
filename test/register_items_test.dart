// The register screen by the checked stages' kind (유저 2026-11-29): the
// cut grid for cut stages; for an item stage (콘티, 캐릭터디자인) its own
// 「등록할 …」 list of names, a line's memo opened under it.
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/ui/cut_add_tools.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'register_view_test.dart' show pumpRegister, tapIn;

Future<void> pickEpisode(WidgetTester t, String number) async {
  await t.tap(find.byKey(const Key('pick-work')));
  await t.pumpAndSettle();
  await t.tap(find.text('별빛 정류장').last);
  await t.pumpAndSettle();
  await t.tap(find.byKey(const Key('pick-episode')));
  await t.pumpAndSettle();
  await t.enterText(find.byKey(const Key('pick-search')), number);
  await t.pumpAndSettle();
  await t.tap(find.byKey(const Key('pick-create')));
  await t.pumpAndSettle();
}

List<TaskRow> tasksOf(CatalogueStore s, String stage) => [
  for (final g in s.partGroups())
    if (g.stageName == stage) ...g.tasks,
];

void main() {
  testWidgets('콘티 alone: no cut grid; one line named for itself; '
      'registered as one item', (t) async {
    final store = await pumpRegister(t, const Size(1280, 900));
    await pickEpisode(t, '#95');
    // 원화 off, 콘티 on.
    await tapIn(t, find.byKey(const Key('role-원화')));
    await tapIn(t, find.byKey(const Key('role-콘티')));
    expect(find.byKey(const Key('reg-sec-cuts')), findsNothing);
    expect(find.byKey(const Key('reg-sec-items-콘티')), findsOneWidget);
    expect(find.text('등록할 콘티'), findsOneWidget);
    expect(find.text('항목'), findsNothing, reason: 'no such word on screen');
    final first = t.widget<TextField>(find.byKey(const Key('item-콘티-0-name')));
    expect(first.controller!.text, '콘티');
    final before = tasksOf(store, '콘티').length;
    await tapIn(t, find.byKey(const Key('register')));
    await t.pump();
    final after = tasksOf(store, '콘티');
    expect(after.length, before + 1);
    expect(after.map((x) => x.itemLabel), contains('콘티'));
  });

  testWidgets('캐릭터디자인: names line by line, a line\'s memo; '
      'with cuts too, one register', (t) async {
    final store = await pumpRegister(t, const Size(1280, 900));
    // The example's own characters stay as they are.
    final before = {for (final x in tasksOf(store, '캐릭터디자인')) x.id};
    await pickEpisode(t, '#94');
    await tapIn(t, find.byKey(const Key('role-캐릭터디자인')));
    // Both kinds checked: the cut grid and the list, one under the other.
    expect(find.byKey(const Key('reg-sec-cuts')), findsOneWidget);
    expect(find.text('등록할 캐릭터디자인'), findsOneWidget);
    // The empty line at the end is the next line's field.
    Finder add(int n) => find.byKey(Key('item-캐릭터디자인-$n-name'));
    for (final (i, n) in ['리코', '유이'].indexed) {
      await t.ensureVisible(add(i));
      await t.enterText(add(i), n);
      await t.pump();
    }
    expect(find.byKey(const Key('item-캐릭터디자인-1')), findsOneWidget);
    // Shut at first; opened, its memo (no rate: 유저 2026-12-01).
    expect(find.byKey(const Key('item-캐릭터디자인-0-memo')), findsNothing);
    await tapIn(t, find.byKey(const Key('item-캐릭터디자인-0-open')));
    expect(find.byKey(const Key('item-캐릭터디자인-0-rate')), findsNothing);
    await t.enterText(find.byKey(const Key('item-캐릭터디자인-0-memo')), '정면');
    await t.pump();
    // ✕ drops a line.
    await t.ensureVisible(add(2));
    await t.enterText(add(2), '하루토');
    await t.pump();
    await tapIn(t, find.byKey(const Key('item-캐릭터디자인-2-drop')));
    expect(find.byKey(const Key('item-캐릭터디자인-2')), findsNothing);
    // Cuts as well.
    await t.enterText(find.byKey(const Key('reg-first')), '1');
    await t.enterText(find.byKey(const Key('reg-last')), '2');
    await t.pump();
    await tapIn(t, find.byKey(const Key('cut-add-range')));

    await tapIn(t, find.byKey(const Key('register')));
    await t.pump();
    final cd = [
      for (final x in tasksOf(store, '캐릭터디자인'))
        if (!before.contains(x.id)) x,
    ];
    expect(cd.map((x) => x.itemLabel).toSet(), {'리코', '유이'});
    final riko = cd.firstWhere((x) => x.itemLabel == '리코');
    expect(riko.note, '정면');
    expect(find.byKey(const Key('registered-snack')), findsOneWidget);
    expect(find.textContaining('캐릭터디자인 2'), findsOneWidget);
    expect(find.textContaining('2 cut'), findsWidgets);
  });

  // A work counted by scene (유저 2026-11-29): the switch in the cuts'
  // head; a list a scene, each from cut 1; picking stays in one scene.
  testWidgets('scenes: S1 and S2 each from cut 1, registered with their '
      'scene; the switch is the work\'s', (t) async {
    final store = await pumpRegister(t, const Size(1280, 900));
    await pickEpisode(t, '#93');
    expect(find.byKey(const Key('scene-S1')), findsNothing);
    await tapIn(t, find.byKey(const Key('scene-switch')));
    expect(find.byKey(const Key('scene-S1')), findsOneWidget);
    Finder inScene(String s, String key) => find.descendant(
      of: find.byKey(Key('scene-$s')),
      matching: find.byKey(Key(key)),
    );
    Future<void> range(String s, int a, int b) async {
      await t.enterText(inScene(s, 'reg-first'), '$a');
      await t.enterText(inScene(s, 'reg-last'), '$b');
      await t.pump();
      await tapIn(t, inScene(s, 'cut-add-range'));
    }

    await range('S1', 1, 3);
    await tapIn(t, find.byKey(const Key('scene-add')));
    expect(find.byKey(const Key('scene-S2')), findsOneWidget);
    await range('S2', 1, 2);
    expect(find.byKey(const Key('cell-S1-C001')), findsOneWidget);
    expect(find.byKey(const Key('cell-S2-C001')), findsOneWidget);
    // Picking in S2 drops what was picked in S1.
    await tapIn(t, find.byKey(const Key('cell-S1-C001')));
    await tapIn(t, find.byKey(const Key('cell-S2-C002')));
    bool picked(String k) =>
        t.widget<PlannedCutBlock>(find.byKey(Key(k))).picked;
    expect(picked('cell-S2-C002'), isTrue);
    expect(picked('cell-S1-C001'), isFalse);
    await tapIn(t, find.byKey(const Key('cut-clear')));

    await tapIn(t, find.byKey(const Key('register')));
    await t.pump();
    final work = store.works().firstWhere((w) => w.title == '별빛 정류장');
    expect(store.workUsesScenes(work.id), isTrue);
    final ep = store.episodes(work.id).firstWhere((e) => e.number == '#93');
    final cuts = store.cuts(ep.id);
    expect(cuts, hasLength(5));
    // Stored as values (S1 → 1), shown `S1 C001`.
    expect({
      for (final c in cuts) (c.scene, c.number),
    }, containsAll([('1', 'C001'), ('1', 'C003'), ('2', 'C002')]));
    expect(find.textContaining('5 cut'), findsWidgets);
  });
}
