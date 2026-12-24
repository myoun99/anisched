import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

/// A card opened beside or under a chart takes days from it, never the
/// width of one: the bar pressed stays under the finger.
void main() {
  setUp(() {
    chartView.value = const ChartView();
    chartPeriod.value = ChartPeriod.running;
  });
  tearDown(() => chartPeriod.value = ChartPeriod.running);

  Future<void> pump(WidgetTester t, AppView view, Size size) async {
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
  }

  // The ruler's days, spare ones and all: where they lie and how wide.
  Rect days(WidgetTester t) =>
      t.getRect(find.byKey(const Key('ruler-press')).first);
  final card = find.byKey(const Key('card-panel'));

  final labels = find.byWidgetPredicate(
    (w) => '${w.key}'.contains("'tl-label-"),
  );

  /// What is drawn of each bar in sight.
  List<Rect> bars(WidgetTester t) => [
    for (final e in find.byKey(const Key('bar-tap')).hitTestable().evaluate())
      t.getRect(find.byElementPredicate((x) => x == e)),
  ];

  const lying = [Size(844, 390), Size(1280, 800)];
  for (final size in const [...lying, Size(390, 844)]) {
    for (final view in [AppView.timeline, AppView.work]) {
      for (final span in ChartPeriod.values) {
        // A lane's name opens no card.
        if (view == AppView.work &&
            size.width > size.height &&
            span != ChartPeriod.running) {
          continue;
        }
        testWidgets('$size ${view.name} ${span.name}: the days stay put', (
          t,
        ) async {
          chartPeriod.value = span;
          await pump(t, view, size);
          final was = days(t);
          if (size.width > size.height && span != ChartPeriod.running) {
            // The bars of these lie where the card comes: by its name.
            await t.tapAt(
              t.getRect(labels.hitTestable().first).centerLeft +
                  const Offset(14, 0),
            );
          } else {
            final left = bars(t).reduce((a, b) => a.left <= b.left ? a : b);
            await t.tapAt(left.centerLeft + const Offset(3, 0));
          }
          await t.pump();
          expect(card, findsOneWidget);
          expect(days(t), rectMoreOrLessEquals(was, epsilon: 0.05));
          await t.tap(find.byKey(const Key('card-close')));
          await t.pump();
          expect(card, findsNothing);
          expect(days(t), rectMoreOrLessEquals(was, epsilon: 0.05));
        });
      }
    }
  }

  for (final size in lying) {
    for (final view in [AppView.timeline, AppView.work]) {
      for (final span in [ChartPeriod.running, ChartPeriod.month]) {
        testWidgets('$size ${view.name} ${span.name}: a bar the card would '
            'lie over moves out from under it', (t) async {
          chartPeriod.value = span;
          await pump(t, view, size);
          final was = days(t);
          final pill = t.getRect(find.byKey(const Key('timer-pill')));
          final far = bars(t)
              .where((b) => !b.overlaps(pill))
              .reduce((a, b) => a.right >= b.right ? a : b);
          await t.tapAt(far.centerRight - const Offset(3, 0));
          await t.pump();
          final edge = t.getRect(card).left;
          final is_ = days(t);
          expect(is_.width, closeTo(was.width, 0.05));
          expect(
            far.right,
            greaterThan(edge - 56),
            reason: 'it would be covered',
          );
          // The press is just clear of the card, no further.
          final day = was.width / (span == ChartPeriod.month ? 30 : 32);
          final moved = span == ChartPeriod.month
              ? was.left - is_.left
              : chartView.value.shift * day;
          expect(far.right - 3 - moved, lessThan(edge));
          expect(far.right - 3 - moved, greaterThan(edge - 57 - day));
        });
      }
    }
  }

  test('the deadline\'s flag goes where nothing is written', () {
    ({double left, bool up}) at(
      List<(double, double)> names, {
      List<(double, double)>? months = const [],
      double x = 200,
    }) => flagPlace(
      x: x,
      width: 60,
      lo: 0,
      hi: 400,
      names: names,
      months: months,
    );
    expect(at([]), (left: 140, up: false));
    // A holiday before the line: after it.
    expect(at([(100, 156)]), (left: 198, up: false));
    // On both sides: beside the month's name.
    expect(at([(100, 156), (200, 256)]), (left: 140, up: true));
    expect(at([(100, 156), (200, 256)], months: [(150, 190)]), (
      left: 198,
      up: true,
    ));
    // By the chart's edge: the side in sight.
    expect(at([], x: 30), (left: 28, up: false));
  });
}
