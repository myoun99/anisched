import 'package:anisched/src/ui/fit_text.dart';
import 'package:anisched/src/ui/hold_drag.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ctrl + a press: one more picked.
Future<void> pickRow(WidgetTester t, Finder row) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.tap(row);
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await t.pump();
}

/// A finger holds [what] until it comes along.
Future<TestGesture> hold(WidgetTester t, Offset at) async {
  final g = await t.startGesture(at);
  await t.pump(dragHold + const Duration(milliseconds: 30));
  return g;
}

/// Held, carried [by] in a few steps, let go.
Future<void> carry(WidgetTester t, Finder what, Offset by) async {
  final g = await hold(t, t.getCenter(what));
  for (var i = 0; i < 6; i++) {
    await g.moveBy(by / 6);
    await t.pump(const Duration(milliseconds: 20));
  }
  await g.up();
}

/// Rests a mouse on [bar]: its ends' circles are out, nothing else moves.
Future<void> showEnds(WidgetTester t, Finder bar) async {
  final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  addTearDown(mouse.removePointer);
  final face = find.descendant(
    of: bar,
    matching: find.byKey(const Key('bar-face')),
  );
  await mouse.moveTo(t.getCenter(face.first));
  await t.pump();
}

/// Picks cuts on the open card as a user does: the menu's 「여러 개
/// 고르기」, then their chips.
Future<void> pickCuts(WidgetTester t, Iterable<int> tasks) async {
  if (find.byKey(const Key('picked-count')).evaluate().isEmpty) {
    await t.tap(find.byKey(const Key('file-menu')));
    await t.pump();
    await t.ensureVisible(find.byKey(const Key('menu-pick')));
    await t.tap(find.byKey(const Key('menu-pick')));
    await t.pump();
    await t.pump();
  }
  for (final id in tasks) {
    final chip = find.byKey(Key('cut-$id'));
    await t.ensureVisible(chip);
    await t.tap(chip);
    await t.pump();
  }
}

/// One of the picked tasks' tools: on the bar, else in its 「더 보기」.
Future<Finder> pickTool(WidgetTester t, String key) async {
  final tool = find.byKey(Key(key));
  if (tool.evaluate().isEmpty) {
    await t.tap(find.byKey(const Key('pick-more')));
    await t.pump();
    await t.ensureVisible(tool);
    await t.pump();
  }
  return tool;
}

/// Presses [pickTool].
Future<void> pickDo(WidgetTester t, String key) async {
  await t.tap(await pickTool(t, key));
  await t.pump();
  await t.pump();
}

/// How many the pick bar says are picked.
String pickedCount(WidgetTester t) =>
    t.widget<FitText>(find.byKey(const Key('picked-count'))).span.toPlainText();
