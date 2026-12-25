// The timer's pill, dragged about (유저 2026-12-24: 「타이머 알약은 끌어서
// 다른 곳으로 옮길 수 있게」).
import 'dart:ui' show PointerDeviceKind;

import 'package:anisched/src/controllers/timer_cut.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/device_settings.dart';
import 'package:anisched/src/services/work_timer.dart';
import 'package:anisched/src/ui/frame.dart';
import 'package:anisched/src/ui/notice.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/layout_check.dart';
import 'support/navigate.dart';
import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);
const _phone = Size(390, 844);
const _m = PillArea.margin;

Future<WorkTimerStore> pump(WidgetTester t, {Size size = _phone}) async {
  t.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(t.view.reset);
  addTearDown(() => pillPlace.value = defaultPillPlace);
  final store = sampleCatalogue(now);
  store.setTimerTarget(store.taskRows().first.id);
  final timer = WorkTimerStore(store.db, clock: () => now);
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: AppShell(
        initialView: AppView.dashboard,
        reader: SyncCatalogueReader(store),
        store: store,
        timer: timer,
        clock: () => now,
      ),
    ),
  );
  await t.pump();
  await t.pump();
  return timer;
}

Rect pill(WidgetTester t) => t.getRect(find.byKey(const Key('timer-pill')));
final toggle = find.byKey(const Key('timer-toggle'));

/// The room the pill has: under the head, over the tabs.
final room = Rect.fromLTRB(
  0,
  AppHead.height,
  _phone.width,
  _phone.height - AppFrame.tabRow,
);

