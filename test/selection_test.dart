import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/controllers/selection.dart';
import 'package:anisched/src/ui/selection_bar.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/fold.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/hands.dart';
import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

Finder picked(String text) =>
    find.descendant(of: find.byType(SelectionBar), matching: find.text(text));

void main() {
  setUp(() {
    Folds.cutsInDetails.value = true;
    Folds.newCuts.value = true;
  });

  test('a group is picked whole, in part, or not at all', () {
    final groups = sampleCatalogue(now).partGroups();
    final g = groups.firstWhere((g) => g.total > 1);
    final sel = TaskSelection();
    expect(sel.of(g), Picked.none);
    sel.toggleTask(g.tasks.first);
    expect(sel.of(g), Picked.some);
    sel.toggleGroup(g);
    expect(sel.of(g), Picked.all);
    expect(sel.count, g.total);
    sel.toggleGroup(g);
    expect(sel.isEmpty, isTrue);
  });

  testWidgets('long-press picks a part; an action moves all its cuts', (
    t,
  ) async {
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
    final g = store.partGroups().firstWhere(
      (g) => g.workTitle == '별빛 정류장' && g.partLabel == 'C',
    );
    // Nothing picked: the actions are not shown.
    expect(find.byKey(const Key('picked-count')), findsNothing);
    await pickRow(t, find.byKey(Key('line-${g.key}')));
    await t.pump();
    expect(picked('${g.total}건'), findsOneWidget);

    await t.tap(find.byKey(const Key('apply-submitted')));
    await t.pump();
    await t.pump();
    final after = store
        .partGroups(includeDone: true)
        .firstWhere((x) => x.key == g.key);
    expect(after.tasks.every((x) => x.status == TaskStatus.submitted), isTrue);
    // Done: the selection empties and the actions go away.
    expect(find.byKey(const Key('picked-count')), findsNothing);
  });
}
