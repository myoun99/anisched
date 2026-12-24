import 'package:anisched/src/ui/fit_text.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/hands.dart';

/// A bar of [days] days from the 21st in a 10-day window [width] wide,
/// the bar starting at the 2nd day.
Future<void> pumpBar(
  WidgetTester t, {
  required int days,
  double width = 500,
  bool ends = true,
  bool picked = true,
  void Function(DateTime, DateTime, int?)? onMoved,
  void Function(DateTime, DateTime)? onDates,
}) => t.pumpWidget(
  MaterialApp(
    home: Center(
      child: SizedBox(
        width: width,
        height: ChartBoard.rowExtent,
        child: ChartBar(
          window: FixedWindow(ChartWindow(DateTime(2026, 11, 20), 10)),
          start: DateTime(2026, 11, 21),
          end: DateTime(2026, 11, 20 + days),
          color: Colors.blue,
          label: 'A long label that never fits in a short bar',
          onDates: ends ? (onDates ?? (a, b) {}) : null,
          onMoved: onMoved,
          picked: picked,
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('words are cut from the right when tight, never squeezed', (
    t,
  ) async {
    await pumpBar(t, days: 3, ends: false);
    expect(find.byType(BarEnd), findsNothing, reason: 'fixed');
    expect(t.widget<FitText>(find.byType(FitText)).condense, isFalse);
  });

  // 유저 2026-12-24: the handles over the bars' words, and a swipe that
  // moved a bar. Only a picked bar has its ends out, half past it.
  testWidgets('a picked bar has a circle on each end, half out of it, clear '
      'of its words; one not picked has none', (t) async {
    for (final days in [1, 2, 8]) {
      await pumpBar(t, days: days);
      final bar = t.getRect(find.byKey(const Key('bar-face')));
      Rect circle(String key) => t.getRect(
        find.descendant(
          of: find.byKey(Key(key)),
          matching: find.byType(DecoratedBox),
        ),
      );
      expect(circle('bar-start').center.dx, closeTo(bar.left, 0.6));
      expect(circle('bar-end').center.dx, closeTo(bar.right, 0.6));
      expect(circle('bar-end').center.dy, closeTo(bar.center.dy, 0.6));
      // Each has a thumb's room, and leaves the bar's middle to hold.
      final (a, b) = (
        t.getRect(find.byKey(const Key('bar-start'))),
        t.getRect(find.byKey(const Key('bar-end'))),
      );
      expect(a.width, greaterThanOrEqualTo(26));
      expect(b.left - a.right, greaterThan(bar.width / 4));
    }
    await pumpBar(t, days: 3, picked: false);
    expect(find.byType(BarEnd), findsNothing);
  });

  testWidgets('a mouse on a bar brings its ends out', (t) async {
    await pumpBar(t, days: 3, picked: false);
    await showEnds(t, find.byType(ChartBar));
    expect(find.byType(BarEnd), findsNWidgets(2));
  });

  testWidgets('held and carried, the whole bar moves, its length kept', (
    t,
  ) async {
    (DateTime, DateTime)? to;
    await pumpBar(t, days: 3, onMoved: (a, b, _) => to = (a, b));
    await carry(t, find.byKey(const Key('bar-face')), const Offset(100, 0));
    await t.pump();
    expect((to!.$1.day, to!.$2.day), (23, 25));
  });

  testWidgets('a swipe over a picked bar moves nothing; a mouse carries at '
      'once', (t) async {
    var moved = 0;
    await pumpBar(
      t,
      days: 3,
      onDates: (a, b) => moved++,
      onMoved: (a, b, _) => moved++,
    );
    final face = find.byKey(const Key('bar-face'));
    await t.drag(face, const Offset(100, 0));
    await t.pump();
    expect(moved, 0);
    await t.drag(face, const Offset(100, 0), kind: PointerDeviceKind.mouse);
    await t.pump();
    expect(moved, 1);
  });

  testWidgets('held and let go in place, nothing is told', (t) async {
    var moved = 0;
    await pumpBar(t, days: 3, onMoved: (a, b, _) => moved++);
    final g = await hold(t, t.getCenter(find.byKey(const Key('bar-face'))));
    await g.up();
    await t.pump();
    expect(moved, 0);
  });

  testWidgets('a bar narrower than 8 hides its label', (t) async {
    await pumpBar(t, days: 1, width: 70);
    expect(find.byType(BarEnd), findsNWidgets(2));
    expect(find.byType(FitText), findsNothing);
  });

  testWidgets('dragging a circle moves that end', (t) async {
    DateTime? end;
    await pumpBar(t, days: 3, onDates: (a, b) => end = b);
    await t.drag(find.byKey(const Key('bar-end')), const Offset(100, 0));
    await t.pump();
    expect((end!.month, end!.day), (11, 25));
  });

  // A bar shorter than its length's words says them beside it, whole
  // (유저 2026-11-30): not squeezed into the bar's own width.
  testWidgets('a short bar says its whole length on its right', (t) async {
    await pumpBar(t, days: 2, width: 100, picked: false);
    final length = find.byKey(const Key('bar-length'));
    final face = t.getRect(find.byKey(const Key('bar-face')));
    expect(face.width, 20);
    final words = t.getRect(length);
    expect(words.left, greaterThanOrEqualTo(face.right));
    final painted = t.renderObject<RenderParagraph>(
      find.descendant(of: length, matching: find.byType(RichText)),
    );
    expect(painted.didExceedMaxLines, isFalse);
    expect(
      words.width,
      greaterThanOrEqualTo(painted.getMaxIntrinsicWidth(double.infinity)),
    );
  });

  // A dropped bar is drawn at its new dates at once, before the document
  // answers; a write that changes nothing lets it fall back.
  testWidgets('a dragged end stays where it was dropped', (t) async {
    (DateTime, DateTime)? asked;
    await pumpBar(t, days: 3, onDates: (a, b) => asked = (a, b));
    final face = find.byKey(const Key('bar-face'));
    expect(t.getSize(face).width, 150);
    await t.drag(find.byKey(const Key('bar-end')), const Offset(100, 0));
    await t.pump();
    expect(asked?.$2.day, 25);
    expect(t.getSize(face).width, 250, reason: 'drawn there at once');
    await t.pump(const Duration(seconds: 3));
    expect(t.getSize(face).width, 150, reason: 'the document never moved');
  });
}
