// A stretch's length (2주2일) on the bars and on the details' date rows:
// one function, the same words (유저 2026-11-29).
import 'package:anisched/src/ui/format.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'stats_view_test.dart' show pumpStats;

void main() {
  testWidgets('a bar of several days says its length bottom right; the '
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
    // Bottom right of its bar.
    final face = t.getRect(
      find.descendant(
        of: find.byWidget(bar),
        matching: find.byKey(const Key('bar-face')),
      ),
    );
    final r = t.getRect(text);
    expect(r.right, lessThanOrEqualTo(face.right));
    expect(r.center.dy, greaterThan(face.center.dy));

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
}
