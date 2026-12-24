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
