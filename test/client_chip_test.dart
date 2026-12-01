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
      'no band', (t) async {
    const tag = (name: 'Studio Kumo', color: Color(0xFF2E9E6B));
    await t.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            ColorChip.of(tag, key: const Key('chip')),
            const ColorChip('No colour', null, key: Key('plain')),
          ],
        ),
      ),
    );
    expect(find.text('Studio Kumo'), findsOneWidget);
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
      // The chip, name and band, at every width (no letter square).
      final chips = find.byType(ColorChip);
      expect(chips, findsWidgets, reason: '$width');
      expect(
        find.descendant(
          of: chips.first,
          matching: find.byKey(const Key('color-band')),
        ),
        findsOneWidget,
      );
    }
  });

  // A work's band is the line's left edge (유저 2026-12-01): nothing
  // before it but the grip; the names keep the line's inset.
  testWidgets('a work\'s band sits at the line\'s left edge', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = sampleCatalogue(now);
    final work = store.works().first;
    store.setWorkColor(work.id, 0xFF3B6FE0);
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AppShell(
          reader: SyncCatalogueReader(store),
          store: store,
          clock: () => now,
        ),
      ),
    );
    await t.pumpAndSettle();
    final g = store.partGroups().firstWhere((g) => g.workId == work.id);
    final line = find.byKey(Key('line-${g.key}'));
    final band = find.descendant(
      of: line,
      matching: find.byWidgetPredicate(
        (w) =>
            w.key == const Key('color-band') &&
            w is DecoratedBox &&
            ((w.decoration as BoxDecoration).border! as Border).left.color ==
                const Color(0xFF3B6FE0),
      ),
    );
    expect(band, findsOneWidget);
    expect(t.getRect(band).left, t.getRect(line).left, reason: 'no gap');
    expect(t.getRect(band).height, t.getRect(line).height, reason: 'whole');
  });

  // In the statistics a work with a colour of its own is a chip with its
  // band, as a client is; one without stays plain words.
  testWidgets('the statistics\' works wear their own colour as a band', (
    t,
  ) async {
    t.view.physicalSize = const Size(1280, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = sampleCatalogue(now);
    final works = store.works();
    // The oldest work has finished cuts in the range, so a row here.
    store.setWorkColor(works.last.id, 0xFFD94B4B);
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AppShell(
          initialView: AppView.stats,
          reader: SyncCatalogueReader(store),
          store: store,
          clock: () => now,
        ),
      ),
    );
    await t.pumpAndSettle();
    final chips = t.widgetList<ColorChip>(find.byType(ColorChip));
    expect(
      chips.where(
        (c) => c.name == works.last.title && c.color == const Color(0xFFD94B4B),
      ),
      hasLength(1),
    );
    expect(chips.where((c) => c.name == works[1].title), isEmpty);
    expect(t.takeException(), isNull);
  });
}
