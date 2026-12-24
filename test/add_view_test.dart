import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:flutter/material.dart' hide UndoHistory;
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

/// ＋ (docs/redesign): work, an event, days off; and 「회사와 작품」.
void main() {
  Future<CatalogueStore> pump(
    WidgetTester t, {
    Size size = const Size(390, 844),
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = sampleCatalogue(now);
    final history = UndoHistory.attach(store.db);
    addTearDown(history.detach);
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
    await t.pump();
    await t.pump();
    return store;
  }

  Future<void> tap(WidgetTester t, String key) async {
    final f = find.byKey(Key(key)).hitTestable().first;
    await t.tap(f);
    await t.pump();
    await t.pump();
  }

  final (from, to) = (DateTime(2026, 11), DateTime(2027, 2));
  List<EventRow> events(CatalogueStore s) => [
    ...?s.events(from: from, to: to)[null],
  ];

  Finder foot() => find.byKey(const Key('register')).hitTestable();
  String sum(WidgetTester t) => t
      .widget<RichText>(
        find
            .descendant(
              of: find.byKey(const Key('register-sum')).hitTestable(),
              matching: find.byType(RichText),
            )
            .first,
      )
      .text
      .toPlainText();

  testWidgets('a title pressed fills in where its work is', (t) async {
    final store = await pump(t);
    expect(sum(t), '작품 고르기', reason: 'the first thing still to choose');
    final g = store.partGroups().firstWhere((g) => g.kind == GroupKind.part);
    final chip = find.byKey(Key('recent-work-${g.workId}'));
    await t.ensureVisible(chip);
    await t.pump();
    await t.tap(chip);
    await t.pumpAndSettle();
    expect(sum(t), '컷 고르기');
    final first = find.byKey(const Key('reg-first'));
    await t.ensureVisible(first);
    await t.enterText(find.byKey(const Key('reg-first')), '901');
    await t.enterText(find.byKey(const Key('reg-last')), '903');
    await t.pump();
    await t.ensureVisible(find.byKey(const Key('cut-add-range')));
    await t.pump();
    await tap(t, 'cut-add-range');
    expect(sum(t), contains('3 cut'));
    expect(sum(t), startsWith(g.workTitle));
    final before = store.taskRows(includeDone: true).length;
    await t.tap(foot());
    await t.pump();
    expect(store.taskRows(includeDone: true).length, before + 3);
  });

  testWidgets('an event goes on a card\'s bar, or on the ruler', (t) async {
    final store = await pump(t);
    final g = store.partGroups().firstWhere((g) => g.live);
    List<EventRow> onCard() => [
      ...?store.cardEvents(from: from, to: to)[g.key],
    ];
    final had = onCard().length;
    await tap(t, 'add-event');
    expect(t.widget<FilledButton>(foot()).onPressed, isNull);
    await t.enterText(
      find.byKey(const Key('event-title')).hitTestable(),
      '작화 회의',
    );
    await t.pump();
    await tap(t, 'event-card');
    await t.ensureVisible(find.byKey(Key('pick-card-${g.key}')));
    await tap(t, 'pick-card-${g.key}');
    await t.tap(foot());
    await t.pump();
    await t.pump();
    expect(onCard(), hasLength(had + 1));
    expect(onCard().map((e) => e.title), contains('작화 회의'));
    // The notice takes it back.
    await t.pump(const Duration(milliseconds: 400));
    await tap(t, 'done-undo');
    expect(onCard(), hasLength(had));
  });

  testWidgets('days off: a stretch in one go, no name asked', (t) async {
    final store = await pump(t);
    await tap(t, 'add-dayOff');
    await tap(t, 'event-to');
    await t.tap(find.text('29').last);
    await t.pump();
    await t.tap(find.text('OK'));
    await t.pump();
    await t.pump();
    await t.tap(foot());
    await t.pump();
    final off = [
      for (final e in events(store))
        if (e.rest) e,
    ];
    expect([for (final e in off) e.date.day], containsAll([27, 28, 29]));
  });

  testWidgets('what was typed waits while another form is in sight', (t) async {
    await pump(t);
    await tap(t, 'add-event');
    final title = find.byKey(const Key('event-title')).hitTestable();
    await t.enterText(title, '더빙');
    await tap(t, 'add-work');
    expect(title, findsNothing);
    await tap(t, 'add-event');
    expect(t.widget<TextField>(title).controller!.text, '더빙');
  });

  // The pill lay over the fields and 「추가」 (유저 screen, 2026-12-24).
  for (final size in const [Size(390, 844), Size(844, 390)]) {
    testWidgets('at $size the pill steps aside while a field is typed in', (
      t,
    ) async {
      await pump(t, size: size);
      final pill = find.byKey(const Key('timer-pill'));
      final field = find.byKey(const Key('reg-first'));
      await t.ensureVisible(field);
      await t.pump();
      expect(pill, findsOneWidget);
      await t.showKeyboard(field);
      t.view.viewInsets = FakeViewPadding(bottom: size.height * 0.45);
      addTearDown(t.view.resetViewInsets);
      await t.pumpAndSettle();
      expect(pill, findsNothing);
      // What is typed in and the button are over the keyboard.
      final keys = size.height * 0.55;
      expect(t.getRect(field).bottom, lessThanOrEqualTo(keys));
      expect(t.getRect(foot()).bottom, lessThanOrEqualTo(keys));
      expect(
        t.getRect(field).bottom,
        lessThanOrEqualTo(
          t.getRect(find.byKey(const Key('register-actions'))).top,
        ),
      );
      FocusManager.instance.primaryFocus?.unfocus();
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      expect(pill, findsOneWidget);
    });
  }

  testWidgets('scrolled to its end, the form is clear of the pill', (t) async {
    await pump(t);
    final last = find.byKey(const Key('cut-add-one'));
    await t.drag(
      find.byKey(const Key('reg-sec-dates')),
      const Offset(0, -2000),
    );
    await t.pumpAndSettle();
    expect(
      t.getRect(last).bottom,
      lessThan(t.getRect(find.byKey(const Key('timer-pill'))).top),
    );
  });

  group('회사와 작품', () {
    Future<void> openNames(WidgetTester t) async {
      await tap(t, 'file-menu');
      await t.ensureVisible(find.byKey(const Key('menu-names')));
      await tap(t, 'menu-names');
      await t.pump();
      expect(find.byKey(const Key('names-window')), findsOneWidget);
    }

    testWidgets('down from a title to its parts, and a part renamed', (
      t,
    ) async {
      final store = await pump(t);
      final g = store.partGroups().firstWhere((g) => g.kind == GroupKind.part);
      await openNames(t);
      await t.tap(find.text(g.workTitle).last);
      await t.pump();
      await t.pump();
      await t.tap(find.text(g.episodeNumber).last);
      await t.pump();
      await t.pump();
      await tap(t, 'preset-rename-${g.partLabel}');
      await t.enterText(find.byKey(Key('preset-name-${g.partLabel}')), 'Z');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      await t.pump();
      expect(
        store.partGroups().firstWhere((x) => x.partId == g.partId).partLabel,
        'Z',
      );
      expect(find.text('Z'), findsWidgets);
      await tap(t, 'names-back');
      expect(find.text(g.episodeNumber), findsWidgets);
    });

    testWidgets('a client renamed shows its new name at once', (t) async {
      final store = await pump(t);
      final c = store.searchClients('').first;
      await openNames(t);
      await tap(t, 'names-clients');
      await tap(t, 'preset-rename-${c.id}');
      await t.enterText(find.byKey(Key('preset-name-${c.id}')), '새 회사');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      await t.pump();
      expect(find.text('새 회사'), findsWidgets);
      expect(
        store.searchClients('').firstWhere((x) => x.id == c.id).name,
        '새 회사',
      );
    });
  });
}
