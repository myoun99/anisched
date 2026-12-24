import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';
import 'support/store_reads.dart';

final now = DateTime(2026, 11, 27, 14);
late CatalogueStore _store;

Future<void> pumpWork(
  WidgetTester t, {
  AppView view = AppView.work,
  Size size = const Size(1280, 900),
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  chartView.value = const ChartView();
  final store = _store = sampleCatalogue(now);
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

/// The work bars on screen, widest first: (their card's key, the drawn
/// bar's rect). A plan span's bar (`span:<id>`) names its card.
List<(String, Rect)> bars(WidgetTester t) {
  final cardOf = {
    for (final s in _store.calendarLayout().layout.spans) s.key: s.group,
  };
  final out = <(String, Rect)>[];
  for (final e
      in find
          .byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith('work-bar-'),
          )
          .evaluate()) {
    final key = (e.widget.key! as ValueKey<String>).value.substring(
      'work-bar-'.length,
    );
    final tap = find.descendant(
      of: find.byWidget(e.widget),
      matching: find.byKey(const Key('bar-tap')),
    );
    if (tap.evaluate().isEmpty) continue;
    out.add((cardOf[key] ?? key, t.getRect(tap)));
  }
  return out..sort((a, b) => b.$2.width.compareTo(a.$2.width));
}

Finder details(String key) => find.byKey(Key('details-due-$key'));

/// A tap on the board off every bar: under the last lane.
Future<void> tapBlank(WidgetTester t) async {
  final board = t.getRect(find.byKey(const Key('chart-blank')));
  await t.tapAt(Offset(board.center.dx, board.bottom - 12));
  await t.pump();
}

void main() {
  testWidgets('a tap anywhere on a bar opens it; off the bars closes', (
    t,
  ) async {
    await pumpWork(t);
    final (key, r) = bars(t).first;
    expect(r.width, greaterThan(60), reason: 'room for the five spots');
    for (final (name, x) in [
      ('left edge', r.left + 3),
      ('left end', r.left + 18),
      ('middle', r.center.dx),
      ('right end', r.right - 18),
      ('right edge', r.right - 3),
    ]) {
      await t.tapAt(Offset(x, r.center.dy));
      await t.pump();
      expect(details(key), findsOneWidget, reason: name);
      await tapBlank(t);
      expect(details(key), findsNothing, reason: 'closed after $name');
    }
  });

  testWidgets('a tap that wobbles 2 px still opens', (t) async {
    await pumpWork(t);
    final (key, r) = bars(t).first;
    final g = await t.startGesture(r.center);
    await g.moveBy(const Offset(2, 1));
    await g.up();
    await t.pump();
    expect(details(key), findsOneWidget);
  });

  testWidgets('another bar\'s tap switches the details over', (t) async {
    await pumpWork(t);
    final all = bars(t);
    final (a, ra) = all[0];
    await t.tapAt(ra.center);
    await t.pump();
    expect(details(a), findsOneWidget);
    // The panel took room: find the other bar again.
    final (b, rb) = bars(t).firstWhere((x) => x.$1 != a);
    await t.tapAt(rb.center);
    await t.pump();
    expect(details(b), findsOneWidget);
    expect(details(a), findsNothing);
  });

  testWidgets('a timeline bar\'s tap opens its row too', (t) async {
    await pumpWork(t, view: AppView.timeline);
    final bar = find
        .byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('tl-bar-'),
        )
        .first;
    final key = (t.widget(bar).key! as ValueKey<String>).value.substring(
      'tl-bar-'.length,
    );
    final tap = find.descendant(
      of: bar,
      matching: find.byKey(const Key('bar-tap')),
    );
    await t.tapAt(t.getRect(tap).centerRight - const Offset(3, 0));
    await t.pump();
    expect(details(key), findsOneWidget);
  });

  testWidgets('the pressed row stays in sight when its card takes the lower '
      'half', (t) async {
    await pumpWork(t, view: AppView.timeline, size: const Size(390, 844));
    final rows = find.byWidgetPredicate(
      (w) => '${w.key}'.contains("'tl-label-"),
    );
    final low = rows.hitTestable().last;
    final key = t.widget(low).key!;
    final pill = find.byKey(const Key('timer-pill'));
    await t.tapAt(t.getRect(low).topLeft + const Offset(30, 12));
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('card-panel')), findsOneWidget);
    expect(find.byKey(key).hitTestable(), findsOneWidget);
    expect(
      t.getRect(find.byKey(key)).bottom,
      lessThanOrEqualTo(t.getRect(pill).top + 0.5),
    );
  });

  testWidgets('a pinch over a bar carries nothing', (t) async {
    await pumpWork(t);
    final (_, r) = bars(t).first;
    final before = _store.calendarLayout().layout;
    final a = await t.startGesture(r.center);
    final b = await t.startGesture(r.center + const Offset(80, 60), pointer: 2);
    await t.pump(const Duration(milliseconds: 500));
    await a.moveBy(const Offset(-60, 0));
    await b.moveBy(const Offset(60, 0));
    await a.up();
    await b.up();
    await t.pump();
    expect(_store.calendarLayout().layout.sameAs(before), isTrue);
  });
}
