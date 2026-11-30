import 'support/sample_catalogue.dart';

import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/ui/client_chip.dart';
import 'package:anisched/src/ui/palette.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'register_view_test.dart' show pumpRegister;

final now = DateTime(2026, 11, 27, 14);

void main() {
  // The colour is a band down the chip's left edge, the chip's whole
  // height (유저 2026-11-30) — no square before the name.
  testWidgets('a chip wears its colour as a band down its left edge; none, '
      'no band; compact, the first letter', (t) async {
    const tag = (name: 'Studio Kumo', color: Color(0xFF2E9E6B));
    await t.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            ColorChip.of(tag, key: const Key('chip')),
            const ColorChip('No colour', null, key: Key('plain')),
            ColorChip.of(tag, compact: true),
          ],
        ),
      ),
    );
    expect(find.text('Studio Kumo'), findsOneWidget);
    expect(find.text('S'), findsOneWidget);
    expect(find.byTooltip('Studio Kumo'), findsOneWidget);
    final chip = find.byKey(const Key('chip'));
    final band = find.descendant(
      of: chip,
      matching: find.byKey(const Key('color-band')),
    );
    final border =
        (t.widget<DecoratedBox>(band).decoration as BoxDecoration).border!
            as Border;
    expect(border.left.color, tag.color);
    expect(border.left.width, ColorBand.width);
    // The whole height inside the chip's line, at its left edge.
    final box = t.getRect(chip);
    final b = t.getRect(band);
    expect(b.left, closeTo(box.left + 1, 0.1));
    expect(b.height, closeTo(box.height - 2, 0.1));
    expect(
      t.getTopLeft(find.text('Studio Kumo')).dx,
      greaterThan(b.left + ColorBand.width),
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('plain')),
        matching: find.byKey(const Key('color-band')),
      ),
      findsNothing,
    );
  });

  testWidgets('the register screen sets a picked client\'s colour', (t) async {
    final store = await pumpRegister(t, const Size(1440, 900));
    final id = store.addClient('스튜디오 아침');
    await t.tap(find.byKey(const Key('pick-client')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('client-color')), findsNothing);
    await t.tap(find.text('스튜디오 아침').last);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('client-color')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('color-preset-2')));
    await t.pumpAndSettle();
    final row = store.clients().firstWhere((c) => c.id == id);
    expect(row.color, colorPresets[2].toARGB32());
  });

  // The same chip on every screen (유저 2026-11-29): a narrow line
  // squeezes its name, never shrinks it to the square.
  testWidgets('list lines show the client\'s chip on every screen', (t) async {
    for (final width in const [390.0, 1280.0]) {
      t.view.physicalSize = Size(width, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final store = sampleCatalogue(now);
      await t.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: AppTheme.light(),
          home: AppShell(
            reader: SyncCatalogueReader(store),
            store: store,
            clock: () => now,
          ),
        ),
      );
      await t.pump();
      await t.pump();
      final chips = t.widgetList<ColorChip>(find.byType(ColorChip));
      expect(chips, isNotEmpty);
      expect(chips.every((c) => !c.compact), isTrue, reason: '$width');
    }
  });
}
