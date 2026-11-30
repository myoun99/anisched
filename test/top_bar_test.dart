import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/text/strings.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

void main() {
  // Tab names (유저 2026-11-29): 스케줄 · 작업 예정, one word each with the
  // dates they show (the details' heads, the toolbar's basis).
  testWidgets('a phone: 「작업 예정표」 wraps to two lines, not cut', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = sampleCatalogue(now);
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
    final tabs = find.byKey(const Key('view-switch'));
    for (final w in ['작업', '예정표']) {
      expect(
        find.descendant(of: tabs, matching: find.text(w)),
        findsOneWidget,
        reason: w,
      );
    }
    expect(t.takeException(), isNull);
  });

  test('the schedule and plan tabs, in every language', () {
    addTearDown(() => appLang.value = Lang.ko);
    const want = {
      Lang.ko: ('스케줄표', '작업 예정표', '스케줄', '작업 예정'),
      Lang.ja: ('スケジュール表', '作業予定表', 'スケジュール', '作業予定'),
      Lang.en: ('Schedule chart', 'Plan chart', 'Schedule', 'My plan'),
      Lang.fr: ('Tableau planning', 'Tableau plan', 'Planning', 'Mon plan'),
      Lang.zhHans: ('日程表', '工作计划表', '日程', '工作计划'),
    };
    for (final MapEntry(key: lang, value: (tabA, tabB, schedule, plan))
        in want.entries) {
      appLang.value = lang;
      expect(AppView.timeline.label, tabA, reason: lang.name);
      expect(AppView.work.label, tabB, reason: lang.name);
      // The details' rows keep their own, shorter words.
      expect(S.plannedDates.t, schedule);
      expect(S.myPlan.t, plan);
    }
  });

  for (final size in const [
    Size(390, 844),
    Size(844, 390),
    Size(800, 1280),
    Size(1280, 800),
  ]) {
    testWidgets('the pick bar: none before picking; then right over the '
        'timer, ✕ at the right margin; the top bar keeps no tools ($size)', (
      t,
    ) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final store = sampleCatalogue(now);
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
      expect(find.byKey(const Key('pick-bar')), findsNothing);
      await t.longPress(
        find.byWidgetPredicate((w) => '${w.key}'.startsWith("[<'line-")).first,
      );
      await t.pump();
      final bar = t.getRect(find.byKey(const Key('pick-bar')));
      final timer = t.getRect(find.byKey(const Key('timer-bar')));
      expect(bar.bottom, moreOrLessEquals(timer.top, epsilon: 1));
      // The bar's side padding is 14: ✕ sits against it.
      expect(
        t.getTopRight(find.byKey(const Key('pick-clear'))).dx,
        size.width - 14,
      );
      // The top bar: the app's name, whole, and no pick tools.
      final top = t.getRect(find.byKey(const Key('app-name')));
      for (final k in ['pick-clear', 'picked-count']) {
        expect(
          t.getRect(find.byKey(Key(k))).top,
          greaterThan(top.bottom),
          reason: k,
        );
      }
      final name = t.widget<Text>(find.byKey(const Key('app-name')));
      expect(name.data, 'Anisched');
      expect(
        t.getSize(find.byKey(const Key('app-name'))).width,
        greaterThan(15 * 8 * 0.9),
        reason: 'not squeezed',
      );
    });
  }

  for (final view in [AppView.list, AppView.stats]) {
    testWidgets('${view.name}: the toolbar sits at the right end', (t) async {
      const size = Size(1280, 800);
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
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
      await t.pump();
      final bar = find.byKey(const Key('view-toolbar'));
      final wrap = t.renderObject<RenderBox>(bar);
      var right = 0.0;
      var left = double.infinity;
      wrap.visitChildren((child) {
        final box = child as RenderBox;
        final x = box.localToGlobal(Offset.zero).dx;
        if (x + box.size.width > right) right = x + box.size.width;
        if (x < left) left = x;
      });
      // Its side padding is 12: the last control ends against it.
      expect(right, closeTo(size.width - 12, 0.5));
      expect(left, greaterThan(size.width / 2), reason: 'not on the left');
      // The charts say what they are drawn by, on the left.
      final basis = switch (view) {
        AppView.timeline => '스케줄',
        AppView.work => '작업 예정',
        _ => null,
      };
      final label = find.byKey(const Key('toolbar-basis'));
      if (basis == null) {
        expect(label, findsNothing);
      } else {
        expect(
          find.descendant(of: label, matching: find.text(basis)),
          findsOneWidget,
        );
        expect(t.getTopLeft(label).dx, lessThan(size.width / 4));
      }
    });
  }

  // Every view's tools: one toolbar row at the right, wrapped onto a
  // second when they do not fit; the same tools on a phone as on a tablet
  // (유저 2026-11-29: no phone layout of its own).
  for (final view in [AppView.list, AppView.timeline, AppView.work]) {
    testWidgets('${view.name}: the same tools at 390 and 1280, at the right', (
      t,
    ) async {
      Future<Set<String>> toolsAt(Size size) async {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final store = sampleCatalogue(now);
        await t.pumpWidget(const SizedBox());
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
        await t.pump();
        final bar = find.byKey(const Key('view-toolbar'));
        final buttons = find.descendant(
          of: bar,
          matching: find.byType(ToolbarButton),
        );
        // Each inside the screen, the last against the right padding.
        var right = 0.0;
        for (final e in buttons.evaluate()) {
          final r = t.getRect(find.byWidget(e.widget));
          expect(r.left, greaterThanOrEqualTo(0));
          expect(r.right, lessThanOrEqualTo(size.width));
          if (r.right > right) right = r.right;
        }
        expect(right, closeTo(size.width - 12, 0.5));
        return {
          for (final e in buttons.evaluate()) (e.widget as ToolbarButton).label,
        };
      }

      final phone = await toolsAt(const Size(390, 844));
      final tablet = await toolsAt(const Size(1280, 800));
      expect(phone, isNotEmpty);
      expect(phone, tablet);
    });
  }
}
