import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/ui/kept.dart';
import 'package:anisched/src/ui/part_line.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/hands.dart';
import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

void main() {
  // A kept row is built again only when what it is made of changes, or
  // its surroundings (theme) do.
  testWidgets('Kept builds again for a changed part or theme, not else', (
    t,
  ) async {
    var builds = 0;
    final card = Object();
    Widget app(List<Object?> of, {bool dark = false}) => MaterialApp(
      theme: dark ? AppTheme.dark() : AppTheme.light(),
      home: Kept(
        of: of,
        builder: (context) {
          builds++;
          return ColoredBox(color: Theme.of(context).colorScheme.surface);
        },
      ),
    );
    await t.pumpWidget(
      app([
        card,
        1,
        'ko',
        (a: 1),
        const [1, 2],
      ]),
    );
    expect(builds, 1);
    // The same card, equal values, an equal list: kept.
    await t.pumpWidget(
      app([
        card,
        1,
        'ko',
        (a: 1),
        [1, 2],
      ]),
    );
    expect(builds, 1);
    // Each kind of change builds it again: another card, a picked state,
    // the language, a list's item, one more part.
    for (final of in [
      [
        Object(),
        1,
        'ko',
        (a: 1),
        const [1, 2],
      ],
      [
        card,
        2,
        'ko',
        (a: 1),
        const [1, 2],
      ],
      [
        card,
        2,
        'ja',
        (a: 1),
        const [1, 2],
      ],
      [
        card,
        2,
        'ja',
        (a: 1),
        const [1, 3],
      ],
      [
        card,
        2,
        'ja',
        (a: 1),
        const [1, 3],
        true,
      ],
    ]) {
      final before = builds;
      await t.pumpWidget(app(of));
      expect(builds, before + 1, reason: '$of');
    }
    final before = builds;
    await t.pumpWidget(
      app([
        card,
        2,
        'ja',
        (a: 1),
        const [1, 3],
        true,
      ]),
    );
    expect(builds, before, reason: 'the same again');
    // The theme the builder read from its context.
    await t.pumpWidget(
      app([
        card,
        2,
        'ja',
        (a: 1),
        const [1, 3],
        true,
      ], dark: true),
    );
    await t.pumpAndSettle();
    expect(builds, greaterThan(before));
    // Never the same twice.
    final b2 = builds;
    await t.pumpWidget(app([Kept.always()], dark: true));
    await t.pumpWidget(app([Kept.always()], dark: true));
    expect(builds, b2 + 2);
  });

  // A write to one card rebuilds that card's line, not every line
  // (유저 2026-11-30: no whole-list rebuild after a change).
  for (final view in [AppView.list, AppView.timeline]) {
    testWidgets('${view.name}: a write rebuilds the rows it touched only', (
      t,
    ) async {
      t.view.physicalSize = const Size(1280, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      chartView.value = const ChartView();
      final store = sampleCatalogue(now);
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AppShell(
            initialView: view,
            reader: SyncCatalogueReader(store, remember: true),
            store: store,
            clock: () => now,
          ),
        ),
      );
      await t.pumpAndSettle();
      final rows = view == AppView.list
          ? find.byType(PartLine).evaluate().length
          : find.byType(ChartBar).evaluate().length;
      expect(rows, greaterThan(3));
      // One row picked, then moved to another status.
      final row = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith(
              view == AppView.list ? 'line-' : 'tl-label-',
            ),
      );
      await pickRow(t, row.at(1));
      await t.pumpAndSettle();
      var rebuilt = 0;
      debugOnRebuildDirtyWidget = (e, _) {
        if (e.widget is PartLine || e.widget is ChartBar) rebuilt++;
      };
      final before = store.revision;
      await t.tap(
        find
            .byWidgetPredicate(
              (w) =>
                  w.key is ValueKey<String> &&
                  (w.key! as ValueKey<String>).value.startsWith('apply-'),
            )
            .hitTestable()
            .first,
      );
      await t.pumpAndSettle();
      expect(store.revision, isNot(before), reason: 'written');
      debugOnRebuildDirtyWidget = null;
      expect(rebuilt, lessThan(rows), reason: 'not every row');
    });
  }
}
