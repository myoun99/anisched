import 'dart:io';
import 'dart:ui' as ui;

import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/work_timer.dart';
import 'package:anisched/src/ui/format.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/text/strings.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/views/work_time_card.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/capture/capture_test.dart' show loadFonts;
import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

/// The example catalogue with the timer run on it: Monday to Friday
/// 09:00–12:00 on one card, and Friday 12:30–14:00 on another.
(CatalogueStore, PartGroup, PartGroup) timed() {
  final store = sampleCatalogue(now);
  final timer = WorkTimerStore(store.db, clock: () => now);
  final groups = store.partGroups();
  final a = groups.first;
  final b = groups.firstWhere((g) => g.stageName != a.stageName);
  for (var d = 23; d <= 27; d++) {
    timer.addInterval(
      taskId: a.tasks.first.id,
      start: DateTime(2026, 11, d, 9),
      stop: DateTime(2026, 11, d, 12),
    );
  }
  timer.addInterval(
    taskId: b.tasks.first.id,
    start: DateTime(2026, 11, 27, 12, 30),
    stop: DateTime(2026, 11, 27, 14),
  );
  return (store, a, b);
}

Future<(CatalogueStore, PartGroup, PartGroup)> pumpCard(
  WidgetTester t,
  Size size, {
  int? goalMinutes,
  int? clientId,
  int? workId,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final (store, a, b) = timed();
  store.settings.dailyGoalMinutes = goalMinutes;
  final reader = SyncCatalogueReader(store);
  await t.pumpWidget(
    MaterialApp(
      // A card of its own each time (it keeps what it read).
      key: UniqueKey(),
      theme: AppTheme.light(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: RepaintBoundary(
            key: const Key('shot'),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: WorkTimeCard(
                now: now,
                reader: reader,
                clientId: clientId,
                workId: workId,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return (store, a, b);
}

String range(WidgetTester t) =>
    t.widget<Text>(find.byKey(const Key('wt-range'))).data!;

/// The middle of the bars' column for Friday the 27th (the fifth).
Offset friday(WidgetTester t) {
  final bars = t.getRect(find.byKey(const Key('wt-bars')));
  return Offset(bars.left + 26 + (bars.width - 26) / 7 * 4.5, bars.center.dy);
}

void main() {
  testWidgets('a week of bars: total and average; a bar opens its day, the '
      'same day shuts it', (t) async {
    final (_, a, b) = await pumpCard(t, const Size(390, 844));
    // 11/23 (Mon) – 11/29: five days worked, 16h30 in all.
    expect(range(t), '11/23 – 11/29');
    expect(find.text('16시간 30분'), findsOneWidget);
    expect(find.text('3시간 18분'), findsOneWidget);
    expect(find.byKey(const Key('wt-day')), findsNothing);
    await t.tapAt(friday(t));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('wt-day')), findsOneWidget);
    expect(find.text(formatDate(DateTime(2026, 11, 27))), findsOneWidget);
    expect(
      t.widget<Text>(find.byKey(const Key('wt-day-total'))).data,
      '4시간 30분',
    );
    final day = find.byKey(const Key('wt-day'));
    for (final g in [a, b]) {
      expect(
        find.descendant(of: day, matching: find.text(stageText(g.stageName))),
        findsOneWidget,
      );
    }
    expect(find.textContaining('09:00–12:00'), findsOneWidget);
    expect(find.textContaining('12:30–14:00'), findsOneWidget);
    await t.tapAt(friday(t));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('wt-day')), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('the split and the look are switched by icons; the opened day '
      'follows the split', (t) async {
    final (_, a, _) = await pumpCard(t, const Size(390, 844));
    await t.tapAt(friday(t));
    await t.pumpAndSettle();
    final day = find.byKey(const Key('wt-day'));
    await t.tap(find.byKey(const Key('wt-split-work')));
    await t.pumpAndSettle();
    // A row a card: both of that day's are the one work's.
    expect(
      find.descendant(of: day, matching: find.text(a.workTitle)),
      findsWidgets,
    );
    // The calendar keeps the day opened: the one widget under both.
    await t.tap(find.byKey(const Key('wt-look-calendar')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('wt-bars')), findsNothing);
    expect(find.byKey(const Key('wt-calendar')), findsOneWidget);
    expect(find.byKey(const Key('wt-day')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('week, month and year, a page at a time', (t) async {
    await pumpCard(t, const Size(390, 844));
    await t.tap(find.byKey(const Key('wt-back')));
    await t.pumpAndSettle();
    expect(range(t), '11/16 – 11/22');
    expect(find.text('0분'), findsOneWidget, reason: 'nothing that week');
    await t.tap(find.byKey(const Key('wt-span-month')));
    await t.pumpAndSettle();
    expect(range(t), '2026/11');
    await t.tap(find.byKey(const Key('wt-on')));
    await t.pumpAndSettle();
    expect(range(t), '2026/12');
    await t.tap(find.byKey(const Key('wt-span-year')));
    await t.pumpAndSettle();
    expect(range(t), '2026');
    expect(find.text('16시간 30분'), findsOneWidget);
    // A month's calendar: a cell picked opens its day.
    await t.tap(find.byKey(const Key('wt-span-month')));
    await t.tap(find.byKey(const Key('wt-look-calendar')));
    await t.pumpAndSettle();
    final cal = t.getRect(find.byKey(const Key('wt-calendar')));
    // The second week's Tuesday: a day whatever weekday the month starts on.
    await t.tapAt(Offset(cal.left + cal.width / 7 * 1.5, cal.top + 16 + 60));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('wt-day')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('the goal of the settings is a figure and a line of its own', (
    t,
  ) async {
    await pumpCard(t, const Size(390, 844));
    expect(find.text('목표'), findsNothing);
    await pumpCard(t, const Size(390, 844), goalMinutes: 360);
    expect(find.text('목표'), findsOneWidget);
    expect(find.text('6시간'), findsOneWidget);
  });

  // The tab's filter is the card's too (관제 2026-11-30): another work's
  // time is not counted.
  testWidgets('the tab\'s work filter narrows the card', (t) async {
    final (store, a, _) = await pumpCard(t, const Size(390, 844));
    expect(find.text('16시간 30분'), findsOneWidget);
    final other = store.works().firstWhere((w) => w.id != a.workId);
    await pumpCard(t, const Size(390, 844), workId: other.id);
    expect(find.text('16시간 30분'), findsNothing);
    expect(find.text('0분'), findsOneWidget);
    await pumpCard(t, const Size(390, 844), workId: a.workId);
    expect(find.text('16시간 30분'), findsOneWidget);
  });

  // The colours' names stay shut until asked for; a mouse resting on a
  // day says it whole (a calendar's cell holds digits at most).
  testWidgets('the legend opens on its button; a hovered day is said whole', (
    t,
  ) async {
    final (_, a, b) = await pumpCard(t, const Size(390, 844));
    expect(find.byKey(const Key('wt-legend-rows')), findsNothing);
    await t.tap(find.byKey(const Key('wt-legend')));
    await t.pump();
    final legend = find.byKey(const Key('wt-legend-rows'));
    expect(
      find.descendant(
        of: legend,
        matching: find.text('${stageText(a.stageName)}  15시간'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: legend,
        matching: find.text('${stageText(b.stageName)}  1시간 30분'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('wt-hover')), findsNothing);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(friday(t));
    await t.pump();
    expect(
      t.widget<Text>(find.byKey(const Key('wt-hover'))).data,
      '${formatDate(DateTime(2026, 11, 27))}  4시간 30분',
    );
    expect(find.byKey(const Key('wt-day')), findsNothing, reason: 'not opened');
    expect(t.takeException(), isNull);
  });

  // The dashboard's 「오늘 작업」 is the way in (유저 2026-11-30): the
  // statistics tab, the card on this week, today opened.
  testWidgets('the dashboard\'s time today opens today in the card', (t) async {
    t.view.physicalSize = const Size(1280, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    addTearDown(() => workTimeDay.value = null);
    final (store, _, _) = timed();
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
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('dash-worked-open')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('wt-day')).hitTestable(), findsOneWidget);
    expect(range(t), '11/23 – 11/29');
    expect(
      t.widget<Text>(find.byKey(const Key('wt-day-total'))).data,
      '4시간 30분',
    );
    expect(workTimeDay.value, isNull, reason: 'taken');
  });

  // The goal is set in the settings, by 「하루 시작」: a few usual
  // lengths, half an hour either way, or none.
  testWidgets('the day\'s goal is set in the settings', (t) async {
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final (store, _, _) = timed();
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
    await t.pumpAndSettle();
    expect(store.settings.dailyGoalMinutes, isNull);
    Future<void> press(String key) async {
      await t.ensureVisible(find.byKey(Key(key)));
      await t.tap(find.byKey(Key(key)));
      await t.pumpAndSettle();
    }

    await press('goal-6');
    expect(store.settings.dailyGoalMinutes, 360);
    expect(find.text('하루 목표  6시간'), findsOneWidget);
    await press('goal-more');
    expect(store.settings.dailyGoalMinutes, 390);
    expect(find.text('하루 목표  6시간 30분'), findsOneWidget);
    await press('goal-less');
    await press('goal-less');
    expect(store.settings.dailyGoalMinutes, 330);
    await press('goal-none');
    expect(store.settings.dailyGoalMinutes, isNull);
    expect(find.text('하루 목표'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  // Every language, the narrowest phone to a desktop: nothing overflows.
  for (final lang in Lang.values) {
    testWidgets('fits in ${lang.name} at every width', (t) async {
      addTearDown(() => appLang.value = Lang.ko);
      appLang.value = lang;
      for (final size in const [
        Size(320, 700),
        Size(390, 844),
        Size(1280, 800),
      ]) {
        await pumpCard(t, size, goalMinutes: 360);
        await t.tapAt(friday(t));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: '${lang.name} $size');
      }
    });
  }

  // Pictures for the gallery: SHOTS=1 flutter test test/work_time_card_test.dart
  if (Platform.environment['SHOTS'] == '1') {
    setUpAll(loadFonts);
    for (final (name, size, calendar, span) in [
      ('bars-week-phone', const Size(390, 844), false, 'week'),
      ('bars-month-tablet', const Size(800, 900), false, 'month'),
      ('calendar-month-phone', const Size(390, 844), true, 'month'),
      ('calendar-year-desktop', const Size(1280, 800), true, 'year'),
    ]) {
      testWidgets('shot $name', (t) async {
        await pumpCard(t, size, goalMinutes: 360);
        await t.tap(find.byKey(Key('wt-span-$span')));
        await t.pumpAndSettle();
        if (!calendar && span == 'week') {
          await t.tapAt(friday(t));
        }
        if (calendar) await t.tap(find.byKey(const Key('wt-look-calendar')));
        await t.pumpAndSettle();
        final boundary = t.renderObject<RenderRepaintBoundary>(
          find.byKey(const Key('shot')),
        );
        await t.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          Directory('build/captures').createSync(recursive: true);
          File('build/captures/wt-$name.png')
              .writeAsBytesSync(png!.buffer.asUint8List());
        });
      });
    }
  }
}
