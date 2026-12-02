import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/stage_sets.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:flutter/material.dart' hide UndoHistory;
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

/// Settings > 공정 (유저 2026-12-01): the roles (담당 — the stages I
/// take on) are made, renamed, deleted, and their stages edited a line
/// each, by the one device the presets use ([StageSets]).
final now = DateTime(2026, 11, 27, 14);

void main() {
  for (final size in const [Size(412, 915), Size(1280, 800)]) {
    testWidgets('roles at $size: a new one, its stages added, dragged, '
        'dropped; renamed; deleted and undone', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final store = sampleCatalogue(now);
      final history = UndoHistory.attach(store.db);
      addTearDown(history.detach);
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AppShell(
            initialView: AppView.settings,
            reader: SyncCatalogueReader(store),
            store: store,
            clock: () => now,
          ),
        ),
      );
      await t.pumpAndSettle();
      final roles = find.byKey(const Key('stage-roles'));
      await t.ensureVisible(roles);
      await t.pumpAndSettle();
      expect(find.text('내가 맡는 공정'), findsOneWidget);
      final before = store.roles().length;
      expect(
        find.descendant(of: roles, matching: find.byType(StageSets)),
        findsNothing,
      );

      // ＋: a name, an empty role.
      await t.tap(find.byKey(const Key('roles-add')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('name-input')), '배경');
      await t.tap(find.byKey(const Key('name-ok')));
      await t.pumpAndSettle();
      expect(store.roles().length, before + 1);
      final id = store.roles().last.id;
      expect(store.roles().last.stages, isEmpty);

      // Opened: its stages, a line each.
      final line = find.byKey(Key('roles-line-$id'));
      await t.ensureVisible(line);
      await t.pumpAndSettle();
      await t.tap(line);
      await t.pumpAndSettle();
      List<String> stages() =>
          store.roles().firstWhere((r) => r.id == id).stages;
      for (final (i, name) in ['배경', '색지정', '촬영'].indexed) {
        final field = find.byKey(Key('item-roles-$id-$i-name'));
        await t.ensureVisible(field);
        await t.enterText(field, name);
        await t.testTextInput.receiveAction(TextInputAction.done);
        await t.pumpAndSettle();
      }
      expect(stages(), ['배경', '색지정', '촬영']);
      expect(
        find.descendant(of: line, matching: find.text('3')),
        findsOneWidget,
        reason: 'how many, on the line',
      );

      // Dragged: the first to the end.
      await t.ensureVisible(line);
      await t.pumpAndSettle();
      final from = t.getCenter(find.byKey(Key('item-roles-$id-0-grip')));
      final to = t.getCenter(find.byKey(Key('item-roles-$id-2-grip')));
      final g = await t.startGesture(from);
      await t.pump(const Duration(milliseconds: 50));
      for (var i = 1; i <= 6; i++) {
        await g.moveTo(from + (to - from) * (i / 6) + const Offset(0, 8));
        await t.pump(const Duration(milliseconds: 20));
      }
      await g.up();
      await t.pumpAndSettle();
      expect(stages(), ['색지정', '촬영', '배경']);

      // ✕ drops one.
      await t.tap(find.byKey(Key('item-roles-$id-1-drop')));
      await t.pumpAndSettle();
      expect(stages(), ['색지정', '배경']);

      // Renamed in the line.
      await t.tap(
        find.descendant(
          of: line,
          matching: find.byKey(Key('preset-rename-$id')),
        ),
      );
      await t.pumpAndSettle();
      await t.enterText(find.byKey(Key('preset-name-$id')), '미술');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(store.roles().firstWhere((r) => r.id == id).name, '미술');

      // Deleted, and back with the notice's undo.
      await t.tap(
        find.descendant(
          of: find.byKey(Key('roles-line-$id')),
          matching: find.byKey(Key('preset-delete-$id')),
        ),
      );
      await t.pumpAndSettle();
      expect(store.roles().any((r) => r.id == id), isFalse);
      await t.tap(find.byKey(const Key('preset-undo')));
      await t.pumpAndSettle();
      expect(store.roles().firstWhere((r) => r.id == id).stages, ['색지정', '배경']);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('presets in settings: a new one with stages, ★ makes it the '
      'default, a new work takes its stages', (t) async {
    t.view.physicalSize = const Size(412, 915);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = sampleCatalogue(now);
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AppShell(
          initialView: AppView.settings,
          reader: SyncCatalogueReader(store),
          store: store,
          clock: () => now,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('작품의 공정 목록'), findsOneWidget);
    final basic = store.presets().single;
    expect(
      find.descendant(
        of: find.byKey(Key('presets-line-${basic.id}')),
        matching: find.text('기본'),
      ),
      findsOneWidget,
      reason: 'the seeded one in the screen\'s words',
    );
    await t.ensureVisible(find.byKey(const Key('presets-add')));
    await t.tap(find.byKey(const Key('presets-add')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('name-input')), '극장판');
    await t.tap(find.byKey(const Key('name-ok')));
    await t.pumpAndSettle();
    final id = store.presets().firstWhere((p) => p.name == '극장판').id;
    final line = find.byKey(Key('presets-line-$id'));
    await t.ensureVisible(line);
    await t.pumpAndSettle();
    await t.tap(line);
    await t.pumpAndSettle();
    for (final (i, name) in ['LO', '원화'].indexed) {
      final field = find.byKey(Key('item-presets-$id-$i-name'));
      await t.ensureVisible(field);
      await t.enterText(field, name);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
    }
    expect(store.presets().firstWhere((p) => p.id == id).stages, ['LO', '원화']);
    await t.ensureVisible(find.byKey(Key('presets-star-$id')));
    await t.tap(find.byKey(Key('presets-star-$id')));
    await t.pumpAndSettle();
    expect(store.defaultPresetId(), id);
    final w = store.createWork('새 작품');
    expect(store.stages(w).map((s) => s.name), ['LO', '원화']);
    expect(t.takeException(), isNull);
  });

  testWidgets('a kind with a default: ★ marks it, and it cannot be deleted', (
    t,
  ) async {
    var sets = <StageSet>[
      (id: 1, name: '기본', stages: ['LO', '원화'], isDefault: true),
      (id: 2, name: '극장판', stages: ['LO'], isDefault: false),
    ];
    final log = <String>[];
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => StageSets(
              id: 'presets',
              title: '작품의 공정 목록',
              sets: sets,
              writes: StageSetWrites(
                create: (n) => log.add('create $n'),
                rename: (id, n) => log.add('rename $id $n'),
                setStages: (id, s) => log.add('stages $id $s'),
                delete: (id) => log.add('delete $id'),
                makeDefault: (id) => setState(() {
                  log.add('default $id');
                  sets = [
                    for (final s in sets)
                      (
                        id: s.id,
                        name: s.name,
                        stages: s.stages,
                        isDefault: s.id == id,
                      ),
                  ];
                }),
              ),
            ),
          ),
        ),
      ),
    );
    IconButton star(int id) =>
        t.widget<IconButton>(find.byKey(Key('presets-star-$id')));
    IconButton bin(int id) => t.widget<IconButton>(
      find.descendant(
        of: find.byKey(Key('presets-line-$id')),
        matching: find.byKey(Key('preset-delete-$id')),
      ),
    );
    expect((star(1).isSelected, star(2).isSelected), (true, false));
    expect(bin(1).onPressed, isNull, reason: 'the default stays');
    expect(bin(2).onPressed, isNotNull);
    await t.tap(find.byKey(const Key('presets-star-2')));
    await t.pump();
    expect(log, ['default 2']);
    expect((star(1).isSelected, star(2).isSelected), (false, true));
    expect(bin(2).onPressed, isNull);
    expect(bin(1).onPressed, isNotNull);
  });

  testWidgets('roles put in order by dragging their lines', (t) async {
    t.view.physicalSize = const Size(1280, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = sampleCatalogue(now);
    final before = [for (final r in store.roles()) r.id];
    expect(before.length, greaterThan(2));
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AppShell(
          initialView: AppView.settings,
          reader: SyncCatalogueReader(store),
          store: store,
          clock: () => now,
        ),
      ),
    );
    await t.pumpAndSettle();
    final grip = find.byKey(Key('roles-grip-${before.first}'));
    await t.ensureVisible(grip);
    await t.pumpAndSettle();
    final from = t.getCenter(grip);
    final to = t.getCenter(find.byKey(Key('roles-grip-${before[2]}')));
    final g = await t.startGesture(from);
    await t.pump(const Duration(milliseconds: 50));
    for (var i = 1; i <= 8; i++) {
      await g.moveTo(from + (to - from) * (i / 8) + const Offset(0, 10));
      await t.pump(const Duration(milliseconds: 20));
    }
    await g.up();
    await t.pumpAndSettle();
    expect(
      [for (final r in store.roles()) r.id],
      [before[1], before[2], before[0], ...before.skip(3)],
    );
  });

  // The app's always-shown scrollbars need one list per controller: the
  // stage lists, kept built in the settings tab, must not take the
  // screen's primary one beside another tab's list (the dashboard's).
  testWidgets('with every tab built, no two lists share the primary '
      'scroll controller', (t) async {
    final store = sampleCatalogue(now, timer: true);
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        scrollBehavior: const AlwaysScrollbarBehavior(),
        home: AppShell(
          initialView: AppView.dashboard,
          reader: SyncCatalogueReader(store),
          store: store,
          clock: () => now,
        ),
      ),
    );
    await t.pump();
    await t.pump();
    await t.tap(find.byKey(const Key('view-tab-settings')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('view-tab-dashboard')));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
