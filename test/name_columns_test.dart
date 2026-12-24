// Name columns are as wide as their longest name: with room to spare
// nothing is squeezed (유저 2026-11-29, a Japanese PC: 「LO/…」 cut short
// beside empty space). Seeded roles follow the screen's language.
import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/ui/card_row.dart';
import 'package:anisched/src/ui/fit_text.dart';
import 'package:anisched/src/ui/format.dart';
import 'package:anisched/src/ui/text/strings.dart';
import 'package:anisched/src/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'register_view_test.dart' show pumpRegister, tapIn;

import 'package:anisched/src/ui/shell.dart';

import 'stats_view_test.dart' show pumpStats;

/// Whether [fit] is drawn squeezed: letter gaps tightened or narrowed.
bool squeezed(WidgetTester t, Finder fit) {
  final narrowed = find.descendant(of: fit, matching: find.byType(Transform));
  if (narrowed.evaluate().isNotEmpty) return true;
  final rich = t.widget<RichText>(
    find.descendant(of: fit, matching: find.byType(RichText)).first,
  );
  var tight = false;
  rich.text.visitChildren((s) {
    if ((s.style?.letterSpacing ?? 0) < 0) tight = true;
    return true;
  });
  return tight || (rich.text.style?.letterSpacing ?? 0) < 0;
}

void main() {
  setUp(() => appLang.value = Lang.ja);
  tearDown(() => appLang.value = Lang.ko);

  test('a name column: its widest name, unless that takes too much', () {
    expect(nameColumnWidth(60, 800), 60);
    expect(nameColumnWidth(400, 800), 320, reason: '40% of the row');
    expect(nameColumnWidth(400, 800, share: 0.25), 200);
  });

  test('columns as wanted while they fit; else all give way alike', () {
    expect(fitColumns([60, 40], 300), [60, 40]);
    expect(fitColumns([60, 40], 100), [60, 40]);
    expect(fitColumns([150, 50], 100), [75, 25]);
    expect(fitColumns([10, 10], -5), [0, 0]);
  });

  test('seeded roles in the screen\'s language; typed names as typed', () {
    RoleRow role(String name, String? seed) =>
        (id: 1, name: name, seedKey: seed, stages: const []);
    expect(roleText(role('원화', 'key')), '原画');
    expect(roleText(role('연출', 'direction')), '演出');
    expect(roleText(role('작감', 'animation-director')), '作監');
    expect(roleText(role('총작감', 'chief-animation-director')), '総作監');
    expect(roleText(role('콘티', 'conte')), 'コンテ');
    expect(roleText(role('캐릭터디자인', 'character-design')), S.charDesign.t);
    // One the user made, even with a seeded role's name: as typed.
    expect(roleText(role('원화', null)), '원화');
    expect(roleText(role('내 담당', null)), '내 담당');
    appLang.value = Lang.en;
    expect(roleText(role('작감', 'animation-director')), 'AD');
    appLang.value = Lang.ko;
    expect(roleText(role('작감', 'animation-director')), '작감');
  });

  testWidgets('register, Japanese, wide: role chips in Japanese; stage '
      'names whole and lined up', (t) async {
    await pumpRegister(t, const Size(1280, 800));
    expect(
      t.widget<ToolbarButton>(find.byKey(const Key('role-원화'))).label,
      '原画',
    );
    expect(
      t.widget<ToolbarButton>(find.byKey(const Key('role-작감'))).label,
      '作監',
    );
    // 작감 on too: 「LO/作監」「原画/作監」 join the rows.
    await tapIn(t, find.byKey(const Key('role-작감')));
    final rows = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('reg-stage-dates-'),
    );
    expect(rows.evaluate().length, greaterThanOrEqualTo(3));
    final widths = <double>{};
    for (final row in rows.evaluate()) {
      final name = find
          .descendant(
            of: find.byWidget(row.widget),
            matching: find.byType(FitText),
          )
          .first;
      final label = t.widget<FitText>(name).span.toPlainText();
      expect(squeezed(t, name), isFalse, reason: label);
      widths.add(t.getSize(name).width);
    }
    expect(widths, hasLength(1), reason: 'one column for all rows');
  });

  testWidgets('stats, French, wide: bar names and values whole', (t) async {
    appLang.value = Lang.fr;
    await pumpStats(t, const Size(1280, 900));
    await t.pumpAndSettle();
    // The bar rows' names and values: none squeezed with this much room.
    final rows = find.byWidgetPredicate(
      (w) => w.runtimeType.toString() == '_BarRow',
    );
    expect(rows, findsWidgets);
    final fits = find.descendant(of: rows, matching: find.byType(FitText));
    expect(fits, findsWidgets);
    for (final e in fits.evaluate()) {
      final f = find.byWidget(e.widget);
      if (f.evaluate().length != 1) continue;
      final text = (e.widget as FitText).span.toPlainText();
      expect(squeezed(t, f), isFalse, reason: text);
    }
  });

  testWidgets('dashboard, French, wide: figures whole', (t) async {
    appLang.value = Lang.fr;
    await pumpStats(t, const Size(1280, 900), view: AppView.dashboard);
    await t.pumpAndSettle();
    final lines = find.byWidgetPredicate(
      (w) =>
          w is CardRow &&
          w.key is ValueKey<String> &&
          RegExp('^dash-(due|plan)-')
              .hasMatch((w.key! as ValueKey<String>).value),
    );
    expect(lines, findsWidgets);
    final fits = find.descendant(of: lines, matching: find.byType(FitText));
    for (final e in fits.evaluate()) {
      final f = find.byWidget(e.widget);
      if (f.evaluate().length != 1) continue;
      final text = (e.widget as FitText).span.toPlainText();
      expect(squeezed(t, f), isFalse, reason: text);
    }
  });
}
