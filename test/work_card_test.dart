import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/work_timer.dart';
import 'package:anisched/src/ui/fold.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/navigate.dart';
import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

/// The open card and its cut window (docs/redesign 「카드와 컷 창」).
void main() {
  setUp(() => Folds.cardMore.value = false);

  Future<(CatalogueStore, WorkTimerStore)> pump(
    WidgetTester t, {
    AppView view = AppView.list,
    Size size = const Size(1280, 800),
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = sampleCatalogue(now);
    final timer = WorkTimerStore(store.db, clock: () => now);
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AppShell(
          initialView: view,
          reader: SyncCatalogueReader(store),
          store: store,
          timer: timer,
          clock: () => now,
        ),
      ),
    );
    await t.pump();
    await t.pump();
    return (store, timer);
  }

  PartGroup aPart(CatalogueStore s) => s.partGroups().firstWhere(
    (g) => g.kind == GroupKind.part && g.inHand >= 2 && g.dueAt != null,
  );
  TaskRow row(CatalogueStore s, int id) => s
      .taskRows(includeDone: true, includeHandedOff: true)
      .firstWhere((x) => x.id == id);

  Future<void> tap(WidgetTester t, String key) async {
    final f = find.byKey(Key(key)).first;
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await t.pump();
    await t.pump();
  }

  Future<void> open(WidgetTester t, PartGroup g) => tap(t, 'line-${g.key}');

  testWidgets('a cut\'s circle finishes it at once; the notice undoes it', (
    t,
  ) async {
    final (store, _) = await pump(t);
    final g = aPart(store);
    final id = g.tasks.firstWhere((x) => x.inHand).id;
    await open(t, g);
    await tap(t, 'cut-done-$id');
    expect(row(store, id).status, TaskStatus.submitted);
    expect(find.byKey(const Key('cut-window')), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
    // The chip stays, though the filter hides what is done.
    expect(find.byKey(Key('cut-done-$id')), findsOneWidget);
    await tap(t, 'cut-done-$id');
    expect(row(store, id).status, TaskStatus.inProgress);
  });

  testWidgets('its last cut finished, the card stays open with the way back', (
    t,
  ) async {
    final (store, _) = await pump(t);
    final g = aPart(store);
    await open(t, g);
    await tap(t, 'card-finish');
    expect(find.byKey(Key('line-${g.key}')), findsNothing);
    expect(find.byKey(Key('details-${g.key}')), findsOneWidget);
    expect(find.text('모두 끝났습니다'), findsWidgets);
    await tap(t, 'card-finish');
    expect(find.byKey(Key('line-${g.key}')), findsWidgets);
  });

  testWidgets('a cut\'s number opens its window; done and a retake there', (
    t,
  ) async {
    final (store, timer) = await pump(t);
    final g = aPart(store);
    final id = g.tasks.firstWhere((x) => x.inHand && x.take == 1).id;
    await open(t, g);
    await tap(t, 'cut-$id');
    expect(find.byKey(const Key('cut-window')), findsOneWidget);
    expect(find.byKey(const Key('cut-retake')), findsNothing);
    await tap(t, 'cut-start');
    expect(timer.running()?.taskId, id);
    await tap(t, 'cut-finish');
    expect(row(store, id).status, TaskStatus.submitted);
    expect(timer.running(), isNull, reason: 'done stops its clock');
    // The window stays on the cut the filter now hides.
    await tap(t, 'cut-retake');
    expect(row(store, id).status, TaskStatus.retake);
    expect(row(store, id).take, 2);
  });

  testWidgets('a memo is kept when the window is closed with it open', (
    t,
  ) async {
    final (store, _) = await pump(t);
    final g = aPart(store);
    final id = g.tasks.first.id;
    await open(t, g);
    await tap(t, 'cut-$id');
    await t.enterText(find.byKey(const Key('cut-memo')), '이펙트는 별도');
    await t.tap(find.byKey(const Key('window-close')));
    await t.pumpAndSettle();
    expect(row(store, id).note, '이펙트는 별도');
    await tap(t, 'card-more');
    await tap(t, 'card-memo-$id');
    expect(find.byKey(const Key('cut-window')), findsOneWidget);
  });

  testWidgets('a cut goes to another part of its episode, or to none', (
    t,
  ) async {
    final (store, _) = await pump(t);
    final g = aPart(store);
    final id = g.tasks.first.id;
    await open(t, g);
    await tap(t, 'cut-$id');
    await tap(t, 'cut-part');
    await t.tap(find.text('파트 없음').last);
    await t.pump();
    await t.pump();
    expect(row(store, id).partId, isNull);
    expect(row(store, id).stageId, g.stageId);
  });

  testWidgets('taken off, the window closes and its notice is in sight', (
    t,
  ) async {
    final (store, _) = await pump(t);
    final g = aPart(store);
    final id = g.tasks.first.id;
    await open(t, g);
    await tap(t, 'cut-$id');
    await tap(t, 'cut-drop');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('cut-window')), findsNothing);
    expect(row(store, id).handedOff, isTrue);
    await tap(t, 'dropped-undo');
    expect(row(store, id).handedOff, isFalse);
  });

  // One card, one place, whichever screen opened it.
  for (final size in const [Size(390, 844), Size(844, 390), Size(1280, 800)]) {
    testWidgets('the card is in one place on every screen at $size', (t) async {
      final (store, _) = await pump(t, view: AppView.dashboard, size: size);
      final card = find.byKey(const Key('card-panel'));
      final due = store.dashboard().dueSoon.first.group;
      await tap(t, 'dash-due-${due.key}');
      final at = t.getRect(card);
      for (final v in [AppView.timeline, AppView.list, AppView.work]) {
        await goTo(t, v);
        expect(t.getRect(card), at, reason: v.name);
        expect(find.byKey(Key('details-${due.key}')), findsOneWidget);
      }
      await tap(t, 'card-close');
      expect(card, findsNothing);
    });
  }
}