void main() {
  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets('dragged at once by its button (${kind.name}): follows, then '
        'keeps to the nearer side; the button is not pressed', (t) async {
      final timer = await pump(t);
      final from = pill(t);
      expect(from.right, room.right - _m);
      expect(from.bottom, room.bottom - _m);
      final g = await t.startGesture(t.getCenter(toggle), kind: kind);
      await g.moveBy(const Offset(-5, -100));
      await t.pump();
      await g.moveBy(const Offset(-5, -200));
      await t.pump();
      expect(pill(t).topLeft - from.topLeft, const Offset(-10, -300));
      await g.up();
      await t.pump();
      final to = pill(t);
      expect(to.right, room.right - _m, reason: 'the right is nearer');
      expect(to.top, moreOrLessEquals(from.top - 300, epsilon: 0.5));
      expect(timer.running(), isNull, reason: 'a drag is not a press');
      expect(find.byKey(const Key('timer-window')), findsNothing);
      await t.drag(toggle, const Offset(-300, 0), kind: kind);
      await t.pump();
      expect(pill(t).left, _m, reason: 'the left is nearer');
      expect(timer.running(), isNull);
      // A press, trembling a little, still is one.
      final p = await t.startGesture(t.getCenter(toggle), kind: kind);
      await p.moveBy(const Offset(3, 2));
      await p.up();
      await t.pump();
      expect(timer.running(), isNotNull);
      await t.tap(toggle);
      await t.pump();
    });
  }

  testWidgets('never out of the screen\'s room: not over the head, nor the '
      'tabs', (t) async {
    await pump(t);
    for (final way in const [Offset(-900, -900), Offset(900, 900)]) {
      await t.drag(find.byKey(const Key('timer-name')), way);
      await t.pump();
      final r = pill(t);
      expect(r.top, greaterThanOrEqualTo(room.top + _m));
      expect(r.bottom, lessThanOrEqualTo(room.bottom - _m));
      expect(r.left, greaterThanOrEqualTo(_m));
      expect(r.right, lessThanOrEqualTo(room.right - _m));
      expect(layoutTroubles(t), isEmpty);
    }
  });

  testWidgets('the same place on every screen; in when the room shrinks, '
      'back when it grows', (t) async {
    await pump(t);
    pillPlace.value = (left: true, down: 0.8);
    await t.pump();
    final at = pill(t);
    await goTo(t, AppView.stats);
    expect(pill(t), at);
    // Lying: the same side and share of a lower room.
    t.view.physicalSize = const Size(844, 390);
    await t.pump();
    expect(pill(t).left, AppFrame.tabRail + _m);
    expect(layoutTroubles(t), isEmpty);
    // The keyboard leaves little.
    t.view.viewInsets = const FakeViewPadding(bottom: 210);
    await t.pump();
    expect(t.takeException(), isNull);
    t.view.viewInsets = FakeViewPadding.zero;
    t.view.physicalSize = _phone;
    await t.pump();
    expect(pill(t), at);
  });

  testWidgets('a notice stands clear of it, wherever it is', (t) async {
    await pump(t);
    for (final down in [1.0, 0.95, 0.9, 0.85, 0.5, 0.0]) {
      for (final left in [true, false]) {
        pillPlace.value = (left: left, down: down);
        await t.pump();
        showNotice(
          t.element(find.byType(AppShell)),
          '빼기 · 3 cut',
          action: (label: '되돌리기', onPressed: () {}, key: null),
        );
        await t.pumpAndSettle();
        final bar = t.getRect(
          find
              .descendant(
                of: find.byType(SnackBar),
                matching: find.byType(Material),
              )
              .first,
        );
        expect(bar.overlaps(pill(t)), isFalse, reason: '$down $bar');
        expect(bar.bottom, lessThanOrEqualTo(room.bottom));
        expect(bar.top, greaterThan(room.top));
        expect(toggle.hitTestable(), findsOneWidget);
      }
    }
  });

  // 관제 2026-12-24: a notice across the whole of a lying screen.
  testWidgets('a notice is as wide as its words; lying, it stands beside the '
      'pill', (t) async {
    await pump(t);
    t.view.physicalSize = const Size(844, 390);
    await t.pump();
    for (final left in [true, false]) {
      pillPlace.value = (left: left, down: 1);
      await t.pump();
      showNotice(
        t.element(find.byType(AppShell)),
        '빼기 · 3 cut',
        action: (label: '되돌리기', onPressed: () {}, key: null),
      );
      await t.pumpAndSettle();
      final bar = t.getRect(
        find
            .descendant(
              of: find.byType(SnackBar),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(bar.width, lessThan(320));
      expect(bar.bottom, closeTo(pill(t).bottom, 0.5));
      expect(bar.overlaps(pill(t)), isFalse);
      expect(t.getSize(find.text('빼기 · 3 cut')).height, lessThan(24));
    }
  });

  // 유저 2026-12-25: a notice in the middle of the screen is in the way.
  for (final (size, view) in [
    (_phone, AppView.timeline),
    (_phone, AppView.work),
    (const Size(844, 390), AppView.work),
    (const Size(1280, 800), AppView.timeline),
  ]) {
    testWidgets('with a card open the notice is at the screen\'s foot '
        '(${size.width.round()}, ${view.name})', (t) async {
      await pump(t, size: size);
      await goTo(t, view);
      final prefix = view == AppView.work ? 'work-bar-' : 'tl-bar-';
      final bar = find
          .byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith(prefix),
          )
          .hitTestable()
          .first;
      await t.tapAt(t.getCenter(bar));
      await t.pump();
      expect(find.byKey(const Key('card-panel')), findsOneWidget);
      showNotice(
        t.element(find.byType(AppShell)),
        '완료 · C033',
        action: (label: '되돌리기', onPressed: () {}, key: null),
      );
      await t.pumpAndSettle();
      final box = t.getRect(
        find
            .descendant(
              of: find.byType(SnackBar),
              matching: find.byType(Material),
            )
            .first,
      );
      final foot = size.width > size.height
          ? size.height
          : size.height - AppFrame.tabRow;
      expect(box.bottom, closeTo(foot - _m, 1));
      expect(box.height, lessThan(60), reason: 'one line');
      expect(box.overlaps(pill(t)), isFalse);
    });
  }
}
