import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/ui/fold.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

Future<CatalogueStore> pumpShell(
  WidgetTester t, {
  CatalogueStore? existing,
}) async {
  t.view.physicalSize = const Size(1280, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  Folds.cutsInDetails.value = true;
  addTearDown(() => Folds.cutsInDetails.value = false);
  final store = existing ?? sampleCatalogue(now);
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: AppShell(
        reader: SyncCatalogueReader(store),
        store: store,
        clock: () => now,
      ),
    ),
  );
  await t.pump();
  return store;
}

PartGroup unit(CatalogueStore s, String key) =>
    s.partGroups(includeDone: true).firstWhere((g) => g.key == key);

/// Opens [g]'s line and its 「+」.
Future<void> openAdd(WidgetTester t, PartGroup g) async {
  await t.tap(find.byKey(Key('line-${g.key}')).first);
  await t.pump();
  final add = find.byKey(Key('cut-add-${g.key}'));
  await t.ensureVisible(add);
  await t.tap(add);
  await t.pumpAndSettle();
  expect(find.byKey(const Key('add-cuts')), findsOneWidget);
}

void main() {
  testWidgets('+ adds three cuts to a part, same stage and deadline', (
    t,
  ) async {
    final store = await pumpShell(t);
    final g = store.partGroups().firstWhere((g) => g.kind == GroupKind.part);
    await openAdd(t, g);
    // The range starts at the next free number: three from there.
    final first = t.widget<TextField>(find.byKey(const Key('reg-first')));
    final next = int.parse(first.controller!.text);
    await t.enterText(find.byKey(const Key('reg-last')), '${next + 2}');
    await t.pump();
    await t.tap(find.byKey(const Key('cut-add-range')));
    await t.pump();
    // The fields empty for the next range.
    expect(first.controller!.text, isEmpty);
    await t.tap(find.byKey(const Key('add-ok')));
    await t.pump();
    await t.pump();
    final after = unit(store, g.key);
    expect(after.total, g.total + 3);
    final fresh = after.tasks.where((x) => !g.tasks.any((o) => o.id == x.id));
    expect(fresh, hasLength(3));
    for (final x in fresh) {
      expect(x.stageId, g.stageId);
      expect(x.partId, g.partId);
      expect(x.dueAt, g.dueAt);
    }
    expect(find.text('${g.total + 3} cut'), findsWidgets);
  });

  // The register screen's rule on a card (유저 2026-11-29): a cut the card
  // has already is red and skipped; one the episode has under another
  // stage takes this card's stage; the same blocks show it.
  testWidgets('a cut the card has is red; alone it cannot be added', (t) async {
    final store = await pumpShell(t);
    final g = store.partGroups().firstWhere((g) => g.kind == GroupKind.part);
    final own = g.tasks.first.cutNumber!;
    final n = int.parse(RegExp(r'\d+').firstMatch(own)![0]!);
    await openAdd(t, g);
    await t.enterText(find.byKey(const Key('reg-first')), '$n');
    await t.pump();
    await t.tap(find.byKey(const Key('cut-add-range')));
    await t.pump();
    expect(find.byKey(const Key('add-clash')), findsOneWidget);
    final red = Theme.of(t.element(find.byKey(const Key('add-cuts'))))
        .colorScheme
        .error;
    final block = t.widget<CutBlock>(
      find.descendant(
        of: find.byWidgetPredicate(
          (w) => '${w.key}'.startsWith("[<'add-cell-"),
        ),
        matching: find.byType(CutBlock),
      ),
    );
    expect(block.edge, red);
    expect(
      t.widget<FilledButton>(find.byKey(const Key('add-ok'))).onPressed,
      isNull,
    );
  });

  testWidgets('with a new one too: added, the red one skipped and said', (
    t,
  ) async {
    final store = await pumpShell(t);
    final g = store.partGroups().firstWhere((g) => g.kind == GroupKind.part);
    final own = g.tasks.first.cutNumber!;
    final n = int.parse(RegExp(r'\d+').firstMatch(own)![0]!);
    await openAdd(t, g);
    await t.enterText(find.byKey(const Key('reg-first')), '$n');
    await t.pump();
    await t.tap(find.byKey(const Key('cut-add-range')));
    await t.pump();
    await t.enterText(find.byKey(const Key('cut-add-name')), '977');
    await t.pump();
    await t.tap(find.byKey(const Key('cut-add-one')));
    await t.pump();
    final ok = find.byKey(const Key('add-ok'));
    expect(t.widget<FilledButton>(ok).onPressed, isNotNull);
    await t.tap(ok);
    await t.pump();
    await t.pump();
    expect(unit(store, g.key).total, g.total + 1);
    expect(find.byKey(const Key('add-skipped')), findsOneWidget);
    expect(find.textContaining('1개 건너뜀'), findsOneWidget);
  });

  testWidgets('loose cuts get their own task under the unit deadline', (
    t,
  ) async {
    final store = await pumpShell(t);
    // A loose cut (no part) with its own deadline.
    final p = store.partGroups().firstWhere((g) => g.kind == GroupKind.part);
    final cut = store.addCut(p.episodeId, 'C900');
    store.addTask(
      p.stageId,
      cutId: cut,
      dueAt: now.add(const Duration(days: 5)),
    );
    await t.pumpWidget(const SizedBox());
    await pumpShell(t, existing: store);
    final g = store.partGroups().firstWhere((g) => g.kind == GroupKind.noPart);
    await openAdd(t, g);
    // The first free number alone (no last cut: one).
    await t.tap(find.byKey(const Key('cut-add-range')));
    await t.pump();
    await t.tap(find.byKey(const Key('add-ok')));
    await t.pump();
    final after = unit(store, g.key);
    expect(after.total, g.total + 1);
    final fresh = after.tasks.firstWhere(
      (x) => !g.tasks.any((o) => o.id == x.id),
    );
    expect(fresh.stageId, g.stageId);
    expect(fresh.dueAt, g.dueAt);
  });

  // An item card (콘티) opens like a cut card: its items as chips, and
  // 「콘티 추가」 — named lines, as the register screen takes them.
  testWidgets('an item card: its items as chips; 「콘티 추가」 adds by name', (
    t,
  ) async {
    final store = await pumpShell(t);
    final g = store.partGroups().firstWhere((g) => g.kind == GroupKind.items);
    await t.tap(find.byKey(Key('line-${g.key}')).first);
    await t.pump();
    final add = find.byKey(Key('cut-add-${g.key}'));
    await t.ensureVisible(add);
    expect(find.byTooltip('콘티 추가'), findsOneWidget);
    await t.tap(add);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('add-items')), findsOneWidget);
    expect(find.text('콘티 추가'), findsWidgets);
    await t.enterText(find.byKey(const Key('item-콘티-new-name')), 'B파트');
    await t.pump();
    await t.tap(find.byKey(const Key('add-items-ok')));
    await t.pumpAndSettle();
    final after = unit(store, g.key);
    expect(after.total, g.total + 1);
    expect(after.itemLabels, contains('B파트'));
  });
}
