// A stretch's length (2주2일) on the bars and on the details' date rows:
// one function, the same words (유저 2026-11-29).
import 'package:anisched/src/ui/format.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'stats_view_test.dart' show pumpStats;

void main() {
  testWidgets('a bar of several days says its length at its right end; the '
      'details say the same', (t) async {
    chartView.value = const ChartView();
    await pumpStats(t, const Size(1440, 900), view: AppView.timeline);
    await t.pumpAndSettle();
    final lengths = find.byKey(const Key('bar-length'));
    expect(lengths, findsWidgets);
    // A card's own bar (not a bundle's): its tap opens the details.
    final own = find.byWidgetPredicate(
      (w) => w is ChartBar && '${w.key}'.startsWith("[<'tl-bar-"),
    );
    final text = find
        .descendant(of: own, matching: find.byKey(const Key('bar-length')))
        .first;
    final bar = t.widget<ChartBar>(
      find.ancestor(of: text, matching: find.byType(ChartBar)).first,
    );
    final want = spanLengthText(bar.start, bar.end);
    expect(want, isNotNull);
    expect(t.widget<Text>(text).data, want);
    // At the right end of its bar.
    final face = t.getRect(
      find.descendant(
        of: find.byWidget(bar),
        matching: find.byKey(const Key('bar-face')),
      ),
    );
    final r = t.getRect(text);
    expect(r.right, lessThanOrEqualTo(face.right));
    expect(r.left, greaterThan(face.center.dx));
    expect(r.center.dy, closeTo(face.center.dy, 1));

    // Its card's details: the schedule row ends with the same words.
    await t.tapAt(face.center);
    await t.pumpAndSettle();
    final row = find.byWidgetPredicate(
      (w) => '${w.key}'.startsWith("[<'span-production-"),
    );
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.text(want!)),
      findsOneWidget,
    );
  });

  // A mouse resting on a bar always shows its whole words — cut or not
  // (유저 2026-11-30).
  testWidgets('hovering a bar shows its whole words', (t) async {
    chartView.value = const ChartView();
    await pumpStats(t, const Size(1440, 900), view: AppView.timeline);
    await t.pumpAndSettle();
    final own = find.byWidgetPredicate(
      (w) => w is ChartBar && '${w.key}'.startsWith("[<'tl-bar-"),
    );
    final bar = t.widget<ChartBar>(own.first);
    final hint = bar.hint ?? fail('no hint');
    expect(hint, contains(bar.stage ?? fail('no stage')));
    expect(hint, contains(formatDate(bar.start)));
    expect(hint, contains(' → '));
    final length = spanLengthText(bar.start, bar.end);
    if (length != null) expect(hint, endsWith(length));
    expect(find.text(hint), findsNothing);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(
      t.getCenter(
        find.descendant(
          of: own.first,
          matching: find.byKey(const Key('bar-face')),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text(hint), findsOneWidget);
  });
}
