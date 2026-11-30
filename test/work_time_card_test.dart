import 'dart:io';
import 'dart:ui' as ui;

import 'package:anisched/src/ui/format.dart';
import 'package:anisched/src/ui/text/strings.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:anisched/src/ui/views/work_time_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/capture/capture_test.dart' show loadFonts;

final now = DateTime(2026, 11, 27, 14);

const _green = Color(0xFFB5FDB0);
const _cream = Color(0xFFFFFDF7);
const _violet = Color(0xFFD1BAF7);

/// Every day but Sundays: 3h of one share, 1h30 of another (the names
/// by what the time is split by).
Future<List<WorkDayTime>> days(
  DateTime from,
  DateTime to,
  WorkSplit by,
) async => [
  for (var d = from; d.isBefore(to); d = DateTime(d.year, d.month, d.day + 1))
    (
      day: d,
      kind: d.weekday == DateTime.sunday ? DayKind.rest : DayKind.plain,
      shares: d.weekday == DateTime.sunday || d.isAfter(now)
          ? const <WorkShare>[]
          : [
              (
                key: 'a',
                name: '${by.name}-A',
                color: _green,
                time: const Duration(hours: 3),
              ),
              (
                key: 'b',
                name: '${by.name}-B',
                color: _cream,
                time: const Duration(hours: 1, minutes: 30),
              ),
            ],
    ),
];

Future<WorkDayDetail> detail(DateTime day, WorkSplit by) async => (
  stretches: [
    (
      start: DateTime(day.year, day.month, day.day, 9, 10),
      end: DateTime(day.year, day.month, day.day, 12, 10),
      key: 'a',
    ),
    (
      start: DateTime(day.year, day.month, day.day, 22),
      end: DateTime(day.year, day.month, day.day, 23, 30),
      key: 'b',
    ),
  ],
  cards: [
    (
      share: (
        key: 'a',
        name: '${by.name}-A',
        color: _green,
        time: const Duration(hours: 3),
      ),
      title: '별빛 정류장 #07 A파트',
    ),
    (
      share: (
        key: 'b',
        name: '${by.name}-B',
        color: _violet,
        time: const Duration(hours: 1, minutes: 30),
      ),
      title: '여름 끝에서 MV',
    ),
  ],
);

Future<void> pumpCard(WidgetTester t, Size size, {Duration? goal}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: RepaintBoundary(
            key: const Key('shot'),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: WorkTimeCard(
                now: now,
                days: days,
                detail: detail,
                goal: goal,
                dayStartMinutes: 300,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

String range(WidgetTester t) =>
    t.widget<Text>(find.byKey(const Key('wt-range'))).data!;

void main() {
  testWidgets('a week of bars: total and average; a bar opens its day, the '
      'same day shuts it', (t) async {
    await pumpCard(t, const Size(390, 844));
    // 11/23 (Mon) – 11/29: five days worked up to the 27th.
    expect(range(t), '11/23 – 11/29');
    expect(find.text('22시간 30분'), findsOneWidget);
    expect(find.text('4시간 30분'), findsOneWidget);
    expect(find.byKey(const Key('wt-day')), findsNothing);
    final bars = t.getRect(find.byKey(const Key('wt-bars')));
    // The fifth column: Friday the 27th.
    final friday = Offset(
      bars.left + 26 + (bars.width - 26) / 7 * 4.5,
      bars.center.dy,
    );
    await t.tapAt(friday);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('wt-day')), findsOneWidget);
    expect(find.text(formatDate(DateTime(2026, 11, 27))), findsOneWidget);
    expect(
      t.widget<Text>(find.byKey(const Key('wt-day-total'))).data,
      '4시간 30분',
    );
    expect(find.text('stage-A'), findsOneWidget);
    expect(find.textContaining('09:10–12:10'), findsOneWidget);
    await t.tapAt(friday);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('wt-day')), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('the split and the look are switched by icons; the opened day '
      'follows the split', (t) async {
    await pumpCard(t, const Size(390, 844));
    final bars = t.getRect(find.byKey(const Key('wt-bars')));
    await t.tapAt(
      Offset(bars.left + 26 + (bars.width - 26) / 7 * 4.5, bars.center.dy),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('wt-split-client')));
    await t.pumpAndSettle();
    expect(find.text('client-A'), findsOneWidget);
    expect(find.text('stage-A'), findsNothing);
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
    await t.tap(find.byKey(const Key('wt-span-month')));
    await t.pumpAndSettle();
    expect(range(t), '2026/11');
    await t.tap(find.byKey(const Key('wt-on')));
    await t.pumpAndSettle();
    expect(range(t), '2026/12');
    await t.tap(find.byKey(const Key('wt-span-year')));
    await t.pumpAndSettle();
    expect(range(t), '2026');
    // A month's calendar: a cell picked opens its day.
    await t.tap(find.byKey(const Key('wt-span-month')));
    await t.tap(find.byKey(const Key('wt-look-calendar')));
    await t.pumpAndSettle();
    final cal = t.getRect(find.byKey(const Key('wt-calendar')));
    await t.tapAt(Offset(cal.left + cal.width / 7 * 1.5, cal.top + 16 + 20));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('wt-day')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a goal is a figure and a line of its own', (t) async {
    await pumpCard(t, const Size(390, 844));
    expect(find.text('목표'), findsNothing);
    await pumpCard(t, const Size(390, 844), goal: const Duration(hours: 6));
    expect(find.text('목표'), findsOneWidget);
    expect(find.text('6시간'), findsOneWidget);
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
        await pumpCard(t, size, goal: const Duration(hours: 6));
        final bars = t.getRect(find.byKey(const Key('wt-bars')));
        await t.tapAt(
          Offset(bars.left + 26 + (bars.width - 26) / 7 * 4.5, bars.center.dy),
        );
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
        await pumpCard(t, size, goal: const Duration(hours: 6));
        await t.tap(find.byKey(Key('wt-span-$span')));
        await t.pumpAndSettle();
        if (!calendar && span == 'week') {
          final bars = t.getRect(find.byKey(const Key('wt-bars')));
          await t.tapAt(
            Offset(
              bars.left + 26 + (bars.width - 26) / 7 * 4.5,
              bars.center.dy,
            ),
          );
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
