import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/device_settings.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/undo.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:flutter/material.dart' hide UndoHistory;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

Future<(CatalogueStore, UndoHistory)> pumpShell(
  WidgetTester t,
  AppView view, {
  bool apple = false,
}) async {
  t.view.physicalSize = const Size(1440, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  chartView.value = const ChartView();
  shortcutKeys.value = defaultShortcuts(apple: apple);
  addTearDown(() => shortcutKeys.value = defaultShortcuts(apple: false));
  final store = sampleCatalogue(now);
  final history = UndoHistory.attach(store.db);
  addTearDown(history.detach);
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
  return (store, history);
}

Future<void> press(WidgetTester t, List<LogicalKeyboardKey> held) async {
  for (final k in held) {
    await t.sendKeyDownEvent(k);
  }
  for (final k in held.reversed) {
    await t.sendKeyUpEvent(k);
  }
  await t.pumpAndSettle();
}

const ctrl = LogicalKeyboardKey.controlLeft;
const shift = LogicalKeyboardKey.shiftLeft;
const z = LogicalKeyboardKey.keyZ;

/// One write to take back, made outside the views.
void write(CatalogueStore store) {
  final g = store.partGroups().first;
  store.setWorkColor(g.workId, 0xFF123456);
}

Finder startsWith(String prefix) => find.byWidgetPredicate(
  (w) =>
      w.key is ValueKey<String> &&
      (w.key! as ValueKey<String>).value.startsWith(prefix),
);

void main() {
  // 유저 2026-12-01: after a bar was dragged Ctrl+Z did nothing (the ↶
  // button did). The keys are heard wherever the focus is.
  for (final view in [AppView.timeline, AppView.work]) {
    testWidgets('${view.name}: Ctrl+Z and redo right after a bar is dragged', (
      t,
    ) async {
      final (_, history) = await pumpShell(t, view);
      expect(history.canUndo, isFalse);
      final ends = find.byKey(const Key('bar-end'));
      expect(ends, findsWidgets);
      await t.drag(ends.first, const Offset(34 * 2, 0));
      await t.pumpAndSettle();
      expect(history.canUndo, isTrue, reason: 'the drag wrote');

      await press(t, [ctrl, z]);
      expect(history.canUndo, isFalse, reason: 'taken back');
      expect(history.canRedo, isTrue);
      await press(t, [ctrl, shift, z]);
      expect(history.canUndo, isTrue, reason: 'done again');
      await press(t, [ctrl, z]);
      await press(t, [ctrl, LogicalKeyboardKey.keyY]);
      expect(history.canUndo, isTrue, reason: 'Ctrl+Y redoes too');
    });
  }

  for (final (view, grip) in [
    (AppView.list, 'grip-'),
    (AppView.timeline, 'tl-grip-'),
  ]) {
    testWidgets('${view.name}: Ctrl+Z right after a row is dropped', (t) async {
      final (_, history) = await pumpShell(t, view);
      final g = await t.startGesture(t.getCenter(startsWith(grip).first));
      await t.pump(const Duration(milliseconds: 50));
      for (var i = 0; i < 6; i++) {
        await g.moveBy(const Offset(0, 20));
        await t.pump(const Duration(milliseconds: 20));
      }
      await g.up();
      await t.pumpAndSettle();
      expect(history.canUndo, isTrue, reason: 'the drop wrote');
      await press(t, [ctrl, z]);
      expect(history.canUndo, isFalse);
    });
  }

  testWidgets('Ctrl+Z after a tab is changed, on every tab', (t) async {
    final (store, history) = await pumpShell(t, AppView.list);
    for (final view in AppView.values) {
      await t.tap(find.byKey(Key('view-tab-${view.name}')));
      await t.pumpAndSettle();
      write(store);
      expect(history.canUndo, isTrue);
      await press(t, [ctrl, z]);
      expect(history.canUndo, isFalse, reason: view.name);
    }
  });

  testWidgets('a line being picked, or opened: the keys still work', (t) async {
    final (store, history) = await pumpShell(t, AppView.list);
    final line = startsWith('line-').first;
    await t.tap(line);
    await t.pumpAndSettle();
    write(store);
    await press(t, [ctrl, z]);
    expect(history.canUndo, isFalse, reason: 'details open');

    await t.longPress(line);
    await t.pumpAndSettle();
    write(store);
    await press(t, [ctrl, z]);
    expect(history.canUndo, isFalse, reason: 'while picking');
  });

  testWidgets('a dialog or a menu over the screen: the keys wait, and work '
      'again once it is gone', (t) async {
    final (store, history) = await pumpShell(t, AppView.timeline);
    final context = t.element(find.byType(Scaffold).first);
    write(store);

    showDialog<void>(
      context: context,
      builder: (_) => const AlertDialog(content: Text('over')),
    ).ignore();
    await t.pumpAndSettle();
    await press(t, [ctrl, z]);
    expect(history.canUndo, isTrue, reason: 'the dialog is in front');
    Navigator.of(context).pop();
    await t.pumpAndSettle();
    await press(t, [ctrl, z]);
    expect(history.canUndo, isFalse, reason: 'after the dialog');

    write(store);
    showMenu<void>(
      context: context,
      position: RelativeRect.fill,
      items: const [PopupMenuItem(child: Text('item'))],
    ).ignore();
    await t.pumpAndSettle();
    await press(t, [ctrl, z]);
    expect(history.canUndo, isTrue, reason: 'the menu is in front');
    await t.tapAt(const Offset(1400, 880));
    await t.pumpAndSettle();
    expect(find.text('item'), findsNothing);
    await press(t, [ctrl, z]);
    expect(history.canUndo, isFalse, reason: 'after the menu');
  });

  testWidgets('a colour menu closed by picking: the keys work after', (
    t,
  ) async {
    final (store, history) = await pumpShell(t, AppView.register);
    await t.tap(find.byKey(const Key('pick-work')));
    await t.pumpAndSettle();
    final work = store.works().first;
    await t.tap(find.byKey(Key('preset-color-${work.id}')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('color-preset-3')));
    await t.pumpAndSettle();
    expect(history.canUndo, isTrue, reason: 'the colour was written');
    // The list of works is still over the screen: closed first.
    await press(t, [ctrl, z]);
    expect(history.canUndo, isTrue, reason: 'the list is in front');
    await t.tapAt(const Offset(1430, 890));
    await t.pumpAndSettle();
    expect(find.byKey(Key('preset-color-${work.id}')), findsNothing);
    await press(t, [ctrl, z]);
    expect(history.canUndo, isFalse);
  });

  testWidgets('typing: Ctrl+Z is the field\'s; once the field is left it is '
      'the app\'s again', (t) async {
    final (store, history) = await pumpShell(t, AppView.register);
    write(store);
    await t.tap(find.byKey(const Key('reg-last')));
    await t.pumpAndSettle();
    await press(t, [ctrl, z]);
    expect(history.canUndo, isTrue, reason: 'the field keeps it');
    FocusManager.instance.primaryFocus!.unfocus();
    await t.pumpAndSettle();
    await press(t, [ctrl, z]);
    expect(history.canUndo, isFalse);
  });

  testWidgets('no focus anywhere: the keys still work', (t) async {
    final (store, history) = await pumpShell(t, AppView.work);
    FocusManager.instance.primaryFocus?.unfocus(
      disposition: UnfocusDisposition.scope,
    );
    FocusManager.instance.rootScope.unfocus();
    await t.pumpAndSettle();
    write(store);
    await press(t, [ctrl, z]);
    expect(history.canUndo, isFalse);
  });

  testWidgets('an input method or a non-Latin layout: the key is known by '
      'where it sits', (t) async {
    await t.sendKeyDownEvent(ctrl);
    bool hit(LogicalKeyboardKey typed, PhysicalKeyboardKey at) => keysHit(
      'Ctrl+Z',
      KeyDownEvent(
        logicalKey: typed,
        physicalKey: at,
        timeStamp: Duration.zero,
      ),
      HardwareKeyboard.instance,
    );
    // Korean two-set: the Z key types ㅋ; Japanese kana: つ; Russian: я;
    // Windows while composing: "Process".
    for (final typed in [
      const LogicalKeyboardKey(0x314B),
      const LogicalKeyboardKey(0x3064),
      const LogicalKeyboardKey(0x044F),
      LogicalKeyboardKey.process,
    ]) {
      expect(hit(typed, PhysicalKeyboardKey.keyZ), isTrue, reason: '$typed');
      expect(hit(typed, PhysicalKeyboardKey.keyX), isFalse, reason: '$typed');
    }
    // A Latin layout that moves letters (AZERTY: the Z key types W) goes
    // by the letter.
    expect(hit(LogicalKeyboardKey.keyW, PhysicalKeyboardKey.keyZ), isFalse);
    expect(hit(z, PhysicalKeyboardKey.keyW), isTrue);
    // Not with other modifiers held.
    await t.sendKeyDownEvent(shift);
    expect(hit(z, PhysicalKeyboardKey.keyZ), isFalse);
    await t.sendKeyUpEvent(shift);
    await t.sendKeyUpEvent(ctrl);
    expect(hit(z, PhysicalKeyboardKey.keyZ), isFalse);
  });

  testWidgets('Apple keys: Cmd, not Ctrl', (t) async {
    final (store, history) = await pumpShell(t, AppView.work, apple: true);
    const cmd = LogicalKeyboardKey.metaLeft;
    write(store);
    await press(t, [ctrl, z]);
    expect(history.canUndo, isTrue, reason: 'Ctrl+Z is nothing here');
    await press(t, [cmd, z]);
    expect(history.canUndo, isFalse);
    await press(t, [cmd, shift, z]);
    expect(history.canUndo, isTrue, reason: 'Cmd+Shift+Z redoes');
  });

  testWidgets('choosing a key in settings does not run what it was', (t) async {
    final (store, history) = await pumpShell(t, AppView.settings);
    write(store);
    await t.ensureVisible(find.byKey(const Key('keys-redo')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('keys-redo')));
    await t.pump();
    await press(t, [ctrl, z]);
    expect(shortcutKeys.value[ShortcutAction.redo], ['Ctrl+Z']);
    expect(history.canUndo, isTrue, reason: 'kept as a key, not run');
  });
}
