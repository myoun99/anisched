import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

/// The register's new work (유저 2026-12-01): its stage list picked
/// beside 「새로 만들기」 — only when there is more than one; editing
/// them is settings'.
final now = DateTime(2026, 11, 27, 14);

void main() {
  Future<void> openWorks(WidgetTester t) async {
    await t.tap(find.byKey(const Key('pick-work')));
    await t.pumpAndSettle();
  }

  Future<(CatalogueStore, int?)> pump(
    WidgetTester t, {
    bool second = true,
  }) async {
    t.view.physicalSize = const Size(412, 915);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = sampleCatalogue(now);
    final film = second ? store.createPreset('극장판', ['LO', '원화']) : null;
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AppShell(
          initialView: AppView.register,
          reader: SyncCatalogueReader(store),
          store: store,
          clock: () => now,
        ),
      ),
    );
    await t.pumpAndSettle();
    return (store, film);
  }

  testWidgets('one preset: no chip, the list as before', (t) async {
    await pump(t, second: false);
    await openWorks(t);
    expect(find.byKey(const Key('pick-create')), findsOneWidget);
    expect(find.byKey(const Key('new-work-preset')), findsNothing);
  });

  testWidgets('two: the default shown; another picked, the new work takes '
      'its stages', (t) async {
    final (store, film) = await pump(t);
    await openWorks(t);
    final chip = find.byKey(const Key('new-work-preset'));
    expect(chip, findsOneWidget);
    expect(
      find.descendant(of: chip, matching: find.text('기본')),
      findsOneWidget,
    );
    await t.tap(chip);
    await t.pumpAndSettle();
    await t.tap(find.byKey(Key('new-work-preset-$film')));
    await t.pumpAndSettle();
    expect(
      find.descendant(of: chip, matching: find.text('극장판')),
      findsOneWidget,
      reason: 'still in the list, the pick shown',
    );
    await t.enterText(find.byKey(const Key('pick-search')), '새 작품');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pick-create')));
    await t.pumpAndSettle();
    final w = store.works().firstWhere((w) => w.title == '새 작품');
    expect(store.stages(w.id).map((s) => s.name), ['LO', '원화']);
  });

  testWidgets('the menu\'s last line goes to settings', (t) async {
    await pump(t);
    await openWorks(t);
    await t.tap(find.byKey(const Key('new-work-preset')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('new-work-preset-edit')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('pick-create')), findsNothing);
    expect(find.byKey(const Key('stage-presets')), findsOneWidget);
  });
}
