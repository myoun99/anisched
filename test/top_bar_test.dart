import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/ui/frame.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/text/strings.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

void main() {
  test('the tabs, in every language', () {
    addTearDown(() => appLang.value = Lang.ko);
    const want = {
      Lang.ko: ['오늘', '스케줄', '등록', '작업 예정', '통계'],
      Lang.ja: ['今日', 'スケジュール', '登録', '作業予定', '統計'],
      Lang.en: ['Today', 'Schedule', 'Add', 'My plan', 'Stats'],
      Lang.fr: ["Aujourd'hui", 'Planning', 'Ajouter', 'Mon plan', 'Stats'],
      Lang.zhHans: ['今天', '日程', '登记', '工作计划', '统计'],
    };
    for (final MapEntry(key: lang, value: words) in want.entries) {
      appLang.value = lang;
      expect([for (final v in AppView.tabs) v.label], words);
    }
  });

  for (final size in const [
    Size(390, 844),
    Size(844, 390),
    Size(800, 1280),
    Size(1280, 800),
  ]) {
    testWidgets('the pick bar: none before picking; then along the foot, '
        '✕ at the right margin; the timer over it ($size)', (t) async {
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
      final lying = size.width > size.height;
      expect(bar.bottom, lying ? size.height : size.height - AppFrame.tabRow);
      final pill = t.getRect(find.byKey(const Key('timer-pill')));
      expect(pill.bottom, lessThan(bar.top));
      // The bar's side padding is 14: ✕ sits against it.
      expect(
        t.getTopRight(find.byKey(const Key('pick-clear'))).dx,
        size.width - 14,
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
