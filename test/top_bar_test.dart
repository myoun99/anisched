import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/ui/frame.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/text/strings.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/hands.dart';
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
      await pickRow(
        t,
        find.byWidgetPredicate((w) => '${w.key}'.startsWith("[<'line-")).first,
      );
      await t.pump();
      final bar = t.getRect(find.byKey(const Key('pick-bar')));
      final lying = size.width > size.height;
      expect(bar.bottom, lying ? size.height : size.height - AppFrame.tabRow);
      final pill = t.getRect(find.byKey(const Key('timer-pill')));
      expect(pill.bottom, lessThan(bar.top));
      // ✕ stands first, the tools across the rest of the bar.
      expect(t.getRect(find.byKey(const Key('pick-clear'))).left, bar.left);
      expect(
        t.getRect(find.byKey(const Key('pick-more'))).right,
        closeTo(bar.right, 0.01),
      );
    });
  }
}
