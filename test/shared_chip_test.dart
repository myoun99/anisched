import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';
import 'support/store_reads.dart';
import 'support/hands.dart';

final now = DateTime(2026, 11, 27, 14);

void main() {
  // A shared (겸용) pair is one cut on the card: one chip, picked whole.
  testWidgets('a shared pair is one chip; picking it takes both tasks', (
    t,
  ) async {
    t.view.physicalSize = const Size(1280, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = sampleCatalogue(now);
    final g = store.partGroups().firstWhere(
      (g) => g.kind == GroupKind.part && g.tasks.length >= 3,
    );
    final [a, b, ...] = g.tasks;
    store.linkSharedCuts([a.cutId!, b.cutId!]);
    // An older document's cut with a length still shows it.
    store.oldCutLength(g.tasks[2].cutId!, 3500);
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
    await t.tap(find.byKey(Key('line-${g.key}')).first);
    await t.pump();
    final one = find.byKey(Key('cut-${a.id}'));
    expect(one, findsOneWidget);
    expect(find.byKey(Key('cut-${b.id}')), findsNothing, reason: 'one chip');
    expect(
      find.descendant(
        of: one,
        matching: find.text('${a.cutNumber}/${b.cutNumber}'),
      ),
      findsOneWidget,
      reason: 'both numbers on it',
    );
    expect(
      find.descendant(
        of: find.byKey(Key('cut-${g.tasks[2].id}')),
        matching: find.textContaining('3+12'),
      ),
      findsOneWidget,
    );
    // Shared or not, a chip looks the same: no link mark, no status dot —
    // the number itself takes the status colour.
    const c = AppColors.light;
    for (final chip in [one, find.byKey(Key('cut-${g.tasks[2].id}'))]) {
      expect(
        find.descendant(of: chip, matching: find.byIcon(Icons.link)),
        findsNothing,
      );
      expect(
        find.descendant(of: chip, matching: find.byType(Dot)),
        findsNothing,
      );
    }
    final number = t.widget<Text>(
      find.descendant(of: one, matching: find.byType(Text)).first,
    );
    // Done, it is as strong as any words (유저 2026-12-25).
    expect(
      number.style!.color,
      a.status == TaskStatus.submitted
          ? AppTheme.light().colorScheme.onSurface
          : c.ink(a.status),
    );
    // A cut with no length shows nothing for it (no 「—」).
    expect(
      find.descendant(of: one, matching: find.textContaining('—')),
      findsNothing,
    );
    await pickCuts(t, [a.id]);
    expect(pickedCount(t), contains('2'));
  });
}
