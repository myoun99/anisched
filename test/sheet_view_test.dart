import 'package:anisched/src/core/size_class.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/ui/part_line.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/views/sheet_view.dart';
import 'package:anisched/src/ui/fold.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';
import 'support/store_reads.dart';

final now = DateTime(2026, 11, 27, 14);

Future<List<PartGroup>> pumpSheet(
  WidgetTester tester,
  Size size, {
  void Function(CatalogueStore store)? before,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = sampleCatalogue(now);
  before?.call(store);
  final groups = store.partGroups(includeDone: true);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      scrollBehavior: const AlwaysScrollbarBehavior(),
      home: Scaffold(
        body: SheetView(
          parts: groups,

          now: now,
          layout: ScreenLayout.of(size.width, size.height),
          wiring: UnitWiring(signals: store.signals(includeDone: true)),
        ),
      ),
    ),
  );
  return groups;
}

/// The list in the app: a press opens the card.
Future<List<PartGroup>> pumpList(WidgetTester t) async {
  t.view.physicalSize = const Size(1280, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final store = sampleCatalogue(now);
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: AppShell(
        initialView: AppView.list,
        reader: SyncCatalogueReader(store),
        store: store,
        clock: () => now,
      ),
    ),
  );
  await t.pump();
  return store.partGroups(includeDone: true);
}

PartGroup part(List<PartGroup> gs, String work, String label, String stage) =>
    gs.firstWhere(
      (g) =>
          g.workTitle == work && g.partLabel == label && g.stageName == stage,
    );

void main() {
  testWidgets('opening a line rebuilds that line (and the one before) only', (
    t,
  ) async {
    final gs = await pumpSheet(t, const Size(1280, 800));
    var lines = 0;
    debugOnRebuildDirtyWidget = (e, _) {
      if (e.widget is PartLine) lines++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    await t.tap(find.byKey(Key('line-${gs[0].key}')));
    await t.pump();
    expect(lines, 1);
    lines = 0;
    // The next tap: that line, and the one it takes the highlight from.
    await t.tap(find.byKey(Key('line-${gs[1].key}')));
    await t.pump();
    debugOnRebuildDirtyWidget = null;
    expect(lines, 2);
  });

  setUp(() => Folds.cardMore.value = false);

  testWidgets('a line shows no detail until it opens', (t) async {
    final gs = await pumpList(t);
    final a = part(gs, '별빛 정류장', 'A', '원화');
    // The line names its part and cut range (the second line), no more.
    expect(find.text('A파트 · C012, C014, C015, C021'), findsOneWidget);
    expect(find.byKey(Key('details-${a.key}')), findsNothing);
    expect(find.textContaining('¥'), findsNothing, reason: 'no money anywhere');
    await t.tap(find.byKey(Key('line-${a.key}')));
    await t.pump();
    expect(find.byKey(Key('details-${a.key}')), findsOneWidget);
    // What a day needs is out; the rest waits in 「더 보기」.
    expect(find.textContaining('여유', findRichText: true), findsNothing);
    await t.tap(find.byKey(const Key('card-more')));
    await t.pump();
    expect(find.textContaining('여유', findRichText: true), findsOneWidget);
    expect(
      find.textContaining('¥', findRichText: true),
      findsNothing,
      reason: 'no rate in the details (유저 2026-12-01)',
    );
    await t.tap(find.byKey(Key('line-${a.key}')));
    await t.pump();
    expect(find.byKey(Key('details-${a.key}')), findsNothing);
  });

  testWidgets('a plan past its deadline puts a dot by the D label', (t) async {
    final gs = await pumpList(t);
    final c = part(gs, '별빛 정류장', 'C', 'LO');
    final line = find.byKey(Key('line-${c.key}'));
    expect(
      find.descendant(of: line, matching: find.byKey(const Key('plan-dot'))),
      findsOneWidget,
    );
    expect(
      find.descendant(of: line, matching: find.text('D-4')),
      findsOneWidget,
    );
    await t.tap(line);
    await t.pump();
    expect(find.text('실 작업 끝이 마감보다 늦음'), findsOneWidget);
  });

  testWidgets('opened details show the production and work dates', (t) async {
    final gs = await pumpList(t);
    final g = part(gs, '별빛 정류장', 'C', 'LO');
    await t.tap(find.byKey(Key('line-${g.key}')));
    await t.pump();
    final d = find.byKey(Key('details-${g.key}'));
    for (final k in ['스케줄', '작업 예정']) {
      expect(
        find.descendant(
          of: d,
          matching: find.textContaining(k, findRichText: true),
        ),
        findsWidgets,
      );
    }
  });
}
