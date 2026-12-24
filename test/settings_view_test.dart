import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/cut_add_tools.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

void main() {
  // The settings are built by the very press that asks for their days off.
  testWidgets('the menu\'s days off come into sight, first time and after', (
    t,
  ) async {
    t.view.physicalSize = const Size(844, 390);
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
    for (final time in ['first', 'again']) {
      await t.tap(find.byKey(const Key('file-menu')));
      await t.pump();
      await t.ensureVisible(find.byKey(const Key('menu-days-off')));
      await t.pump();
      await t.tap(find.byKey(const Key('menu-days-off')));
      await t.pumpAndSettle();
      expect(
        find.byKey(const Key('rest-1')).hitTestable(),
        findsOneWidget,
        reason: time,
      );
      await t.tap(find.byKey(const Key('head-back')));
      await t.pump();
    }
  });

  // Other sizes and languages: language_test.
  for (final size in const [Size(412, 915)]) {
    testWidgets('settings write through and lay out at $size', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final store = sampleCatalogue(now);
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AppShell(
            initialView: AppView.settings,
            reader: SyncCatalogueReader(store),
            store: store,
            clock: () => now,
          ),
        ),
      );
      await t.pump();
      expect(t.takeException(), isNull);
      await t.ensureVisible(find.byKey(const Key('rest-3')));
      await t.pump();
      await t.tap(find.byKey(const Key('rest-3')));
      await t.pump();
      expect(store.settings.restWeekdays, {3, 6, 7});
    });
  }

  testWidgets('the 화면 row switches light and dark', (t) async {
    final store = sampleCatalogue(now);
    await t.pumpWidget(
      ValueListenableBuilder<ThemeMode>(
        valueListenable: themeModeSetting,
        builder: (context, mode, _) => MaterialApp(
          themeMode: mode,
          themeAnimationDuration: Duration.zero,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          home: AppShell(
            initialView: AppView.settings,
            reader: SyncCatalogueReader(store),
            store: store,
            clock: () => now,
          ),
        ),
      ),
    );
    await t.pump();
    await t.tap(find.byKey(const Key('theme-dark')));
    await t.pump();
    expect(
      Theme.of(t.element(find.byType(AppShell))).brightness,
      Brightness.dark,
    );
    await t.tap(find.byKey(const Key('theme-light')));
    await t.pump();
    expect(
      Theme.of(t.element(find.byType(AppShell))).brightness,
      Brightness.light,
    );
    themeModeSetting.value = ThemeMode.system;
  });

  testWidgets('표기 sets the cut and episode styles, with a preview', (t) async {
    t.view.physicalSize = const Size(1440, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = sampleCatalogue(now);
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AppShell(
          initialView: AppView.settings,
          reader: SyncCatalogueReader(store),
          store: store,
          clock: () => now,
        ),
      ),
    );
    await t.pump();
    expect(find.text('C001 · #07'), findsOneWidget);
    final field = find.byKey(const Key('cut-digits-field'));
    await t.ensureVisible(field);
    // Typed like the register's first-cut field: digits in a pill.
    expect(
      find.ancestor(of: field, matching: find.byType(CutToolPill)),
      findsOneWidget,
    );
    await t.enterText(field, '4');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    await t.ensureVisible(find.byKey(const Key('episode-prefix-none')));
    await t.tap(find.byKey(const Key('episode-prefix-none')));
    await t.pump();
    expect(store.settings.cutStyle, (prefix: 'C', digits: 4));
    expect(store.settings.episodeStyle.prefix, '');
    expect(find.text('C0001 · 07'), findsOneWidget);
    // Out of 1–6: back to what it was, nothing saved.
    await t.enterText(field, '9');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(store.settings.cutStyle.digits, 4);
    expect(t.widget<TextField>(field).controller!.text, '4');
    await t.enterText(field, '0');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump();
    expect(store.settings.cutStyle.digits, 4);
    expect(t.widget<TextField>(field).controller!.text, '4');
  });
}
