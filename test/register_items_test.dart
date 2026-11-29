// The register screen by the checked stages' kind (유저 2026-11-29): the
// cut grid for cut stages; for an item stage (콘티, 캐릭터디자인) its own
// 「등록할 …」 list of names, a line's rate and memo opened under it.
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_store.dart';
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

  testWidgets('캐릭터디자인: names line by line, a line\'s rate and memo; '
      'with cuts too, one register', (t) async {
    final store = await pumpRegister(t, const Size(1280, 900));
    await pickEpisode(t, '#94');
    await tapIn(t, find.byKey(const Key('role-캐릭터디자인')));
    // Both kinds checked: the cut grid and the list, one under the other.
    expect(find.byKey(const Key('reg-sec-cuts')), findsOneWidget);
    expect(find.text('등록할 캐릭터디자인'), findsOneWidget);
    final add = find.byKey(const Key('item-캐릭터디자인-new-name'));
    for (final n in ['리코', '유이']) {
      await t.ensureVisible(add);
      await t.enterText(add, n);
      await t.pump();
    }
    expect(find.byKey(const Key('item-캐릭터디자인-1')), findsOneWidget);
    // Shut at first; opened, rate and memo.
    expect(find.byKey(const Key('item-캐릭터디자인-0-rate')), findsNothing);
    await tapIn(t, find.byKey(const Key('item-캐릭터디자인-0-open')));
    await t.enterText(find.byKey(const Key('item-캐릭터디자인-0-rate')), '3000');
    await t.enterText(find.byKey(const Key('item-캐릭터디자인-0-memo')), '정면');
    await t.pump();
    // ✕ drops a line.
    await t.ensureVisible(add);
    await t.enterText(add, '하루토');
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
    final cd = tasksOf(store, '캐릭터디자인');
    expect(cd.map((x) => x.itemLabel).toSet(), {'리코', '유이'});
    final riko = cd.firstWhere((x) => x.itemLabel == '리코');
    expect(riko.note, '정면');
    expect(
      store
          .partGroups()
          .firstWhere((g) => g.tasks.any((x) => x.id == riko.id))
          .pay,
      greaterThanOrEqualTo(3000),
    );
    expect(find.byKey(const Key('registered-snack')), findsOneWidget);
    expect(find.textContaining('캐릭터디자인 2'), findsOneWidget);
    expect(find.textContaining('2 cut'), findsWidgets);
  });
}
