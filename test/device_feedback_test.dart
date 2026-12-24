import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/fold.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/hands.dart';
import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

Future<CatalogueStore> pumpShell(
  WidgetTester t,
  Size size, {
  AppView view = AppView.list,
}) async {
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
  return store;
}

/// Whether the route showing [f] is fully open after one frame.
bool settled(WidgetTester t, Finder f) =>
    ModalRoute.of(t.element(f))!.animation!.status == AnimationStatus.completed;

void main() {
  setUp(() {
    Folds.newCuts.value = true;
  });

  testWidgets('the view window opens and closes with no transition', (t) async {
    await pumpShell(t, const Size(390, 844));
    await t.tap(find.byKey(const Key('view-button')));
    await t.pump();
    expect(find.text('3일 안'), findsOneWidget);
    expect(settled(t, find.text('3일 안')), isTrue);
    await t.tap(find.byKey(const Key('window-close')));
    await t.pump();
    expect(find.text('2주 안'), findsNothing, reason: 'gone in one frame');
  });

  testWidgets('pick fields and date pickers open with no transition', (
    t,
  ) async {
    await pumpShell(t, const Size(1280, 800), view: AppView.register);
    await t.tap(find.byKey(const Key('pick-work')));
    await t.pump();
    expect(settled(t, find.byKey(const Key('pick-search'))), isTrue);
    await t.tapAt(const Offset(5, 5));
    await t.pump();
    expect(find.byKey(const Key('pick-search')), findsNothing);
    await t.tap(
      find
          .byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith('reg-due-'),
          )
          .first,
    );
    await t.pump();
    expect(settled(t, find.byType(DatePickerDialog)), isTrue);
  });

  // The picked-task actions sit in the app-name bar, icon and name each,
  // as many as fit in pickPriority order; the rest wait behind ⋯. The
  // narrowest phone held upright and sideways (the bar shares the row
  // with the view switcher there) and a desktop.
  Future<void> pickOne(WidgetTester t) async {
    await pickRow(
      t,
      find
          .byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith('line-'),
          )
          .first,
    );
    await t.pump();
  }

  // The pick bar sits at the bottom, over the timer (유저 2026-11-29).
  void onBar(WidgetTester t, Size size, String key) {
    final bar = t.getRect(find.byKey(const Key('pick-bar')));
    final r = t.getRect(find.byKey(Key(key)));
    expect(r.top, greaterThanOrEqualTo(bar.top), reason: key);
    expect(r.bottom, lessThanOrEqualTo(bar.bottom), reason: key);
    expect(r.right, lessThanOrEqualTo(size.width), reason: key);
    expect(r.left, greaterThanOrEqualTo(0), reason: key);
  }

  // The four things done most by their names on the bar, the rest by
  // theirs in 「더 보기」 (docs/redesign) — the same on every screen.
  for (final size in const [Size(320, 568), Size(390, 844), Size(844, 390)]) {
    testWidgets('at $size the bar holds four and the rest is one press on', (
      t,
    ) async {
      await pumpShell(t, size);
      expect(find.byKey(const Key('pick-clear')), findsNothing);
      await pickOne(t);
      for (final key in const [
        'picked-count',
        'apply-submitted',
        'pick-due',
        'pick-plan',
        'pick-archive',
        'pick-more',
        'pick-clear',
      ]) {
        onBar(t, size, key);
      }
      await t.tap(find.byKey(const Key('pick-more')));
      await t.pump();
      for (final key in const [
        'apply-in_progress',
        'apply-retake',
        'apply-received',
        'pick-edit',
        'pick-share',
        'pick-hold',
        'pick-handed-in',
        'pick-rename',
        'pick-drop',
        'pick-takeout',
        'pick-delete',
      ]) {
        await t.ensureVisible(find.byKey(Key(key)));
      }
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('an action of 「더 보기」 acts, with its undo', (t) async {
    final store = await pumpShell(t, const Size(390, 844));
    final g = store.partGroups().firstWhere((g) => g.inHand > 0);
    await pickRow(t, find.byKey(Key('line-${g.key}')).first);
    await pickDo(t, 'apply-retake');
    final after = store
        .partGroups(includeDone: true)
        .firstWhere((x) => x.key == g.key);
    expect(after.tasks.every((x) => x.status == TaskStatus.retake), isTrue);
    expect(find.byKey(const Key('done-snack')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('picked cards go into the plan, and off it', (t) async {
    final store = await pumpShell(t, const Size(390, 844));
    final g = store.partGroups().firstWhere((g) => g.unplanned);
    PartGroup now() => store.partGroups().firstWhere((x) => x.key == g.key);
    final line = find.byKey(Key('line-${g.key}'));
    await t.ensureVisible(line.first);
    await pickRow(t, line.first);
    await pickDo(t, 'pick-plan');
    expect(now().unplanned, isFalse);
    await t.ensureVisible(line.first);
    await pickRow(t, line.first);
    await pickDo(t, 'pick-plan');
    expect(now().unplanned, isTrue);
  });

  testWidgets('tapping outside a number field ends editing', (t) async {
    await pumpShell(t, const Size(390, 844), view: AppView.register);
    final count = find.byKey(const Key('reg-last'));
    // Mid-screen, with room above it to tap outside.
    await Scrollable.ensureVisible(t.element(count), alignment: 0.5);
    await t.pump();
    await t.tap(count);
    await t.pump();
    expect(FocusManager.instance.primaryFocus?.context?.widget, isNotNull);
    expect(t.testTextInput.isVisible, isTrue);
    // A sure empty spot outside the field: the cut card's title.
    await t.tap(find.text('등록할 컷'));
    await t.pump();
    expect(t.testTextInput.isVisible, isFalse);
  });
}
