import 'dart:async';

import 'package:anisched/src/models/dashboard.dart';
import 'package:anisched/src/models/lanes.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

/// A reader whose board waits behind [gate]: the time a real document
/// takes to answer after a write.
class SlowBoard extends SyncCatalogueReader {
  SlowBoard(super.store);

  Completer<void>? gate;

  @override
  Future<ScheduleBoard> board({
    bool includeDone = false,
    bool includeHandedOff = false,
    bool includeArchived = false,
    CalendarBasis basis = CalendarBasis.work,
  }) async {
    await gate?.future;
    return super.board(
      includeDone: includeDone,
      includeHandedOff: includeHandedOff,
      includeArchived: includeArchived,
      basis: basis,
    );
  }
}

/// The rows' keys from top to bottom, by [prefix].
List<String> order(WidgetTester t, String prefix) {
  final found = find.byWidgetPredicate(
    (w) =>
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith(prefix),
  );
  final rows = [
    for (final e in found.evaluate())
      (
        (e.widget.key! as ValueKey<String>).value,
        t.getTopLeft(find.byWidget(e.widget)).dy,
      ),
  ]..sort((a, b) => a.$2.compareTo(b.$2));
  return [for (final r in rows) r.$1];
}

void main() {
  // A row dragged to a new place stays there (유저 2026-11-30): drawn in
  // the new order at once, never back in the old one while the document
  // is read again, and the rows are the same ones (no list made anew).
  for (final (view, prefix, grip) in [
    (AppView.list, 'line-', 'grip-'),
    (AppView.timeline, 'tl-label-', 'tl-grip-'),
  ]) {
    testWidgets('${view.name}: a reordered row stays put while the document '
        'answers', (t) async {
      t.view.physicalSize = const Size(1280, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      chartView.value = const ChartView();
      final store = sampleCatalogue(now);
      final reader = SlowBoard(store);
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AppShell(
            initialView: view,
            reader: reader,
            store: store,
            clock: () => now,
          ),
        ),
      );
      await t.pumpAndSettle();
      final before = order(t, prefix);
      expect(before.length, greaterThan(2));
      final grips = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith(grip),
      );
      final first = t.element(find.byKey(ValueKey(before.first)));
      // The document answers only when the gate opens.
      final gate = reader.gate = Completer<void>();
      final rowHeight =
          t.getTopLeft(find.byKey(ValueKey(before[1]))).dy -
          t.getTopLeft(find.byKey(ValueKey(before[0]))).dy;
      final g = await t.startGesture(t.getCenter(grips.first));
      await t.pump(const Duration(milliseconds: 50));
      for (var i = 0; i < 6; i++) {
        await g.moveBy(Offset(0, rowHeight * 1.6 / 6));
        await t.pump(const Duration(milliseconds: 20));
      }
      await g.up();
      await t.pumpAndSettle();
      final want = [before[1], before[2], before[0], ...before.skip(3)];
      expect(order(t, prefix), want, reason: 'new order before the answer');
      // The answer comes: the same order, the same rows.
      gate.complete();
      reader.gate = null;
      await t.pumpAndSettle();
      expect(order(t, prefix), want);
      expect(
        t.element(find.byKey(ValueKey(before.first))),
        same(first),
        reason: 'the row was kept, not made anew',
      );
    });
  }
}
