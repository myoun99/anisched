import 'dart:ui' as ui;

import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// The ruler's pixel at [at] (logical, from its top left).
Future<Color> pixel(WidgetTester t, GlobalKey key, Offset at) async {
  final box = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = (await t.runAsync(() async {
    final image = await box.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final w = image.width;
    image.dispose();
    return (data!, w);
  }))!;
  final (data, w) = bytes;
  final i = (at.dy.floor() * w + at.dx.floor()) * 4;
  return Color.fromARGB(
    data.getUint8(i + 3),
    data.getUint8(i),
    data.getUint8(i + 1),
    data.getUint8(i + 2),
  );
}

/// Within a step or two of 8-bit rounding.
Matcher near(Color c) => predicate<Color>(
  (x) =>
      (x.r - c.r).abs() < 0.012 &&
      (x.g - c.g).abs() < 0.012 &&
      (x.b - c.b).abs() < 0.012,
  'near $c',
);

void main() {
  // A sheet's default grid on the ruler (유저 2026-11-29): a faint line
  // at each day's edge through the lower rows, merged cells' edges only
  // in the year and month rows.
  testWidgets('the ruler draws a line at day edges, not mid-cell', (t) async {
    final key = GlobalKey();
    // 10 days of 40 in a window starting on a month's 25th: the month
    // row has an edge at day 7 (the 1st).
    final window = ChartWindow(DateTime(2026, 11, 25), 10);
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: key,
            child: SizedBox(
              width: 400,
              child: ChartHeader(window: window, today: DateTime(2026, 1, 1)),
            ),
          ),
        ),
      ),
    );
    final grid = chartGrid(t.element(find.byType(ChartHeader)));
    final at = ChartHeader.layout(defaultRulerRows);
    final note = at.note + ChartHeader.noteRow / 2;
    expect(
      await pixel(t, key, Offset(39.5, note)),
      near(grid),
      reason: 'day edge',
    );
    expect(
      await pixel(t, key, Offset(20, note)),
      isNot(near(grid)),
      reason: 'mid-cell',
    );
    // A row's top edge.
    expect(await pixel(t, key, Offset(20, at.note - 0.5)), near(grid));
    // Month row: no line between days 2 and 3, one where December starts.
    final month = at.month + ChartHeader.spanRow / 2 + 3;
    expect(await pixel(t, key, Offset(79.5, month)), isNot(near(grid)));
    expect(await pixel(t, key, Offset(239.5, month)), near(grid));
  });
}
