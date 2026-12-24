import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/ui/format.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';
import 'support/navigate.dart';

final now = DateTime(2026, 11, 27, 14);

Future<CatalogueStore> pumpDash(WidgetTester t, Size size) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final store = sampleCatalogue(now);
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: AppShell(
        initialView: AppView.dashboard,
        reader: SyncCatalogueReader(store),
        store: store,
        clock: () => now,
      ),
    ),
  );
  await t.pump();
  await t.pump();
  return store;
}

String textIn(WidgetTester t, String key) => t
    .widgetList<RichText>(
      find.descendant(
        of: find.byKey(Key(key)),
        matching: find.byType(RichText),
      ),
    )
    .map((w) => w.text.toPlainText())
    .join(' ');

void main() {
  testWidgets('today is the first tab, its icon over its word', (t) async {
    await pumpDash(t, const Size(390, 844));
    final tabs = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('view-tab-'),
    );
    final first = tabs.evaluate().first.widget.key! as ValueKey<String>;
    expect(first.value, 'view-tab-dashboard');
    expect(
      find.descendant(
        of: find.byKey(const Key('view-tab-dashboard')),
        matching: find.byIcon(AppView.dashboard.icon),
      ),
      findsOneWidget,
    );
    expect(textIn(t, 'view-tab-dashboard'), contains('오늘'));
    expect(t.takeException(), isNull);
  });

  for (final size in const [Size(390, 844), Size(1280, 800)]) {
    testWidgets('today\'s numbers and the cards due, as read ($size)', (
      t,
    ) async {
      final store = await pumpDash(t, size);
      final d = store.dashboard();
      expect(textIn(t, 'dash-handed'), contains('${d.cutsHandedToday}'));
      expect(textIn(t, 'dash-worked'), contains(formatWorked(d.workedToday)));
      for (final due in d.dueSoon) {
        expect(find.byKey(Key('dash-due-${due.group.key}')), findsOneWidget);
      }
      expect(find.byKey(const Key('dash-week')), findsOneWidget);
      // A group with nothing in it does not show.
      final calm = d.late == 0 && d.retakeCuts == 0 && d.waiting == 0;
      expect(
        find.byKey(const Key('dash-attention')),
        calm ? findsNothing : findsOneWidget,
      );
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('a due card opens in place', (t) async {
    final store = await pumpDash(t, const Size(1280, 800));
    final due = store.dashboard().dueSoon.first;
    await t.tap(find.byKey(Key('dash-due-${due.group.key}')));
    await t.pump();
    await t.pump();
    expect(viewShown(t), AppView.dashboard);
    expect(find.byKey(Key('details-${due.group.key}')), findsOneWidget);
  });

  // The same row on every screen: the title over its stage and part, the
  // days left at the right; the title never squeezed for the figures.
  for (final size in const [Size(390, 844), Size(1280, 800)]) {
    testWidgets('a due card is one row at $size, its title whole', (t) async {
      final store = await pumpDash(t, size);
      final g = store.dashboard().dueSoon.first.group;
      final row = t.getRect(find.byKey(Key('dash-due-${g.key}')));
      final days = t.getRect(find.byKey(Key('dash-due-days-${g.key}')));
      final title = find.descendant(
        of: find.byKey(Key('dash-due-${g.key}')),
        matching: find.text(
          '${g.workTitle} ${g.episodeNumber}',
          findRichText: true,
        ),
      );
      expect(row.height, lessThan(60));
      expect(days.right, closeTo(row.right, 1));
      expect(days.left, greaterThan(t.getRect(title.first).right));
    });
  }

  testWidgets('what is past due stands apart, before what is coming', (
    t,
  ) async {
    final store = await pumpDash(t, const Size(390, 844));
    final late = store.dashboard().dueSoon.where((d) => d.late).toList();
    expect(late, isNotEmpty);
    final past = find.byKey(const Key('dash-past'));
    for (final d in late) {
      expect(
        find.descendant(
          of: past,
          matching: find.byKey(Key('dash-due-${d.group.key}')),
        ),
        findsOneWidget,
      );
    }
    expect(
      t.getRect(past).bottom,
      lessThan(t.getRect(find.byKey(const Key('dash-due'))).top),
    );
  });

  // Today's estimate (유저 2026-11-29, data v23): the cards whose stretch
  // takes in today, above 「곧 마감」, each with today's share, its cuts
  // left and the stretch's end; the first tile adds the planned total.
  for (final size in const [Size(1280, 800), Size(390, 844)]) {
    testWidgets('at $size the cards planned today show above due soon', (
      t,
    ) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final store = sampleCatalogue(now);
      final g = store.partGroups().first;
      store.addPlanSpan(
        g.key,
        DateTime(2026, 11, 26),
        DateTime(2026, 11, 30, 23, 59),
      );
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AppShell(
            initialView: AppView.dashboard,
            reader: SyncCatalogueReader(store),
            store: store,
            clock: () => now,
          ),
        ),
      );
      await t.pump();
      await t.pump();
      final plan = store.dashboard().todayPlan;
      expect(plan.map((p) => p.group.key), contains(g.key));
      final line = find.byKey(Key('dash-plan-${g.key}'));
      expect(line, findsOneWidget);
      final p = plan.firstWhere((p) => p.group.key == g.key);
      expect(textIn(t, 'dash-plan-${g.key}'), contains('/ ${p.remaining}'));
      expect(textIn(t, 'dash-plan-${g.key}'), contains(formatDate(p.spanEnd)));
      // Above 「곧 마감」.
      final due = find.byKey(const Key('dash-due'));
      if (due.evaluate().isNotEmpty) {
        expect(
          t.getRect(find.byKey(const Key('dash-plan'))).top,
          lessThan(t.getRect(due).top + 1),
        );
      }
      expect(textIn(t, 'dash-ask'), contains('예정'));
    });
  }
}
