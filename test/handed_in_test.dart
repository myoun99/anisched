// Correcting when a cut was handed in (유저 2026-12-13: 「완료날짜
// 변경하고싶은데. 이미 완료한거에서」): the first hand-in and each retake's,
// from the card details and for many picked cuts at once.
import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/models/stats.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/device_settings.dart';
import 'package:anisched/src/services/sample_data.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:anisched/src/ui/fold.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:flutter/material.dart' hide UndoHistory;
import 'package:flutter_test/flutter_test.dart';

final start = DateTime(2026, 11, 27, 14);

/// The sample catalogue on a clock the test moves.
({CatalogueStore store, void Function(DateTime) at}) moving() {
  var now = start;
  final store = CatalogueStore(openAppDatabase(':memory:'), clock: () => now);
  fillSample(store, start, lang: LanguageChoice.ko);
  return (store: store, at: (t) => now = t);
}

TaskRow row(CatalogueStore s, int id) =>
    s.taskRows(includeDone: true).firstWhere((t) => t.id == id);

/// An open cut task in a part with other open cuts (its card stays on the
/// list once it is handed in).
TaskRow openCut(CatalogueStore s, {int skip = 0}) => s
    .partGroups()
    .firstWhere(
      (g) =>
          g.partId != null &&
          g.tasks.where((t) => t.status.isOpen && t.cutId != null).length > 2,
    )
    .tasks
    .where((t) => t.status.isOpen && t.cutId != null)
    .elementAt(skip);

int handedOn(CatalogueStore s, DateTime day) => s
    .stats(
      from: day,
      to: day.add(const Duration(days: 1)),
      bucket: StatsBucket.day,
    )
    .periods
    .fold(0, (n, p) => n + p.handed);

