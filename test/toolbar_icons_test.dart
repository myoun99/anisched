import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:anisched/src/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

void main() {
  // The user's rule: toolbars speak in icons — no day counts, no item
  // counts, no 「오늘 2/3」; the words live in tooltips.
  // One size: the rule does not depend on it (a phone, where words would
  // have pushed the icons hardest); the month view once (it swaps the
  // zoom out of the same toolbar).
  for (final size in const [Size(390, 844)]) {
    for (final view in const [AppView.list, AppView.timeline, AppView.work]) {
      for (final month in [false, true]) {
        if (month && view != AppView.timeline) continue;
        testWidgets('no words in the ${view.name} toolbar '
            '${month ? '(months) ' : ''}at $size', (t) async {
          t.view.physicalSize = size;
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.reset);
          chartView.value = const ChartView();
          chartPeriod.value = month ? ChartPeriod.month : ChartPeriod.running;
          addTearDown(() => chartPeriod.value = ChartPeriod.running);
          final store = sampleCatalogue(now);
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
          await t.pump();
          // Every view's tools sit in one toolbar row (유저 2026-11-29).
          expect(find.byType(ViewToolbar), findsOneWidget);
          // The tools themselves (the chart's basis label on the left is
          // words by design, 유저 2026-11-28).
          final bar = find.byKey(const Key('view-toolbar'));
          expect(bar, findsOneWidget);
          // One word by design: the work tab's card tray, which the user
          // could not find as a bare icon (2026-11-29).
          bool tray(Element e) => find
              .ancestor(
                of: find.byWidget(e.widget),
                matching: find.byKey(const Key('tray-toggle')),
              )
              .evaluate()
              .isNotEmpty;
          final words = find
              .descendant(of: bar, matching: find.byType(Text))
              .evaluate()
              .where((e) => !tray(e));
          expect(words, isEmpty);
          // Words drawn any other way (icons are glyphs of their font).
          expect(
            find.descendant(
              of: bar,
              matching: find.byWidgetPredicate(
                (w) =>
                    w is RichText &&
                    w.text.style?.fontFamily != 'MaterialIcons' &&
                    w.text.toPlainText().trim().isNotEmpty &&
                    w.text.toPlainText() != '카드',
              ),
            ),
            findsNothing,
          );
          expect(
            find.descendant(of: bar, matching: find.byType(Icon)),
            findsWidgets,
          );
        });
      }
    }
  }
}
