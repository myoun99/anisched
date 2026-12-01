import 'package:anisched/src/ui/name_lines.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The one editor of a list of names: typed in place, dropped, added on
/// the empty line, dragged into a new order.
void main() {
  Future<List<String>> pump(
    WidgetTester t, {
    bool move = false,
    bool leave = false,
    String Function(String)? shown,
  }) async {
    final names = ['LO', '원화', '작감'];
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => NameLines(
              id: 'x',
              count: names.length,
              nameAt: (i) => names[i],
              nameShown: shown,
              renameOnLeave: leave,
              onRename: (i, v) => names[i] = v,
              onAdd: (v) => setState(() => names.add(v)),
              onRemove: (i) => setState(() => names.removeAt(i)),
              onMove: move
                  ? (from, to) =>
                        setState(() => names.insert(to, names.removeAt(from)))
                  : null,
            ),
          ),
        ),
      ),
    );
    return names;
  }

  String text(WidgetTester t, String key) =>
      t.widget<TextField>(find.byKey(Key(key))).controller!.text;

  testWidgets('rename in place, drop, add on the empty line', (t) async {
    final names = await pump(t);
    await t.enterText(find.byKey(const Key('item-x-1-name')), '원화 수정');
    expect(names, ['LO', '원화 수정', '작감']);
    await t.tap(find.byKey(const Key('item-x-0-drop')));
    await t.pump();
    expect(names, ['원화 수정', '작감']);
    expect(text(t, 'item-x-0-name'), '원화 수정', reason: 'fields follow');
    // The empty line: its first letter makes it a line, and the typing
    // goes on in the same field (never a line a letter).
    final blank = t.widget<TextField>(find.byKey(const Key('item-x-2-name')));
    expect(find.byKey(const Key('item-x-new')), findsOneWidget);
    await t.enterText(find.byKey(const Key('item-x-2-name')), '배');
    await t.pump();
    expect(names, ['원화 수정', '작감', '배']);
    await t.enterText(find.byKey(const Key('item-x-2-name')), '배경');
    await t.pump();
    expect(names, ['원화 수정', '작감', '배경']);
    final line = t.widget<TextField>(find.byKey(const Key('item-x-2-name')));
    expect(line.controller, same(blank.controller), reason: 'the same field');
    expect(line.focusNode, same(blank.focusNode));
    expect(line.focusNode!.hasFocus, isTrue, reason: 'still typing in it');
    expect(text(t, 'item-x-3-name'), '', reason: 'an empty line below');
    // Numbers, not grips, without a move.
    expect(find.byKey(const Key('item-x-0-grip')), findsNothing);
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('dragged by the grip into a new order', (t) async {
    final names = await pump(t, move: true);
    final from = t.getCenter(find.byKey(const Key('item-x-0-grip')));
    final to = t.getCenter(find.byKey(const Key('item-x-2-grip')));
    final g = await t.startGesture(from);
    await t.pump(const Duration(milliseconds: 50));
    for (var i = 1; i <= 6; i++) {
      await g.moveTo(from + (to - from) * (i / 6) + const Offset(0, 8));
      await t.pump(const Duration(milliseconds: 20));
    }
    await g.up();
    await t.pumpAndSettle();
    expect(names, ['원화', '작감', 'LO']);
    expect(text(t, 'item-x-2-name'), 'LO');
  });

  testWidgets('a stored name reads in the screen\'s words until typed over', (
    t,
  ) async {
    final names = await pump(t, shown: (n) => n == '원화' ? 'KEY' : n);
    expect(text(t, 'item-x-1-name'), 'KEY');
    expect(names[1], '원화', reason: 'only its reading');
    await t.enterText(find.byKey(const Key('item-x-1-name')), 'KEY2');
    await t.pump();
    expect(names[1], 'KEY2');
    expect(text(t, 'item-x-1-name'), 'KEY2');
  });

  testWidgets('where each change is a write: only as the field is left or '
      'Enter is pressed', (t) async {
    final names = await pump(t, leave: true, move: true);
    await t.enterText(find.byKey(const Key('item-x-0-name')), 'LO 수정');
    await t.pump();
    expect(names[0], 'LO', reason: 'not while typing');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(names[0], 'LO 수정');
    // Emptied and left: its name is back.
    await t.enterText(find.byKey(const Key('item-x-1-name')), '');
    FocusManager.instance.primaryFocus!.unfocus();
    await t.pump();
    expect(names[1], '원화');
    expect(text(t, 'item-x-1-name'), '원화');
    // The empty line: named on Enter, and the next empty line is typed in.
    await t.enterText(find.byKey(const Key('item-x-3-name')), '배경');
    await t.pump();
    expect(names.length, 3);
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(names, ['LO 수정', '원화', '작감', '배경']);
    expect(text(t, 'item-x-3-name'), '배경');
    final next = t.widget<TextField>(find.byKey(const Key('item-x-4-name')));
    expect(next.focusNode!.hasFocus, isTrue);
    // Left with a name typed: a line too.
    await t.enterText(find.byKey(const Key('item-x-4-name')), '색');
    FocusManager.instance.primaryFocus!.unfocus();
    await t.pump();
    expect(names.last, '색');
  });
}