void main() {
  test('moved to the picked working day, its time of day kept', () {
    // Day start 05:00: 02:00 on the 11th is still the 10th's work.
    final late = DateTime(2026, 12, 11, 2, 30);
    expect(
      movedToWorkDay(late, DateTime(2026, 12, 3), 300),
      DateTime(2026, 12, 4, 2, 30),
      reason: 'still the night after the 3rd',
    );
    expect(
      movedToWorkDay(DateTime(2026, 12, 10, 15), DateTime(2026, 12, 3), 300),
      DateTime(2026, 12, 3, 15),
    );
  });

  test('the first hand-in moves, and statistics with it', () {
    final (:store, :at) = moving();
    final t = openCut(store);
    final handed = DateTime(2026, 11, 26, 16, 20);
    at(handed);
    store.setStatus(t.id, TaskStatus.submitted);
    final was = DateTime(2026, 11, 26);
    final to = DateTime(2026, 11, 20);
    final before = (handedOn(store, was), handedOn(store, to));
    store.setHandedInDay(t.id, to);
    expect(row(store, t.id).handedIn, {
      1: DateTime(2026, 11, 20, 16, 20).toUtc(),
    });
    expect(handedOn(store, was), before.$1 - 1);
    expect(handedOn(store, to), before.$2 + 1);
  });

  test('each take on its own; a take not handed in is left alone', () {
    final (:store, :at) = moving();
    final t = openCut(store);
    at(DateTime(2026, 11, 20, 10));
    store.setStatus(t.id, TaskStatus.submitted);
    at(DateTime(2026, 11, 21, 10));
    store.requestRetake(t.id);
    store.setHandedInDay(t.id, DateTime(2026, 11, 25), take: 2);
    expect(row(store, t.id).handedIn.keys, [1], reason: 'T2 not in yet');
    at(DateTime(2026, 11, 24, 18));
    store.setStatus(t.id, TaskStatus.submitted);
    expect(row(store, t.id).handedIn, {
      1: DateTime(2026, 11, 20, 10).toUtc(),
      2: DateTime(2026, 11, 24, 18).toUtc(),
    });
    store.setHandedInDay(t.id, DateTime(2026, 11, 26), take: 2);
    final h = row(store, t.id).handedIn;
    expect(h[1], DateTime(2026, 11, 20, 10).toUtc(), reason: 'T1 kept');
    expect(h[2], DateTime(2026, 11, 26, 18).toUtc());
  });

  test('a shared cut moves whole; undo puts it back', () {
    final (:store, :at) = moving();
    final a = openCut(store);
    final b = openCut(store, skip: 1);
    store.linkSharedCuts([a.cutId!, b.cutId!]);
    at(DateTime(2026, 11, 26, 9));
    store.setStatus(a.id, TaskStatus.submitted);
    expect(row(store, b.id).handedIn.keys, [1], reason: 'one cut in hand');
    final history = UndoHistory.attach(store.db);
    addTearDown(history.detach);
    store.setHandedInDay(b.id, DateTime(2026, 11, 22));
    for (final id in [a.id, b.id]) {
      expect(row(store, id).handedIn[1], DateTime(2026, 11, 22, 9).toUtc());
    }
    expect(history.undo(), isTrue);
    for (final id in [a.id, b.id]) {
      expect(row(store, id).handedIn[1], DateTime(2026, 11, 26, 9).toUtc());
    }
  });

  group('on screen', () {
    setUp(() {
      Folds.cutsInDetails.value = true;
      Folds.handedIn.value = true;
    });
    tearDown(() {
      Folds.cutsInDetails.value = false;
      Folds.handedIn.value = false;
    });

    Future<CatalogueStore> pump(WidgetTester t, CatalogueStore store) async {
      t.view.physicalSize = const Size(1280, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AppShell(
            initialView: AppView.list,
            reader: SyncCatalogueReader(store),
            store: store,
            clock: () => start,
          ),
        ),
      );
      await t.pump();
      return store;
    }

    Future<void> pickDay(WidgetTester t, String day) async {
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await t.tap(find.text(day).last);
      await t.pump();
      await t.tap(find.text('OK'));
      await t.pump();
      await t.pump();
    }

    String groupOf(CatalogueStore s, int id) =>
        s.partGroups().firstWhere((g) => g.tasks.any((x) => x.id == id)).key;

    testWidgets('the details list each take\'s date; a tap corrects it', (
      t,
    ) async {
      final (:store, :at) = moving();
      final c = openCut(store);
      at(DateTime(2026, 11, 26, 16));
      store.setStatus(c.id, TaskStatus.submitted);
      await pump(t, store);
      await t.tap(find.byKey(Key('line-${groupOf(store, c.id)}')));
      await t.pump();
      final date = find.byKey(Key('handed-${c.id}-1'));
      expect(date, findsOneWidget);
      expect(find.byKey(Key('handed-${c.id}-2')), findsNothing);
      await t.tap(date);
      await t.pump();
      expect(find.text('완료일'), findsWidgets);
      await pickDay(t, '20');
      expect(row(store, c.id).handedIn[1], DateTime(2026, 11, 20, 16).toUtc());
    });

    testWidgets('picked cuts: the handed-in ones move, the rest skipped', (
      t,
    ) async {
      final (:store, :at) = moving();
      final done = openCut(store);
      final open = openCut(store, skip: 1);
      at(DateTime(2026, 11, 26, 11));
      store.setStatus(done.id, TaskStatus.submitted);
      await pump(t, store);
      await t.tap(find.byKey(Key('line-${groupOf(store, open.id)}')));
      await t.pump();
      await t.longPress(find.byKey(Key('cut-${open.id}')));
      await t.pump();
      final button = find.byKey(const Key('pick-handed-in'));
      expect(
        t
            .widget<InkWell>(
              find.descendant(of: button, matching: find.byType(InkWell)),
            )
            .onTap,
        isNull,
        reason: 'nothing picked is handed in',
      );
      await t.tap(find.byKey(Key('cut-${done.id}')));
      await t.pump();
      await t.tap(button);
      await t.pump();
      await pickDay(t, '18');
      expect(
        row(store, done.id).handedIn[1],
        DateTime(2026, 11, 18, 11).toUtc(),
      );
      expect(row(store, open.id).handedIn, isEmpty);
      expect(row(store, open.id).status.isOpen, isTrue);
    });
  });
}
