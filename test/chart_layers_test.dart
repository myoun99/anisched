// The charts' layers (유저 2026-12-26): the ground, the bars, then today's
// column multiplied over them; the bars all but fill their rows.
import 'dart:ui' as ui;

import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

void main() {
  for (final view in [AppView.timeline, AppView.work]) {
    for (final dark in [false, true]) {
      testWidgets('${view.name}${dark ? ' dark' : ''}: today tints the bars '
          'and the ground, and takes no press', (t) async {
        t.view.physicalSize = const Size(1280, 800);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final store = sampleCatalogue(now);
        final shot = GlobalKey();
        await t.pumpWidget(
          RepaintBoundary(
            key: shot,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: dark ? AppTheme.dark() : AppTheme.light(),
              home: AppShell(
                initialView: view,
                reader: SyncCatalogueReader(store),
                store: store,
                clock: () => now,
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        // A bar that runs over today and the day before it.
        final today = DateTime.utc(2026, 11, 27);
        final bar = find
            .byWidgetPredicate(
              (w) =>
                  w is ChartBar &&
                  w.start.isBefore(today) &&
                  w.end.isAfter(today),
            )
            .first;
        final widget = t.widget<ChartBar>(bar);
        final face = t.getRect(
          find.descendant(of: bar, matching: find.byKey(const Key('bar-face'))),
        );
        final window = widget.window.value;
        final board = t.getRect(find.byKey(const Key('chart-today-layer')));
        final day = board.width / window.days;
        final x = board.left + (window.indexOf(today) + 0.5) * day;
        // Under the words, near the bar's top.
        final on = Offset(x, face.top + 4);
        final image = (await t.runAsync(
          () =>
              (shot.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary)
                  .toImage(),
        ))!;
        final data = (await t.runAsync(
          () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
        ))!;
        (int, int, int) at(Offset p) {
          final i = (p.dy.round() * image.width + p.dx.round()) * 4;
          return (data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2));
        }

        // Red over it: its green falls behind its red.
        double green((int, int, int) c) => c.$2 / c.$1;
        void tinted(Offset p, String what) => expect(
          green(at(p)),
          lessThan(green(at(p - Offset(day, 0))) - 0.03),
          reason: what,
        );
        tinted(on, 'the bar');
        tinted(Offset(x, board.bottom - 4), 'the ground');

        await t.tapAt(on);
        await t.pumpAndSettle();
        expect(find.byKey(const Key('card-panel')), findsOneWidget);
      });
    }

    testWidgets('${view.name}: a sliver of the ground over and under a bar', (
      t,
    ) async {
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
      await t.pumpAndSettle();
      final row = view == AppView.work ? ChartBoard.plain : ChartBoard.planned;
      const line = 1.0;
      expect(ChartBoard.barTop, inInclusiveRange(1, 2));
      final under = row - ChartBoard.barTop - ChartBoard.barHeight - line;
      // On the schedule the plan's line takes the rest.
      final plan = view == AppView.work ? 0 : ChartPlanLine.height;
      expect(under - plan, inInclusiveRange(1, 2));
    });
  }
}
