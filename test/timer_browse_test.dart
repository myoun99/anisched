import 'package:anisched/src/controllers/timer_cut.dart';
import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/work_timer.dart';
import 'package:anisched/src/ui/format.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

Future<(CatalogueStore, WorkTimerStore)> pumpShell(WidgetTester t) async {
  t.view.physicalSize = const Size(1280, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final store = sampleCatalogue(now);
  final timer = WorkTimerStore(store.db, clock: () => now);
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: AppShell(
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

/// The timer's cut name.
String barCut(WidgetTester t) =>
    t.widget<Text>(find.byKey(const Key('timer-name'))).data!;

Future<void> tapKey(WidgetTester t, String key) async {
  await t.tap(find.byKey(Key(key)));
  await t.pump();
}

int? depthOf(WidgetTester t) {
  for (var d = 4; d >= 0; d--) {
    final crumb = find.byKey(Key('browser-crumb-$d'));
    if (crumb.evaluate().isNotEmpty) return d;
  }
  return null;
}

void main() {
  testWidgets('an empty bar walks the catalogue down to a cut; ↑ goes up', (
    t,
  ) async {
    final (store, timer) = await pumpShell(t);
    final g = store.partGroups().firstWhere((g) => g.kind == GroupKind.part);
    await tapKey(t, 'timer-cut');
    await tapKey(t, 'timer-browse');
    expect(find.byKey(const Key('browser')), findsOneWidget);
    await tapKey(t, 'browse-client-${g.clientName}');
    await tapKey(t, 'browse-work-${g.workId}');
    expect(depthOf(t), 2);
    // ↑: back to the client's works, then on down again.
    await tapKey(t, 'browser-up');
    expect(depthOf(t), 1);
    await tapKey(t, 'browse-work-${g.workId}');
    await tapKey(t, 'browse-episode-${g.episodeId}');
    await tapKey(t, 'browse-unit-${g.key}');
    final cut = cutUnits(g.tasks.where((x) => x.isOpen)).first;
    await tapKey(t, 'browse-cut-${cut.first.id}');
    expect(find.byKey(const Key('browser')), findsNothing);
    expect(barCut(t), taskLabel(cut.first));
    expect(store.timerTarget(), cut.first.id);
    expect(timer.running(), isNull, reason: 'picked, not started');
  });

  testWidgets('a search finds a cut from the top', (t) async {
    final (store, _) = await pumpShell(t);
    final g = store.partGroups().firstWhere((g) => g.kind == GroupKind.part);
    final task = g.tasks.last;
    await tapKey(t, 'timer-cut');
    await tapKey(t, 'timer-browse');
    await t.enterText(find.byKey(const Key('browser-search')), taskLabel(task));
    await t.pump();
    await tapKey(t, 'browse-cut-${task.id}');
    expect(barCut(t), taskLabel(task));
  });

  testWidgets('the window lists the cuts in hand, the nearest deadline '
      'first; a tap puts one on the timer', (t) async {
    final (store, timer) = await pumpShell(t);
    final groups = store.partGroups();
    // One cut of a card done: it is not offered.
    final g = groups.firstWhere(
      (g) => g.live && cutUnits(g.tasks.where((x) => x.isOpen)).length > 1,
    );
    final done = g.tasks.firstWhere((x) => x.isOpen);
    store.setStatus(done.id, TaskStatus.submitted);
    final cards = cutsToGoOn(store.partGroups());
    expect(cards.expand((c) => c.units).expand((u) => u), isNotEmpty);
    final dues = [for (final c in cards) c.group.dueAt];
    for (var i = 1; i < dues.length; i++) {
      final (a, b) = (dues[i - 1], dues[i]);
      expect(b == null || (a != null && !b.isBefore(a)), isTrue);
    }
    expect(
      cards.expand((c) => c.units).expand((u) => u).map((x) => x.id),
      isNot(contains(done.id)),
    );
    await tapKey(t, 'timer-cut');
    final first = cards.first.units.first.first;
    await tapKey(t, 'timer-pick-${first.id}');
    expect(store.timerTarget(), first.id);
    expect(timer.running(), isNull, reason: 'picked, not started');
    // Still open, on the picked cut: started from here.
    expect(find.byKey(const Key('timer-window')), findsOneWidget);
    await tapKey(t, 'timer-window-toggle');
    expect(timer.running()?.taskId, first.id);
    await tapKey(t, 'timer-window-toggle');
  });
}
