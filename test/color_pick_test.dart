import 'dart:io';
import 'dart:ui' as ui;

import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/ui/color_pick.dart';
import 'package:anisched/src/ui/palette.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/capture/capture_test.dart' show loadFonts;
import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

Future<void> pumpButton(
  WidgetTester t, {
  required Color? color,
  required ValueChanged<Color> onPicked,
  VoidCallback? onCleared,
}) => t.pumpWidget(
  MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(
      body: Center(
        child: ColorPickButton(
          color: color,
          onPicked: onPicked,
          onCleared: onCleared,
        ),
      ),
    ),
  ),
);

void main() {
  test('twelve presets, the eight given by id among them unchanged', () {
    expect(colorPresets, hasLength(12));
    expect(colorPresets.toSet(), hasLength(12));
    // A colour given by id (id % 8) is still offered as it was.
    for (final c in clientSwatches) {
      expect(colorPresets, contains(c));
    }
    expect(clientSwatches, hasLength(8));
  });

  test('HEX there and back', () {
    expect(colorHex(const Color(0xFF3B6FE0)), '#3B6FE0');
    expect(parseColorHex('#3b6fe0'), const Color(0xFF3B6FE0));
    expect(parseColorHex('3B6FE0'), const Color(0xFF3B6FE0));
    expect(parseColorHex('#12'), isNull);
    expect(parseColorHex('zzzzzz'), isNull);
  });

  test('the triangle\'s corners are the hue, white and black', () {
    final shape = WheelShape(const Size(240, 240), 200);
    (double, double) near((double, double) v) =>
        ((v.$1 * 100).round() / 100, (v.$2 * 100).round() / 100);
    expect(near(shape.at(shape.hueCorner)), (1, 1));
    expect(near(shape.at(shape.white)), (0, 1));
    expect(shape.at(shape.black).$2, closeTo(0, 0.01));
    // Any point inside, there and back.
    final p = shape.pointOf(0.4, 0.7);
    final (s, v) = shape.at(p);
    expect(s, closeTo(0.4, 0.001));
    expect(v, closeTo(0.7, 0.001));
    // Outside the triangle: brought to its edge, never past it.
    final (so, vo) = shape.at(shape.hueCorner * 3 - shape.center * 2);
    expect(so, inInclusiveRange(0, 1));
    expect(vo, inInclusiveRange(0, 1));
  });

  testWidgets(
    'a preset is picked with one tap; no cell for none unless asked',
    (t) async {
      Color? picked;
      await pumpButton(t, color: colorPresets[0], onPicked: (c) => picked = c);
      await t.tap(find.byKey(const Key('color-pick')));
      await t.pumpAndSettle();
      for (var i = 0; i < 12; i++) {
        expect(find.byKey(Key('color-preset-$i')), findsOneWidget);
      }
      expect(find.byKey(const Key('color-custom')), findsOneWidget);
      expect(find.byKey(const Key('color-none')), findsNothing);
      await t.tap(find.byKey(const Key('color-preset-6')));
      await t.pumpAndSettle();
      expect(picked, colorPresets[6]);
    },
  );

  // The button is its colour and nothing on it (유저 2026-11-30); with no
  // colour, an empty outlined square.
  testWidgets('the button is a plain square of its colour, empty for none', (
    t,
  ) async {
    await pumpButton(t, color: colorPresets[2], onPicked: (_) {});
    final button = find.byKey(const Key('color-pick'));
    expect(
      find.descendant(of: button, matching: find.byType(Icon)),
      findsNothing,
    );
    expect(find.byKey(const Key('color-empty')), findsNothing);
    await pumpButton(t, color: null, onPicked: (_) {}, onCleared: () {});
    expect(find.byKey(const Key('color-empty')), findsOneWidget);
    expect(
      find.descendant(of: button, matching: find.byType(Icon)),
      findsNothing,
    );
    // Still opens the colours.
    await t.tap(button);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('color-preset-0')), findsOneWidget);
  });

  testWidgets('any other colour from the wheel: the ring turns the hue, the '
      'triangle sets how light and strong; HEX may be typed', (t) async {
    Color? picked;
    var cleared = 0;
    await pumpButton(
      t,
      color: colorPresets[7],
      onPicked: (c) => picked = c,
      onCleared: () => cleared++,
    );
    await t.tap(find.byKey(const Key('color-pick')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('color-none')), findsOneWidget);
    await t.tap(find.byKey(const Key('color-custom')));
    await t.pumpAndSettle();
    final wheel = find.byKey(const Key('color-wheel'));
    final box = t.getRect(wheel);
    HSVColor shown() => t.widget<ColorWheel>(wheel).color;
    expect(shown().toColor(), colorPresets[7]);
    // The ring's right edge: hue 0 (red).
    await t.tapAt(Offset(box.right - 6, box.center.dy));
    await t.pump();
    expect(shown().hue, closeTo(0, 2));
    // A drag from the ring stays the ring's: down to hue 90.
    final g = await t.startGesture(Offset(box.right - 6, box.center.dy));
    await g.moveTo(Offset(box.center.dx, box.bottom - 6));
    await t.pump();
    expect(shown().hue, closeTo(90, 3));
    await g.up();
    // The triangle's hue corner: full colour.
    final shape = WheelShape(box.size, shown().hue);
    await t.tapAt(
      box.topLeft + shape.pointOf(1, 1) * 0.98 + shape.center * 0.02,
    );
    await t.pump();
    expect(shown().saturation, greaterThan(0.9));
    expect(shown().value, greaterThan(0.9));
    // Typed HEX wins.
    await t.enterText(find.byKey(const Key('color-hex')), '#112233');
    await t.pump();
    expect(shown().toColor(), const Color(0xFF112233));
    await t.tap(find.byKey(const Key('color-ok')));
    await t.pumpAndSettle();
    expect(picked, const Color(0xFF112233));
    // A colour off the presets shows in the custom cell; backing out of
    // the wheel changes nothing; none clears.
    picked = null;
    await pumpButton(
      t,
      color: const Color(0xFF112233),
      onPicked: (c) => picked = c,
      onCleared: () => cleared++,
    );
    await t.tap(find.byKey(const Key('color-pick')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('color-custom')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('color-cancel')));
    await t.pumpAndSettle();
    expect(picked, isNull);
    await t.tap(find.byKey(const Key('color-pick')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('color-none')));
    await t.pumpAndSettle();
    expect(cleared, 1);
    expect(t.takeException(), isNull);
  });

  // A work's own colour (유저 2026-11-30), set where works are listed,
  // and taken away again.
  testWidgets('a work takes a colour in the register\'s list, and loses it', (
    t,
  ) async {
    t.view.physicalSize = const Size(1280, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = sampleCatalogue(now);
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AppShell(
          initialView: AppView.register,
          reader: SyncCatalogueReader(store),
          store: store,
          clock: () => now,
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pick-work')));
    await t.pumpAndSettle();
    final work = store.works().first;
    expect(work.color, isNull);
    await t.tap(find.byKey(Key('preset-color-${work.id}')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('color-preset-3')));
    await t.pumpAndSettle();
    expect(
      store.works().firstWhere((w) => w.id == work.id).color,
      colorPresets[3].toARGB32(),
    );
    await t.tap(find.byKey(Key('preset-color-${work.id}')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('color-none')));
    await t.pumpAndSettle();
    expect(store.works().firstWhere((w) => w.id == work.id).color, isNull);
    expect(t.takeException(), isNull);
  });

  // Pictures for the gallery: SHOTS=1 flutter test test/color_pick_test.dart
  if (Platform.environment['SHOTS'] == '1') {
    setUpAll(loadFonts);
    for (final wheel in [false, true]) {
      testWidgets('shot ${wheel ? 'wheel' : 'presets'}', (t) async {
        t.view.physicalSize = const Size(390, 520);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          RepaintBoundary(
            key: const Key('shot'),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.light(),
              home: Scaffold(
                body: Align(
                  alignment: const Alignment(0, -0.8),
                  child: ColorPickButton(
                    color: const Color(0xFF3F8FB5),
                    onPicked: (_) {},
                    onCleared: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await t.tap(find.byKey(const Key('color-pick')));
        await t.pumpAndSettle();
        if (wheel) {
          await t.tap(find.byKey(const Key('color-custom')));
          await t.pumpAndSettle();
        }
        final boundary = t.renderObject<RenderRepaintBoundary>(
          find.byKey(const Key('shot')),
        );
        await t.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          Directory('build/captures').createSync(recursive: true);
          File('build/captures/color-${wheel ? 'wheel' : 'presets'}.png')
              .writeAsBytesSync(png!.buffer.asUint8List());
        });
      });
    }
  }
}
