import 'dart:async';

import 'package:anisched/src/models/lanes.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/device_settings.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/undo.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:flutter/material.dart' hide UndoHistory;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/hands.dart';
import 'support/sample_catalogue.dart';
import 'support/slow_board.dart';
import 'support/store_reads.dart';

/// 유저 2026-12-01: on the work chart bars never share days in a lane —
/// one adjusted or dropped onto another goes to the overflow rows. What
/// the chart draws ahead of the document's answer is what the document
/// then says ([layoutLanes], the one rule).
final now = DateTime(2026, 11, 28, 9);
DateTime d(int day) => DateTime(2026, 12, day);

/// Lane 0: A (1–5) then B (8–12); lane 1: C (15–18). The spans' ids.
(CatalogueStore, Map<String, int>) lanesStore() {
  final store = CatalogueStore(openAppDatabase(':memory:'), clock: () => now);
  final w = store.createWork('W');
  final lo = store.stages(w).firstWhere((s) => s.name == 'LO').id;
  final episode = store.addEpisode(w, '1');
  final spans = <String, int>{};
  void planned(String label, int start, int end, int lane) {
    final p = store.addPart(episode, label);
    store
      ..addCut(episode, 'C$label', partId: p)
      ..addTasksForPart(p, lo);
    spans[label] = store.addPlanSpan(
      'part:$p:$lo',
      d(start),
      d(end),
      lane: lane,
    );
  }

  planned('A', 1, 5, 0);
  planned('B', 8, 12, 0);
  planned('C', 15, 18, 1);
  return (store, spans);
}

/// Each bar's lane, or `over`.
Map<String, Object> where(LaneLayout l, Map<String, int> spans) => {
  for (final MapEntry(key: label, value: id) in spans.entries)
    label: l.overflow.contains('span:$id') ? 'over' : l.laneOf['span:$id']!,
};

