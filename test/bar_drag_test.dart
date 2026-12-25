// A bar's drag goes on to its end (유저 2026-12-25: 「막대 조절하려하면
// 하루전부분에서 멈추고, 거기서 손 떼도 멈춰있는 버그」): a mouse that left
// the bar took the circle it was dragging away with it, and neither the
// dates nor the preview heard the end.
import 'dart:ui' show PointerDeviceKind;

import 'package:anisched/src/core/size_class.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:anisched/src/ui/views/work_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);
final from = DateTime(2026, 11, 25);
final to = DateTime(2026, 11, 27);

/// A chart with one planned card, three days long, and its bar.
Future<(CatalogueStore, PartGroup, Finder)> pump(
  WidgetTester t,
  AppView view,
) async {
  t.view.physicalSize = const Size(1280, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final store = sampleCatalogue(now);
  final g = store.partGroups().firstWhere(
    (g) => g.planSpans.length == 1 && g.partId != null && g.dueAt != null,
  );
  final span = g.planSpans.single.id;
  store
    ..updatePlanSpan(span, from, to)
    ..setPartSchedule(g.partId!, g.stageId, kickoffAt: from, dueAt: to);
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: AppShell(
        initialView: view,
        reader: SyncCatalogueReader(store),
        store: store,
        clock: () => now,
      ),
    ),
  );
  await t.pumpAndSettle();
  final key = view == AppView.work ? 'work-bar-span:$span' : 'tl-bar-${g.key}';
  return (store, g, find.byKey(Key(key)));
}

Finder faceOf(Finder bar) =>
    find.descendant(of: bar, matching: find.byKey(const Key('bar-face')));

ChartDrag? preview(WidgetTester t) =>
    ChartBoard.previewOf(t.element(find.byType(ChartBar).first))?.value;

void main() {
  for (final view in [AppView.work, AppView.timeline]) {
    for (final edge in [BarEdge.start, BarEdge.end]) {
      testWidgets('${view.name}: a mouse drags the ${edge.name} of a bar far '
          'past it, its card closed', (t) async {
        final (store, g, bar) = await pump(t, view);
        final r = t.getRect(faceOf(bar));
        final day = r.width / 3;
        final way = edge == BarEdge.end ? 1 : -1;
        final at = Offset(
          edge == BarEdge.end ? r.right - 3 : r.left + 3,
          r.center.dy,
        );
        final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: at);
        addTearDown(mouse.removePointer);
        await t.pump();
        await mouse.moveTo(at + const Offset(0, 1));
        await t.pump();
        await mouse.down(at);
        for (var i = 0; i < 16; i++) {
          await mouse.moveBy(Offset(way * day * 4 / 16, 0));
          await t.pump();
        }
        final days = (preview(t)!.rect.width / day).round();
        expect(days, 7, reason: 'followed all the way');
        await mouse.up();
        await t.pump();
        expect(preview(t), isNull, reason: 'let go');
        await t.pumpAndSettle();
        final after = store.partGroups().firstWhere((x) => x.key == g.key);
        final (a, b) = view == AppView.work
            ? (after.planStartAt!, after.planEndAt!)
            : (after.kickoffAt!, after.dueAt!);
        expect(chartDay(b).difference(chartDay(a)).inDays, 6);
      });
    }
  }

  testWidgets('a bar taken away in the middle of its drag leaves nothing '
      'behind', (t) async {
    final (store, card, _) = await pump(t, AppView.work);
    final groups = store.partGroups();
    final lanes = store.board().layout;
    // The chart alone: its first card is there, then (as after another
    // device's save) is not.
    Future<void> chart(Iterable<PartGroup> shown) => t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: WorkView(
            lanes: lanes,
            parts: {for (final g in shown) g.key: g},
            now: now,
            layout: ScreenLayout.of(1280, 800),
            onMove: (_, _, _, _) {},
          ),
        ),
      ),
    );
    await chart(groups);
    final bar = find.byKey(Key('work-bar-span:${card.planSpans.single.id}'));
    final mouse = await t.startGesture(
      t.getCenter(faceOf(bar)),
      kind: PointerDeviceKind.mouse,
    );
    addTearDown(mouse.removePointer);
    await mouse.moveBy(const Offset(40, 0));
    await t.pump();
    expect(preview(t), isNotNull);
    await chart(groups.where((g) => g.key != card.key));
    await t.pump();
    expect(bar, findsNothing);
    expect(preview(t), isNull);
    await mouse.up();
    await t.pump();
    expect(t.takeException(), isNull);
  });
}
