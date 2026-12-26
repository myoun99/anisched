import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

/// Pixels of [key]'s boundary, read with [at] (logical = physical here).
Future<Color Function(double x, double y)> pixels(
  WidgetTester t,
  GlobalKey key,
) async {
  final box = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final (ByteData data, int w) = (await t.runAsync(() async {
    final image = await box.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final w = image.width;
    image.dispose();
    return (data!, w);
  }))!;
  return (double x, double y) {
    final i = (y.floor() * w + x.floor()) * 4;
    return Color.fromARGB(
      data.getUint8(i + 3),
      data.getUint8(i),
      data.getUint8(i + 1),
      data.getUint8(i + 2),
    );
  };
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
  // A sheet's grid (유저 2026-11-29): every cell's lines, in the ruler
  // and the body, over every ground; never dropped when zoomed out.
  testWidgets('the ruler draws every day edge and row, merged cells whole', (
    t,
  ) async {
    final key = GlobalKey();
    // 10 days of 40 from Nov 25: December starts at column 6.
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
    final px = await pixels(t, key);
    final note = at.note + ChartHeader.noteRow / 2;
    final weekday = at.weekday + ChartHeader.weekdayRow / 2;
    for (final y in [note, weekday]) {
      for (var i = 0; i < 10; i++) {
        expect(px(i * 40.0, y), near(grid), reason: 'day $i at $y');
      }
      expect(px(20, y), isNot(near(grid)), reason: 'mid-cell');
    }
    // A line over every row, and under the weekdays too (left of the
    // labels, which are centred in their cells).
    for (final y in [at.year, at.month, at.date, at.weekday, at.note]) {
      expect(px(5, y), near(grid), reason: 'row at $y');
    }
    // Month row: no line between two days of one month, one where
    // December starts.
    final month = at.month + ChartHeader.spanRow / 2 + 3;
    expect(px(80, month), isNot(near(grid)));
    expect(px(240, month), near(grid));
  });

  testWidgets('zoomed right out, every day still has its line', (t) async {
    final key = GlobalKey();
    // 100 days in 400: 4 a day.
    final window = ChartWindow(DateTime(2026, 11, 1), 100);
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
    final at = ChartHeader.layout(defaultRulerRows);
    final px = await pixels(t, key);
    final y = at.note + ChartHeader.noteRow / 2;
    for (var i = 0; i < 100; i++) {
      final line = px(i * 4.0, y);
      final cell = px(i * 4.0 + 2, y);
      expect(line, isNot(cell), reason: 'day $i');
    }
  });

  testWidgets('the body\'s grid shows on a day off and today too', (t) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    chartView.value = const ChartView();
    final now = DateTime(2026, 11, 27, 14);
    final store = sampleCatalogue(now);
    final key = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: AppShell(
            initialView: AppView.timeline,
            reader: SyncCatalogueReader(store),
            store: store,
            clock: () => now,
          ),
        ),
      ),
    );
    await t.pump();
    final at = t.element(find.byType(ChartHeader).first);
    final grid = chartGrid(at);
    // Today's column lies over its lines, multiplied (유저 2026-12-26).
    final coat = chartTodayCoats(at).single.color;
    final coated = Color.from(
      alpha: 1,
      red: grid.r * coat.r,
      green: grid.g * coat.g,
      blue: grid.b * coat.b,
    );
    final ruler = t.getRect(find.byType(ChartHeader).first);
    final window = t.widget<ChartBoard>(find.byType(ChartBoard)).window.value;
    final px = await pixels(t, key);
    // Under the last row: the empty body, its columns on their grounds.
    final y = t.view.physicalSize.height - 160;
    final panel = px(ruler.left + 3, y);
    var lines = 0;
    var onTint = 0;
    for (var x = ruler.left; x < ruler.right; x++) {
      if (!anyOf(near(grid), near(coated)).matches(px(x, y), {})) continue;
      lines++;
      // Its neighbour's ground: a day off's, a band's or today's.
      if (px(x + 3, y) != panel) onTint++;
    }
    expect(lines, greaterThanOrEqualTo(window.shown), reason: 'every day');
    expect(onTint, greaterThan(0), reason: 'lines over tinted days');
  });
}