void main() {
  group('drawn ahead = what the document then says', () {
    test('dates changed: onto a bar of its lane, clear of it, on the '
        'overflow rows', () {
      for (final (label, a, b) in [
        ('A', 1, 9), // onto B
        ('B', 4, 12), // onto A
        ('A', 1, 6), // still clear
        ('C', 2, 30), // alone in its lane
      ]) {
        final (store, spans) = lanesStore();
        addTearDown(store.db.close);
        final before = store.calendarLayout().layout;
        final key = 'span:${spans[label]}';
        final drawn = lanesWithDates(before, key, d(a), d(b));
        store.updatePlanSpan(spans[label]!, d(a), d(b));
        final said = store.calendarLayout().layout;
        expect(where(drawn, spans), where(said, spans), reason: '$label $a–$b');
        expect(drawn.sameAs(said), isTrue, reason: '$label $a–$b same');
        // And once over, adjusted again it stays over.
        final again = lanesWithDates(said, key, d(a), d(b + 1));
        store.updatePlanSpan(spans[label]!, d(a), d(b + 1));
        expect(
          where(again, spans),
          where(store.calendarLayout().layout, spans),
          reason: '$label again',
        );
      }
    });

    test('dropped on a lane: free days, taken days, the overflow rows', () {
      for (final (label, lane) in [
        ('C', 0), // free days in lane 0
        ('A', 1), // free
        ('B', 5), // past the lanes
      ]) {
        final (store, spans) = lanesStore();
        addTearDown(store.db.close);
        final key = 'span:${spans[label]}';
        final drawn = lanesWithPin(store.calendarLayout().layout, key, lane);
        store.pinLane(key, lane);
        final said = store.calendarLayout().layout;
        expect(where(drawn, spans), where(said, spans), reason: '$label→$lane');
      }
      // Taken days: C stretched over A's days in lane 1, then dropped on
      // lane 0 where A is.
      final (store, spans) = lanesStore();
      addTearDown(store.db.close);
      store.updatePlanSpan(spans['C']!, d(3), d(6));
      final key = 'span:${spans['C']}';
      final drawn = lanesWithPin(store.calendarLayout().layout, key, 0);
      expect(where(drawn, spans), {'A': 0, 'B': 0, 'C': 'over'});
      store.pinLane(key, 0);
      expect(where(store.calendarLayout().layout, spans), where(drawn, spans));
    });

    test('the sample catalogue: every bar stretched a week, every bar on '
        'every lane', () {
      final probe = sampleCatalogue(now);
      final keys = probe.calendarLayout().layout.spans.map((s) => s.key);
      for (final key in keys.where((k) => k.startsWith('span:'))) {
        final store = sampleCatalogue(now)..holdPlaces();
        final l = store.calendarLayout().layout;
        final s = l.spans.firstWhere((s) => s.key == key);
        final end = s.end.add(const Duration(days: 7));
        final drawn = lanesWithDates(l, key, s.start, end);
        store.updatePlanSpan(
          int.parse(key.substring(5)),
          DateTime(s.start.year, s.start.month, s.start.day),
          DateTime(end.year, end.month, end.day),
        );
        expect(drawn.laneOf, store.calendarLayout().layout.laneOf, reason: key);
        for (var lane = 0; lane <= l.lanes; lane++) {
          final pin = sampleCatalogue(now)..holdPlaces();
          final before = pin.calendarLayout().layout;
          final ahead = lanesWithPin(before, key, lane);
          pin.pinLane(key, lane);
          expect(
            ahead.laneOf,
            pin.calendarLayout().layout.laneOf,
            reason: '$key→$lane',
          );
        }
      }
    });
  });

  group('on the chart', () {
    late SlowBoard reader;
    Future<(CatalogueStore, Map<String, int>, UndoHistory)> pump(
      WidgetTester t, {
      void Function(CatalogueStore, Map<String, int>)? first,
    }) async {
      t.view.physicalSize = const Size(1440, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      chartView.value = const ChartView();
      shortcutKeys.value = defaultShortcuts(apple: false);
      final (store, spans) = lanesStore();
      addTearDown(store.db.close);
      first?.call(store, spans);
      final history = UndoHistory.attach(store.db);
      addTearDown(history.detach);
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AppShell(
            initialView: AppView.work,
            reader: reader = SlowBoard(store),
            store: store,
            clock: () => now,
          ),
        ),
      );
      await t.pumpAndSettle();
      return (store, spans, history);
    }

    Finder bar(int id) => find.byKey(Key('work-bar-span:$id'));
    double top(WidgetTester t, int id) => t
        .getTopLeft(
          find.descendant(
            of: bar(id),
            matching: find.byKey(const Key('bar-face')),
          ),
        )
        .dy;
    double dayWidth(WidgetTester t, Map<String, int> spans) =>
        (t
                .getTopLeft(
                  find.descendant(
                    of: bar(spans['B']!),
                    matching: find.byKey(const Key('bar-face')),
                  ),
                )
                .dx -
            t
                .getTopLeft(
                  find.descendant(
                    of: bar(spans['A']!),
                    matching: find.byKey(const Key('bar-face')),
                  ),
                )
                .dx) /
        7;

    testWidgets('a bar stretched onto the next goes to the overflow row, '
        'full height; Ctrl+Z once puts it back', (t) async {
      final (store, spans, history) = await pump(t);
      final a = spans['A']!;
      final b = spans['B']!;
      expect(top(t, a), top(t, b), reason: 'one lane');
      expect(find.text('넘침'), findsNothing);
      final dw = dayWidth(t, spans);
      await showEnds(t, bar(a));
      await t.drag(
        find.descendant(of: bar(a), matching: find.byKey(const Key('bar-end'))),
        Offset(dw * 4, 0),
      );
      await t.pumpAndSettle();
      expect(where(store.calendarLayout().layout, spans), {
        'A': 'over',
        'B': 0,
        'C': 1,
      });
      expect(top(t, a), greaterThan(top(t, spans['C']!)), reason: 'below');
      expect(top(t, b), lessThan(top(t, spans['C']!)));
      for (final id in spans.values) {
        expect(t.widget<ChartBar>(bar(id)).tracks, 1, reason: 'never thinned');
      }
      expect(t.widget<ChartBar>(bar(a)).outline, isNotNull);
      expect(t.widget<ChartBar>(bar(b)).outline, isNull);

      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(history.canUndo, isFalse, reason: 'one step');
      expect(where(store.calendarLayout().layout, spans), {
        'A': 0,
        'B': 0,
        'C': 1,
      });
      expect(top(t, a), top(t, b));
      expect(t.widget<ChartBar>(bar(a)).end, DateTime.utc(2026, 12, 5));
    });

    testWidgets('the overflow row is drawn before the document answers, and '
        'the answer moves nothing', (t) async {
      final (_, spans, _) = await pump(t);
      final a = spans['A']!;
      final dw = dayWidth(t, spans);
      final gate = reader.gate = Completer<void>();
      await showEnds(t, bar(a));
      await t.drag(
        find.descendant(of: bar(a), matching: find.byKey(const Key('bar-end'))),
        Offset(dw * 4, 0),
      );
      await t.pump();
      await t.pump();
      final ahead = (t.getRect(bar(a)), top(t, a), top(t, spans['B']!));
      expect(ahead.$2, greaterThan(top(t, spans['C']!)), reason: 'over');
      expect(t.widget<ChartBar>(bar(a)).end, DateTime.utc(2026, 12, 9));
      gate.complete();
      reader.gate = null;
      await t.pumpAndSettle();
      expect((t.getRect(bar(a)), top(t, a), top(t, spans['B']!)), ahead);
    });

    testWidgets('held over a lane where it would overlap: shown as going '
        'to the overflow row, and dropped it goes there', (t) async {
      // C over A's days, still in its own lane.
      final (store, spans, _) = await pump(
        t,
        first: (store, spans) => store.updatePlanSpan(spans['C']!, d(3), d(6)),
      );
      final c = spans['C']!;
      final from = t.getCenter(
        find.descendant(
          of: bar(c),
          matching: find.byKey(const Key('bar-face')),
        ),
      );
      final lane = top(t, c) - top(t, spans['A']!);
      expect(lane, greaterThan(0));
      final to = t.getCenter(find.byKey(const Key('drop-lane-0')));
      final g = await t.startGesture(from);
      await t.pump(const Duration(milliseconds: 600));
      await g.moveTo(Offset(from.dx, to.dy));
      await t.pump();
      final landing = ChartBoard.previewOf(
        t.element(find.byKey(const Key('empty-days')).first),
      )!;
      expect(landing.value!.clash, isTrue);
      await g.up();
      await t.pumpAndSettle();
      expect(where(store.calendarLayout().layout, spans), {
        'A': 0,
        'B': 0,
        'C': 'over',
      });
      expect(top(t, c), greaterThan(top(t, spans['A']!) + lane - 1));
    });
  });
}
