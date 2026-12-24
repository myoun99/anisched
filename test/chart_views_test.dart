import 'package:anisched/src/controllers/unit_bundles.dart';
import 'package:anisched/src/core/size_class.dart';
import 'package:anisched/src/models/lanes.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/ui/frame.dart';
import 'package:anisched/src/ui/part_line.dart';
import 'package:anisched/src/ui/text/strings.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:anisched/src/ui/views/timeline_view.dart';
import 'package:anisched/src/ui/views/work_view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/hands.dart';
import 'support/sample_catalogue.dart';
import 'support/store_reads.dart';

final now = DateTime(2026, 11, 27, 14);

// The narrowest and the shortest screens; wider ones have more room and
// are laid out by the other widget tests.
const devices = {
  'small phone portrait': Size(390, 844),
  'phone landscape': Size(915, 412),
};

Future<void> pumpIn(WidgetTester t, Size size, Widget child) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      scrollBehavior: const AlwaysScrollbarBehavior(),
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  setUp(() => chartView.value = const ChartView());

  test('the window puts today a few days in, wider on bigger screens', () {
    final w = ChartWindow.around(now, SizeClass.wide);
    final n = ChartWindow.around(now, SizeClass.narrow);
    expect(w.days, greaterThan(n.days));
    expect(w.indexOf(now), 9);
    expect(n.indexOf(now), 4);
    expect(
      ChartWindow.around(now, SizeClass.narrow, shift: 7).indexOf(now),
      -3,
    );
  });

  group('day labels', () {
    final w = ChartWindow(DateTime.utc(2026, 11, 2), 70);

    // Zoom alone never drops a number: it is squeezed into its cell
    // (FitText's rule) and stepped over only when even 70% will not do.
    test('a number fits its cell squeezed down to 70%, no further', () {
      expect(numberFits(13, 13), isTrue, reason: 'cell = number');
      // 13 with its one gap a pixel tighter is 12: 70% of it is 8.4.
      expect(numberFits(13, 8.5), isTrue);
      expect(numberFits(13, 8.3), isFalse);
    });

    test('every day while a number fits, then up the ladder', () {
      expect(DayLabels(w, 13, 13).step, 1, reason: 'cell = number');
      expect(DayLabels(w, 9, 13).step, 1, reason: 'squeezed in');
      expect(DayLabels(w, 8, 13).step, 2, reason: 'under 70%');
      expect(DayLabels(w, 3, 13).step, 4);
      expect(DayLabels(w, 1.5, 13).step, 8);
      expect(DayLabels(w, 0.6, 13).step, 16);
      expect(DayLabels(w, 0.3, 13).step, 32, reason: 'the 1st alone');
      expect(DayLabels.ladder, [1, 2, 4, 8, 16, 32]);
    });

    // The days of [month] numbered at [dw] pixels a day.
    List<int> numbered(double dw, int month) {
      final l = DayLabels(w, dw, 13);
      return [
        for (var i = 0; i < w.days; i++)
          if (w.dayAt(i).month == month && l.labelled(i)) w.dayAt(i).day,
      ];
    }

    test('numbers hang on each month\'s 1st: 1,3,5 · 1,5,9 · 1,9,17,25', () {
      // December: 31 days, wholly in the window.
      expect(numbered(13, 12), [for (var d = 1; d <= 31; d++) d]);
      expect(numbered(6, 12), [for (var d = 1; d <= 29; d += 2) d]);
      expect(numbered(3, 12), [1, 5, 9, 13, 17, 21, 25, 29]);
      expect(numbered(1.5, 12), [1, 9, 17, 25]);
      expect(numbered(0.6, 12), [1, 17]);
      expect(numbered(0.3, 12), [1]);
      // And again in January, whatever December ended on.
      expect(numbered(3, 1), [1, 5, 9]);
    });

    test('a month\'s last number too close to the next 1st gives way', () {
      // Every 2 days: the 31st is a day from January's 1st — dropped; a
      // 30-day month's 29th is two days off and fits.
      expect(numbered(6, 12).last, 29);
      expect(numbered(6, 11).last, 29);
      // Every 4 days at 2.2 px: the 29th's three days (6.6 px) will not
      // hold a number.
      expect(DayLabels(w, 2.2, 13).step, 4);
      expect(numbered(2.2, 12), [1, 5, 9, 13, 17, 21, 25]);
    });

    test('numbered days and bands stay put while the window scrolls', () {
      for (final dw in const <double>[13, 6, 3, 2.2, 1.5, 0.6, 0.3]) {
        final a = DayLabels(w, dw, 13);
        final b = DayLabels(
          ChartWindow(w.start.add(const Duration(days: 9)), 70),
          dw,
          13,
        );
        for (var i = 9; i < 70; i++) {
          expect(b.labelled(i - 9), a.labelled(i), reason: '$dw: day $i');
          expect(b.shaded(i - 9), a.shaded(i), reason: '$dw: day $i');
        }
      }
    });

    testWidgets('weekdays share the numbers\' rung: the wider decides', (
      t,
    ) async {
      addTearDown(() => appLang.value = Lang.ko);
      late double numbers;
      late double both;
      Future<void> measure(Lang lang) async {
        appLang.value = lang;
        await t.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) {
                numbers = chartLabelWidth(context, weekdays: false);
                both = chartLabelWidth(context, weekdays: true);
                return const SizedBox();
              },
            ),
          ),
        );
      }

      // 「Wed」 is wider than 「30」: with the weekday row, the ruler
      // steps sooner, numbers and weekdays alike.
      await measure(Lang.en);
      expect(both, greaterThan(numbers));
      final dw = both * 0.6;
      expect(numberFits(numbers, dw), isTrue);
      expect(numberFits(both, dw), isFalse);
      expect(DayLabels(w, dw, numbers).step, 1);
      expect(DayLabels(w, dw, both).step, 2);
      await measure(Lang.ko);
      expect(both, greaterThanOrEqualTo(numbers));
    });

    test('a band runs from one number to the next, neighbours unlike', () {
      for (final dw in const <double>[13, 6, 3, 2.2, 1.5, 0.6, 0.3]) {
        final l = DayLabels(w, dw, 13);
        final firsts = [
          for (var i = 0; i < w.days; i++)
            if (l.labelled(i)) i,
        ];
        for (var k = 0; k + 1 < firsts.length; k++) {
          final band = l.shaded(firsts[k]);
          for (var i = firsts[k]; i < firsts[k + 1]; i++) {
            expect(l.shaded(i), band, reason: '$dw: day $i');
          }
          // Across a month's end too: never two alike in a row.
          expect(l.shaded(firsts[k + 1]), isNot(band), reason: '$dw');
        }
      }
    });
  });

  test('zoom stays between a week and fifteen weeks', () {
    expect(const ChartView().zoomed(3).days, ChartView.minDays);
    expect(const ChartView().zoomed(500).days, ChartView.maxDays);
    expect(const ChartView(days: 105).stepped(105, zoomIn: false).days, 140);
    // Out to a year, no further.
    expect(ChartView.maxDays, 365);
    expect(const ChartView(days: 365).stepped(365, zoomIn: false).days, 365);
    expect(const ChartView(days: 273).stepped(273, zoomIn: false).days, 365);
  });

  testWidgets('the head names the month in sight, built again only for '
      'another', (t) async {
    addTearDown(() => chartView.value = const ChartView());
    chartView.value = const ChartView();
    await pumpIn(
      t,
      const Size(390, 844),
      ChartMonth(now: now, size: SizeClass.narrow, word: '스케줄'),
    );
    expect(find.text('11월'), findsOneWidget);
    expect(find.text('2026'), findsOneWidget);
    final built = t.widget(find.byType(HeadTitle));
    chartView.value = chartView.value.scrolled(0.4);
    await t.pump();
    expect(t.widget(find.byType(HeadTitle)), same(built));
    chartView.value = chartView.value.scrolled(40);
    await t.pump();
    expect(find.text('1월'), findsOneWidget);
    expect(find.text('2027'), findsOneWidget);
  });

  testWidgets('both charts mark the card their OpenCard names', (t) async {
    final store = sampleCatalogue(now);
    final groups = store.partGroups();
    final lanes = store.calendarLayout().layout;
    // A row of its own on the schedule chart, near the top.
    final g = bundleUnits(groups)
        .where((b) => b.single && lanes.spans.any((s) => s.group == b.lead.key))
        .first
        .lead;
    final open = OpenCard();
    addTearDown(open.dispose);
    final wiring = UnitWiring(onDue: (_, _) {});
    final layout = ScreenLayout.of(700, 900);
    await pumpIn(
      t,
      const Size(1440, 900),
      Row(
        children: [
          Expanded(
            child: TimelineView(
              parts: groups,
              now: now,
              layout: layout,
              open: open,
            ),
          ),
          Expanded(
            child: WorkView(
              lanes: lanes,
              parts: {for (final g in groups) g.key: g},
              now: now,
              layout: layout,
              open: open,
              wiring: wiring,
            ),
          ),
        ],
      ),
    );
    // Each rings its bar; a tap off every bar of either closes it.
    int ringed() => t
        .widgetList<ChartBar>(find.byType(ChartBar))
        .where((b) => b.picked)
        .length;
    expect(ringed(), 0);
    open.toggle(g.key);
    await t.pump();
    expect(ringed(), greaterThanOrEqualTo(2));
    final chart = t.getRect(find.byKey(const Key('chart-blank')).first);
    await t.tapAt(chart.bottomRight - const Offset(20, 20));
    await t.pump();
    expect(open.value, isNull);
    expect(ringed(), 0);
  });

  group('timeline', () {
    devices.forEach((name, size) {
      testWidgets('$name lays out without overflow', (t) async {
        final store = sampleCatalogue(now);
        await pumpIn(
          t,
          size,
          TimelineView(
            parts: store.partGroups(),
            now: now,
            layout: ScreenLayout.of(size.width, size.height),
          ),
        );
        expect(t.takeException(), isNull);
        expect(find.text('D-day'), findsWidgets);
      });
    });

    testWidgets('dragging a bar end reports the new deadline', (t) async {
      final store = sampleCatalogue(now);
      final groups = store.partGroups();
      final w = ChartWindow.around(now, SizeClass.wide);
      final g = groups.firstWhere(
        (g) =>
            g.dueAt != null &&
            g.kickoffAt != null &&
            !g.dueAt!.isBefore(g.kickoffAt!) &&
            w.indexOf(g.kickoffAt!) >= 0 &&
            w.indexOf(g.dueAt!) < 25,
      );
      (PartGroup, DateTime, DateTime)? got;
      await pumpIn(
        t,
        const Size(1440, 900),
        TimelineView(
          parts: [g],
          now: now,
          layout: ScreenLayout.of(1440, 900),
          onSchedule: (g, k, d) => got = (g, k, d),
        ),
      );
      final handle = find.descendant(
        of: find.byKey(Key('tl-bar-${g.key}')),
        matching: find.byKey(const Key('bar-end')),
      );
      const dayWidth = (1440 - 250) / 31;
      await showEnds(t, find.byKey(Key('tl-bar-${g.key}')));
      await t.drag(handle, const Offset(dayWidth * 3, 0));
      await t.pump();
      expect(got, isNotNull);
      expect(chartView.value.shift, 0, reason: 'a bar drag must not scroll');
      expect(got!.$3, chartDay(g.dueAt!).add(const Duration(days: 3)));
      expect(got!.$2, chartDay(g.kickoffAt!));
    });
  });

  group('work lanes', () {
    LaneLayout layoutOf(CatalogueStore s) =>
        s.calendarLayout(basis: CalendarBasis.work).layout;

    devices.forEach((name, size) {
      testWidgets('$name shows lanes and overflow rows', (t) async {
        final store = sampleCatalogue(now);
        final lanes = layoutOf(store);
        await pumpIn(
          t,
          size,
          WorkView(
            lanes: lanes,
            parts: {for (final g in store.partGroups()) g.key: g},
            now: now,
            layout: ScreenLayout.of(size.width, size.height),
          ),
        );
        expect(t.takeException(), isNull);
        expect(find.text('라인 1'), findsOneWidget);
        expect(find.text('라인 2'), findsOneWidget);
        if (lanes.overflow.isNotEmpty) {
          expect(find.text('넘침'), findsWidgets);
        }
      });
    });

    testWidgets('a bar dropped onto another in a lane goes to the overflow '
        'rows, ringed red', (t) async {
      final store = sampleCatalogue(now);
      final first = layoutOf(store);
      // Two bars that overlap, pinned to the same lane one after the other.
      final (a, b) = [
        for (final a in first.spans)
          for (final b in first.spans)
            if (b.key != a.key &&
                !b.start.isAfter(a.end) &&
                !b.end.isBefore(a.start))
              (a, b),
      ].first;
      store.pinLane(a.key, 0);
      store.pinLane(b.key, 0);
      final lanes = layoutOf(store);
      expect(lanes.laneOf[a.key], 0);
      expect(lanes.overflow, contains(b.key));
      await pumpIn(
        t,
        const Size(1440, 900),
        WorkView(
          lanes: lanes,
          parts: {for (final g in store.partGroups()) g.key: g},
          now: now,
          layout: ScreenLayout.of(1440, 900),
        ),
      );
      final red = Theme.of(t.element(find.byType(WorkView))).colorScheme.error;
      ChartBar bar(String k) =>
          t.widget<ChartBar>(find.byKey(Key('work-bar-$k')));
      // No splitting the lane (유저 2026-12-01): the one that was there
      // keeps it whole.
      expect((bar(a.key).outline, bar(b.key).outline), (null, red));
      expect(bar(a.key).tracks, 1);
    });

    testWidgets('a bar held and carried takes other days and another lane at '
        'once', (t) async {
      final store = sampleCatalogue(now);
      final lanes = layoutOf(store);
      final bar = lanes.spans.firstWhere((s) => lanes.laneOf[s.key] == 0);
      final moved = <(String, DateTime, DateTime, int)>[];
      await pumpIn(
        t,
        const Size(1440, 900),
        WorkView(
          lanes: lanes,
          parts: {for (final g in store.partGroups()) g.key: g},
          now: now,
          layout: ScreenLayout.of(1440, 900),
          onMove: (s, a, b, lane) => moved.add((s.key, a, b, lane)),
        ),
      );
      final face = find.descendant(
        of: find.byKey(Key('work-bar-${bar.key}')),
        matching: find.byKey(const Key('bar-face')),
      );
      const dw = (1440 - 100) / 31;
      await carry(t, face, const Offset(dw * 2, ChartBoard.rowExtent));
      await t.pump();
      DateTime on(DateTime d) => d.add(const Duration(days: 2));
      expect(moved, [(bar.key, on(bar.start), on(bar.end), 1)]);
      // Let go where it was: nothing.
      await t.pump(const Duration(seconds: 3));
      final g = await hold(t, t.getCenter(face));
      await g.moveBy(const Offset(4, 4));
      await g.up();
      await t.pump();
      expect(moved, hasLength(1));
    });

    testWidgets('empty days held and dragged over are told as a stretch of '
        'that lane; a swipe there scrolls', (t) async {
      final store = sampleCatalogue(now);
      final lanes = layoutOf(store);
      (int, DateTime, DateTime)? asked;
      await pumpIn(
        t,
        const Size(1440, 900),
        WorkView(
          lanes: lanes,
          parts: const {},
          now: now,
          layout: ScreenLayout.of(1440, 900),
          onEmpty: (lane, a, b) => asked = (lane, a, b),
        ),
      );
      final row = t.getRect(find.byKey(const Key('empty-days')).at(1));
      final w = t.widget<ChartBoard>(find.byType(ChartBoard)).window.value;
      final dw = row.width / w.days;
      final g = await hold(t, Offset(row.left + dw * 6.5, row.center.dy));
      await g.moveBy(Offset(-dw * 3, 0));
      await g.up();
      expect(asked, (1, w.dayAt(3), w.dayAt(6)));
      asked = null;
      await t.dragFrom(
        Offset(row.left + dw * 6.5, row.center.dy),
        const Offset(-200, 0),
      );
      await t.pumpAndSettle();
      expect(asked, isNull);
      expect(chartView.value.shift, greaterThan(0));
    });

    testWidgets('the open card\'s deadline marks its day, under the bars', (
      t,
    ) async {
      final store = sampleCatalogue(now);
      final groups = store.partGroups();
      final open = OpenCard();
      addTearDown(open.dispose);
      await pumpIn(
        t,
        const Size(1440, 900),
        WorkView(
          lanes: layoutOf(store),
          parts: {for (final g in groups) g.key: g},
          now: now,
          layout: ScreenLayout.of(1440, 900),
          open: open,
        ),
      );
      expect(find.byKey(const Key('chart-mark-flag')), findsNothing);
      final g = groups.firstWhere((g) => g.dueAt != null);
      open.value = g.key;
      await t.pump();
      final due = g.dueAt!;
      expect(find.text('마감 ${due.month}/${due.day}'), findsOneWidget);
      final flag = t.getRect(find.byKey(const Key('chart-mark-flag')));
      final header = t.getRect(find.byType(ChartHeader));
      expect(flag.bottom, lessThanOrEqualTo(header.bottom + 0.5));
    });
  });

  group('scroll and zoom', () {
    Future<void> pumpTimeline(WidgetTester t) async {
      final store = sampleCatalogue(now);
      await pumpIn(
        t,
        const Size(1440, 900),
        TimelineView(
          parts: store.partGroups(),
          now: now,
          layout: ScreenLayout.of(1440, 900),
        ),
      );
    }

    test('the running window tells only when the days really move', () {
      chartView.value = const ChartView();
      final w = RunningWindow(DateTime(2026, 11, 27), SizeClass.wide);
      addTearDown(w.dispose);
      var told = 0;
      w.addListener(() => told++);
      // The same 31 days, said another way: no news.
      chartView.value = const ChartView(days: 31);
      expect(told, 0);
      chartView.value = chartView.value.scrolled(1);
      expect(told, 1);
      chartView.value = const ChartView();
    });

    testWidgets('scrolling or zooming the days leaves the row labels', (
      t,
    ) async {
      await pumpTimeline(t);
      var labels = 0;
      debugOnRebuildDirtyWidget = (e, _) {
        if (e.widget.runtimeType.toString() == '_TimelineLabel') labels++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      chartView.value = chartView.value.scrolled(4);
      await t.pump();
      chartView.value = chartView.value.stepped(31, zoomIn: true);
      await t.pump();
      debugOnRebuildDirtyWidget = null;
      expect(labels, 0);
    });

    // Smooth, not a day at a time: the days follow the finger by the
    // pixel from the first, the whole day ticks over only when crossed.
    testWidgets('dragging empty space scrolls by the pixel', (t) async {
      await pumpTimeline(t);
      const dayWidth = (1440 - 250) / 31;
      final day = find.byType(ChartHeader);
      final x0 = t.getRect(day).left;
      final g = await t.startGesture(const Offset(1300, 600));
      await g.moveBy(const Offset(-10, 0));
      await t.pump();
      expect(t.getRect(day).left, moreOrLessEquals(x0 - 10));
      await g.moveBy(const Offset(-1, 0));
      await t.pump();
      expect(t.getRect(day).left, moreOrLessEquals(x0 - 11), reason: '1 px');
      expect(chartView.value.shift, moreOrLessEquals(11 / dayWidth));
      await g.moveBy(const Offset(-dayWidth * 5, 0));
      await t.pump();
      expect(chartView.value.shift, moreOrLessEquals(5 + 11 / dayWidth));
      expect(
        ChartWindow.of(now, SizeClass.wide, chartView.value).indexOf(now),
        4,
      );
      await g.up();
    });

    testWidgets('a flick carries the days on after the finger lifts', (
      t,
    ) async {
      await pumpTimeline(t);
      await t.flingFrom(const Offset(1300, 600), const Offset(-200, 0), 2000);
      final lifted = chartView.value.shift;
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      final later = chartView.value.shift;
      expect(later, greaterThan(lifted));
      await t.pumpAndSettle();
      expect(chartView.value.shift, greaterThan(later));
      // A touch stops it.
      await t.flingFrom(const Offset(1300, 600), const Offset(-200, 0), 2000);
      await t.pump(const Duration(milliseconds: 50));
      final g = await t.startGesture(const Offset(1300, 600));
      final held = chartView.value.shift;
      await t.pump(const Duration(milliseconds: 200));
      expect(chartView.value.shift, held);
      await g.up();
    });

    testWidgets('a sideways drag starts before a list would', (t) async {
      await pumpTimeline(t);
      final g = await t.startGesture(const Offset(1300, 600));
      // Under a touch screen's own slop (18), and more sideways than not.
      await g.moveBy(const Offset(-8, 3));
      await t.pump();
      expect(chartView.value.shift, greaterThan(0));
      await g.up();
    });

    testWidgets('Ctrl + wheel zooms the date area', (t) async {
      await pumpTimeline(t);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(900, 500),
          scrollDelta: Offset(0, 40),
        ),
      );
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pump();
      expect(chartView.value.days, 35);
    });

    testWidgets('Space + drag pans, even over a bar', (t) async {
      final store = sampleCatalogue(now);
      final groups = store.partGroups();
      (PartGroup, DateTime, DateTime)? moved;
      await pumpIn(
        t,
        const Size(1440, 900),
        TimelineView(
          parts: groups,
          now: now,
          layout: ScreenLayout.of(1440, 900),
          onSchedule: (g, a, b) => moved = (g, a, b),
        ),
      );
      const dayWidth = (1440 - 250) / 31;
      final withBar = groups.firstWhere(
        (g) => g.kickoffAt != null && !g.dueAt!.isBefore(g.kickoffAt!),
      );
      final bar = find.byKey(Key('tl-bar-${withBar.key}'));
      await t.sendKeyDownEvent(LogicalKeyboardKey.space);
      await t.pump();
      final g = await t.startGesture(
        t.getCenter(bar),
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryButton,
      );
      await g.moveBy(const Offset(-dayWidth * 3 - 2, 0));
      await g.up();
      await t.sendKeyUpEvent(LogicalKeyboardKey.space);
      await t.pump();
      expect(chartView.value.shift, moreOrLessEquals(3 + 2 / dayWidth));
      expect(moved, isNull, reason: 'the bar did not move');
    });

    testWidgets('a pinch zooms', (t) async {
      await pumpTimeline(t);
      final a = await t.startGesture(const Offset(700, 600));
      final b = await t.startGesture(const Offset(900, 600), pointer: 2);
      await a.moveTo(const Offset(600, 600));
      await b.moveTo(const Offset(1000, 600));
      await t.pump();
      await a.up();
      await b.up();
      await t.pump();
      expect(chartView.value.days, lessThan(31));
    });

    test('a zoom about a point keeps the day there', () {
      final now = DateTime(2026, 11, 27);
      for (final at in [0.0, 0.3, 0.8]) {
        const from = ChartView(shift: 4.25, days: 35);
        final to = from.zoomedAt(14, current: 35, at: at);
        double day(ChartView v) {
          final w = ChartWindow.of(now, SizeClass.wide, v);
          return w.indexOf(now) - v.slide - at * w.shown;
        }

        expect(day(to), closeTo(day(from), 1e-9), reason: '$at');
      }
    });
  });

  group('layers', () {
    testWidgets('dragging a bar end redraws only the preview layer', (t) async {
      final store = sampleCatalogue(now);
      final g = store.partGroups().firstWhere(
        (g) =>
            g.dueAt != null &&
            g.kickoffAt != null &&
            !g.dueAt!.isBefore(g.kickoffAt!),
      );
      await pumpIn(
        t,
        const Size(1440, 900),
        TimelineView(
          parts: store.partGroups(),
          now: now,
          layout: ScreenLayout.of(1440, 900),
          onSchedule: (_, _, _) {},
        ),
      );
      final handle = find.descendant(
        of: find.byKey(Key('tl-bar-${g.key}')),
        matching: find.byKey(const Key('bar-end')),
      );
      await showEnds(t, find.byKey(Key('tl-bar-${g.key}')));
      final gesture = await t.startGesture(t.getCenter(handle));
      await gesture.moveBy(const Offset(30, 0));
      await t.pump();
      ChartPaints.reset();
      for (var i = 0; i < 4; i++) {
        await gesture.moveBy(const Offset(34, 0));
        await t.pump();
      }
      expect(ChartPaints.preview, greaterThanOrEqualTo(4));
      expect(ChartPaints.barBuilds, 0, reason: 'the bar itself is not rebuilt');
      expect(ChartPaints.background, 0, reason: 'background is its own layer');
      expect(ChartPaints.today, 0, reason: "today's column is its own layer");
      await gesture.up();
      await t.pump();
    });

    testWidgets('new rows leave the background and today alone', (t) async {
      final store = sampleCatalogue(now);
      final groups = store.partGroups();
      Widget view(List<PartGroup> parts) => TimelineView(
        parts: parts,
        now: now,
        layout: ScreenLayout.of(1440, 900),
      );
      await pumpIn(t, const Size(1440, 900), view(groups));
      ChartPaints.reset();
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          scrollBehavior: const AlwaysScrollbarBehavior(),
          home: Scaffold(body: view(groups.sublist(1))),
        ),
      );
      await t.pump();
      expect(ChartPaints.background, 0);
      expect(ChartPaints.today, 0);
      chartView.value = chartView.value.scrolled(1);
      await t.pump();
      expect(ChartPaints.background, greaterThan(0), reason: 'dates moved');
    });
  });
}
