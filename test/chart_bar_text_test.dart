import 'package:anisched/src/ui/fit_text.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// A bar of [days] days from the 21st in a 10-day window [width] wide,
/// the bar starting at the 2nd day.
Future<void> pumpBar(
  WidgetTester t, {
  required int days,
  double width = 500,
  bool ends = true,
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
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('a fixed bar has no grips; its label gets the whole bar', (
    t,
  ) async {
    for (final days in [1, 3, 8]) {
      await pumpBar(t, days: days, ends: false);
      expect(find.byType(BarGrip), findsNothing);
      expect(t.getSize(find.byType(FitText)).width, days * 50.0);
      // Cut from the right when tight, never squeezed (관제 2026-12-02).
      expect(t.widget<FitText>(find.byType(FitText)).condense, isFalse);
    }
  });

  // Anicel's run edges (유저 2026-11-28): the start grip is the lower half
  // of the bar's left end, the end grip the upper half of its right end,
  // both always inside the bar; the label runs end to end between them.
  testWidgets('the grips are corners inside the bar; the label is the bar', (
    t,
  ) async {
    for (final days in [1, 2, 8]) {
      await pumpBar(t, days: days);
      final bar = t.getRect(find.byKey(const Key('bar-face')));
      final start = t.getRect(find.byKey(const Key('bar-start')));
      final end = t.getRect(find.byKey(const Key('bar-end')));
      expect(start.width, 16);
      expect(start.height, closeTo(bar.height / 3, 0.01));
      expect(end.height, closeTo(bar.height / 3, 0.01));
      expect(start.left, bar.left);
      expect(start.bottom, bar.bottom);
      expect(start.center.dy, greaterThan(bar.center.dy));
      expect(end.right, bar.right);
      expect(end.top, bar.top);
      expect(end.center.dy, lessThan(bar.center.dy));
      final label = t.getRect(find.byType(FitText));
      expect(label.width, closeTo(bar.width, 0.01));
      // The label keeps to the middle third: no grip over it.
      expect(label.top, greaterThanOrEqualTo(end.bottom - 0.01));
      expect(label.bottom, lessThanOrEqualTo(start.top + 0.01));
    }
  });

  // The move grip (유저 2026-11-29): the row grip's mark at the top left;
  // dragging it moves both ends, the length kept.
  testWidgets('the top-left grip moves the whole bar', (t) async {
    DateTime? start;
    DateTime? end;
    await pumpBar(
      t,
      days: 3,
      onDates: (a, b) {
        start = a;
        end = b;
      },
    );
    final bar = t.getRect(find.byKey(const Key('bar-face')));
    final move = t.getRect(find.byKey(const Key('bar-move')));
    expect(move.topLeft, bar.topLeft);
    expect(move.height, closeTo(bar.height / 3, 0.01));
    expect(
      find.descendant(
        of: find.byKey(const Key('bar-move')),
        matching: find.byIcon(Icons.drag_indicator),
      ),
      findsOneWidget,
    );
    await t.drag(find.byKey(const Key('bar-move')), const Offset(100, 0));
    await t.pump();
    expect((start!.day, end!.day), (23, 25));
  });

  testWidgets('zoomed out, a short bar keeps both grips inside it', (t) async {
    // 20 a day: a one-day bar is 20, short of two grips side by side.
    await pumpBar(t, days: 1, width: 200);
    final bar = t.getRect(find.byKey(const Key('bar-face')));
    expect(bar.width, 20);
    for (var g = 0; g < 2; g++) {
      final r = t.getRect(find.byType(BarGrip).at(g));
      expect(r.left, greaterThanOrEqualTo(bar.left - 0.01));
      expect(r.right, lessThanOrEqualTo(bar.right + 0.01));
      expect(r.top, greaterThanOrEqualTo(bar.top - 0.01));
      expect(r.bottom, lessThanOrEqualTo(bar.bottom + 0.01));
    }
    // Diagonal: the start in the bottom row, the end in the top row.
    expect(
      t.getRect(find.byKey(const Key('bar-start'))).top,
      greaterThanOrEqualTo(t.getRect(find.byKey(const Key('bar-end'))).bottom),
    );
    // Narrower than a grip: the grips take the bar's width, still inside.
    await pumpBar(t, days: 1, width: 100);
    expect(t.getSize(find.byType(BarGrip).first).width, 10);
    expect(find.byKey(const Key('bar-end')).hitTestable(), findsOneWidget);
    expect(find.byKey(const Key('bar-start')).hitTestable(), findsOneWidget);
  });

  testWidgets('a bar narrower than 8 hides its label', (t) async {
    await pumpBar(t, days: 1, width: 70);
    expect(find.byType(BarGrip), findsNWidgets(2));
    expect(find.byType(FitText), findsNothing);
  });

  testWidgets('dragging a grip moves that end', (t) async {
    DateTime? end;
    await pumpBar(t, days: 3, onDates: (a, b) => end = b);
    await t.drag(find.byKey(const Key('bar-end')), const Offset(100, 0));
    await t.pump();
    expect((end!.month, end!.day), (11, 25));
  });

  testWidgets('a bar fills its row but for a hair', (t) async {
    await pumpBar(t, days: 3);
    final h = t.getSize(find.byKey(const Key('bar-face'))).height;
    expect(h, greaterThanOrEqualTo(ChartBoard.rowExtent - 4));
    expect(h, lessThan(ChartBoard.rowExtent), reason: 'the row shows a hair');
  });

  // A bar shorter than its length's words says them beside it, whole
  // (유저 2026-11-30): not squeezed into the bar's own width.
  testWidgets('a short bar says its whole length on its right', (t) async {
    await pumpBar(t, days: 2, width: 100);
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
