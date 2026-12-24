import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/widgets.dart';
import 'package:anisched/src/controllers/registration.dart';
import 'package:flutter/gestures.dart';
import 'package:anisched/src/ui/fold.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

Future<CatalogueStore> pumpRegister(WidgetTester t, Size size) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final store = sampleCatalogue(now);
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      scrollBehavior: const AlwaysScrollbarBehavior(),
      home: AppShell(
        initialView: AppView.register,
        reader: SyncCatalogueReader(store),
        store: store,
        clock: () => now,
      ),
    ),
  );
  await t.pump();
  return store;
}

Future<void> tapIn(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await t.pump();
}

/// 「범위로 추가」 [first] to [last].
Future<void> addRange(WidgetTester t, int first, int last) async {
  await t.enterText(find.byKey(const Key('reg-first')), '$first');
  await t.enterText(find.byKey(const Key('reg-last')), '$last');
  await t.pump();
  await tapIn(t, find.byKey(const Key('cut-add-range')));
}

/// 「직접 추가」 one cut by [name].
Future<void> addOne(WidgetTester t, String name) async {
  await t.enterText(find.byKey(const Key('cut-add-name')), name);
  await t.pump();
  await tapIn(t, find.byKey(const Key('cut-add-one')));
}

/// The blocks in reading order, by cell id.
List<String> blocks(WidgetTester t) {
  final ids =
      find
          .byWidgetPredicate((w) {
            final k = w.key;
            return k is ValueKey<String> && k.value.startsWith('cell-');
          })
          .evaluate()
          .map((e) => (e.widget.key! as ValueKey<String>).value)
          .toList()
        ..sort((a, b) {
          final pa = t.getTopLeft(find.byKey(Key(a)));
          final pb = t.getTopLeft(find.byKey(Key(b)));
          return pa.dy != pb.dy
              ? pa.dy.compareTo(pb.dy)
              : pa.dx.compareTo(pb.dx);
        });
  return [for (final id in ids) id.substring('cell-'.length)];
}

void main() {
  setUp(() {
    Folds.newCuts.value = true;
    Folds.registerStages.value = false;
  });

  // Phones: language_test lays every tab out there.
  for (final size in const [Size(1440, 900)]) {
    testWidgets('register lays out at $size', (t) async {
      await pumpRegister(t, size);
      expect(t.takeException(), isNull);
      expect(find.byKey(const Key('role-원화')), findsOneWidget);
      // Four cards; the list empty until the tools fill it.
      for (final k in ['work', 'roles', 'dates', 'cuts']) {
        expect(find.byKey(Key('reg-sec-$k')), findsOneWidget);
      }
      expect(blocks(t), isEmpty);
      // No A/B, no 「+」 block: the tools above the list add.
      expect(find.byKey(const Key('cut-split')), findsNothing);
      expect(find.byKey(const Key('cell-add')), findsNothing);
      expect(find.text('A/B'), findsNothing);
    });
  }

  testWidgets('roles add up: two on, their stages together; one off', (
    t,
  ) async {
    await pumpRegister(t, const Size(1440, 900));
    bool checked(String stage) => t
        .widget<Checkbox>(
          find.descendant(
            of: find.byKey(Key('stage-$stage')),
            matching: find.byType(Checkbox),
          ),
        )
        .value!;
    await tapIn(t, find.byKey(const Key('fold-stages')));
    // The first role (원화) is on at first.
    expect(checked('원화'), isTrue);
    expect(checked('LO/작감'), isFalse);
    await tapIn(t, find.byKey(const Key('role-작감')));
    // Both roles: the union of their stages.
    expect(checked('원화'), isTrue);
    expect(checked('LO/작감'), isTrue);
    bool on(String role) =>
        t.widget<ToolbarButton>(find.byKey(Key('role-$role'))).selected;
    expect(on('원화') && on('작감'), isTrue);
    // 작감 off again: its own stages go, 원화's stay.
    await tapIn(t, find.byKey(const Key('role-작감')));
    expect(checked('LO/작감'), isFalse);
    expect(checked('원화'), isTrue);
    // A stage box toggles alone.
    await tapIn(t, find.byKey(const Key('stage-LO/작감')));
    expect(checked('LO/작감'), isTrue);
    expect(on('작감'), isFalse, reason: 'its other stages are not on');
  });

  testWidgets('the roles sit on one sliding row', (t) async {
    await pumpRegister(t, const Size(390, 844));
    final roles = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('role-'),
    );
    expect(roles.evaluate().length, greaterThan(3));
    final tops = {
      for (final e in roles.evaluate())
        t.getTopLeft(find.byWidget(e.widget)).dy,
    };
    expect(tops, hasLength(1));
    expect(
      find.ancestor(
        of: roles.first,
        matching: find.byKey(const Key('roles-row')),
      ),
      findsOneWidget,
    );
    // No scrollbar under it, though the app's lists show theirs.
    expect(
      find.descendant(
        of: find.byKey(const Key('roles-row')),
        matching: find.byWidgetPredicate((w) => w is RawScrollbar),
      ),
      findsNothing,
    );
    expect(find.byWidgetPredicate((w) => w is RawScrollbar), findsWidgets);
  });

  testWidgets('pick a work, make an episode, fill the list, register', (
    t,
  ) async {
    final store = await pumpRegister(t, const Size(1440, 900));
    await t.tap(find.byKey(const Key('pick-work')));
    await t.pumpAndSettle();
    await t.tap(find.text('별빛 정류장').last);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pick-episode')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('pick-search')), '#99');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pick-create')));
    await t.pumpAndSettle();

    // First cut to last: 7~12 is six blocks.
    await addRange(t, 7, 12);
    expect(blocks(t), ['C007', 'C008', 'C009', 'C010', 'C011', 'C012']);
    expect(find.text('6 cut'), findsOneWidget);
    // Again over it: nothing twice.
    await addRange(t, 10, 13);
    expect(blocks(t).length, 7);

    // Drag across three, delete them.
    final g = await t.startGesture(
      t.getCenter(find.byKey(const Key('cell-C008'))),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveTo(t.getCenter(find.byKey(const Key('cell-C009'))));
    await g.moveTo(t.getCenter(find.byKey(const Key('cell-C010'))));
    await g.up();
    await t.pump();
    await tapIn(t, find.byKey(const Key('cut-delete')));
    expect(blocks(t), ['C007', 'C011', 'C012', 'C013']);

    // One by name: to the end.
    await addOne(t, 'BANK1');
    expect(blocks(t).last, 'BANK1');
    expect(find.text('5 cut'), findsOneWidget);

    // Shared: one block, still two cuts.
    await tapIn(t, find.byKey(const Key('cell-C011')));
    await tapIn(t, find.byKey(const Key('cell-C012')));
    await tapIn(t, find.byKey(const Key('cut-share')));
    expect(blocks(t), ['C007', 'C011', 'C013', 'BANK1']);
    expect(
      find.descendant(
        of: find.byKey(const Key('cell-C011')),
        matching: find.text('C011/C012'),
      ),
      findsOneWidget,
    );
    expect(find.text('5 cut'), findsOneWidget, reason: 'shared stays two');

    await tapIn(t, find.byKey(const Key('register')));
    await t.pump();
    final work = store.works().firstWhere((w) => w.title == '별빛 정류장');
    // Typed 「#99」: stored in the document's episode style.
    final ep = store.episodes(work.id).firstWhere((e) => e.number == '#99');
    final numbers = store.cuts(ep.id).map((c) => c.number).toSet();
    expect(numbers.length, 5);
    expect(numbers, contains('BANK1'));
  });

  test(
    'a range adds its blocks once, either way round; delete takes pairs',
    () {
      final d = CutDraft(count: 0);
      expect(d.addRange(12, 7), 6);
      expect(d.cells, ['C007', 'C008', 'C009', 'C010', 'C011', 'C012']);
      expect(d.addRange(11, 13), 1, reason: 'only C013 is new');
      d
        ..toggleShared(['C007', 'C008'])
        ..delete(['C008']);
      expect(d.partner('C007'), isNull, reason: 'its pair went with it');
      expect(d.cells.contains('C008'), isFalse);
      expect(d.total, 6);
    },
  );

  test('a renamed cell moves to its new number', () {
    final draft = CutDraft(count: 3)..rename('C001', 'C010');
    expect(draft.cells, ['C002', 'C003', 'C001']);
    expect(draft.shown('C001'), 'C010');
  });

  testWidgets('added cuts take their place at once: 7 · 12 · 12A · BANK', (
    t,
  ) async {
    await pumpRegister(t, const Size(1440, 900));
    await addRange(t, 1, 1);
    for (final name in ['12', '7', 'BANK', '12A']) {
      await addOne(t, name);
    }
    expect(blocks(t), ['C001', '7', '12', '12A', 'BANK']);
  });

  // LO and 原画 rarely share dates: each checked stage has its own row,
  // the stage above's dates copied down until set.
  testWidgets('each stage gets its own deadline row; set apart, kept apart', (
    t,
  ) async {
    final store = await pumpRegister(t, const Size(1440, 900));
    await t.tap(find.byKey(const Key('role-작감')));
    await t.pump();
    final rows = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('reg-stage-dates-'),
    );
    expect(rows.evaluate().length, greaterThanOrEqualTo(2));
    String stageOf(int i) => (t.widget(rows.at(i)).key! as ValueKey<String>)
        .value
        .substring('reg-stage-dates-'.length);
    final first = stageOf(0);
    final second = stageOf(1);
    Future<void> pickDue(String stage, String day) async {
      await t.tap(find.byKey(Key('reg-due-$stage')));
      await t.pumpAndSettle();
      await t.tap(find.text(day).last);
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
    }

    await pickDue(first, '10');
    // Copied down to the second stage, faint.
    Text dueText(String stage) => t.widget<Text>(
      find.descendant(
        of: find.byKey(Key('reg-due-$stage')),
        matching: find.byType(Text),
      ),
    );
    expect(dueText(second).data, dueText(first).data);
    await pickDue(second, '20');
    expect(dueText(second).data, isNot(dueText(first).data));

    await t.tap(find.byKey(const Key('pick-work')));
    await t.pumpAndSettle();
    await t.tap(find.text('별빛 정류장').last);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pick-episode')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('pick-search')), '#98');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pick-create')));
    await t.pumpAndSettle();
    await addRange(t, 1, 2);
    await tapIn(t, find.byKey(const Key('register')));
    await t.pump();
    final work = store.works().firstWhere((w) => w.title == '별빛 정류장');
    final ep = store.episodes(work.id).firstWhere((e) => e.number == '#98');
    final cards = store.partGroups().where((g) => g.episodeId == ep.id);
    DateTime dueOf(String stage) =>
        cards.firstWhere((g) => g.stageName == stage).dueAt!.toLocal();
    expect(dueOf(first).day, 10);
    expect(dueOf(second).day, 20);
  });

  /// The work picker's shown value: the picked work, or none.
  bool workPicked(WidgetTester t, String title) => find
      .descendant(
        of: find.byKey(const Key('pick-work')),
        matching: find.text(title),
      )
      .evaluate()
      .isNotEmpty;

  Future<void> pickWork(WidgetTester t) async {
    await t.tap(find.byKey(const Key('pick-work')));
    await t.pumpAndSettle();
    await t.tap(find.text('별빛 정류장').last);
    await t.pumpAndSettle();
  }

  testWidgets('a phone upright: the work card two a row', (t) async {
    await pumpRegister(t, const Size(390, 844));
    double top(String k) => t.getTopLeft(find.byKey(Key(k))).dy;
    // 회사 | 작품 on one row, 화 | 파트 on the next.
    expect(top('pick-client'), top('pick-work'));
    expect(top('pick-episode'), top('pick-part'));
    expect(top('pick-episode'), greaterThan(top('pick-work')));
    expect(
      t.getTopLeft(find.byKey(const Key('pick-work'))).dx,
      greaterThan(t.getTopRight(find.byKey(const Key('pick-client'))).dx),
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('the foot: reset on the left, register on the right', (t) async {
    await pumpRegister(t, const Size(390, 844));
    final reset = t.getRect(find.byKey(const Key('register-reset')));
    final add = t.getRect(find.byKey(const Key('register')));
    final tabs = t.getRect(find.byKey(const Key('view-switch')));
    expect(reset.left, lessThan(60));
    expect(add.right, greaterThan(390 - 60));
    expect((reset.center.dy - add.center.dy).abs(), lessThan(2));
    expect(add.bottom, lessThanOrEqualTo(tabs.top), reason: 'above the tabs');
    // Nothing to register yet: greyed.
    expect(
      t.widget<FilledButton>(find.byKey(const Key('register'))).onPressed,
      isNull,
    );
  });

  testWidgets('the add tools: two pills from the left, each 「추가」', (t) async {
    await pumpRegister(t, const Size(390, 844));
    final range = find.byKey(const Key('cut-range-pill'));
    await t.ensureVisible(range);
    await t.pump();
    final card = t.getRect(find.byKey(const Key('reg-sec-cuts')));
    expect(t.getRect(range).left, card.left + 12, reason: 'no gap on the left');
    for (final k in ['cut-add-range', 'cut-add-one']) {
      expect(
        find.descendant(of: find.byKey(Key(k)), matching: find.text('추가')),
        findsOneWidget,
      );
    }
    expect(
      find.descendant(of: range, matching: find.byIcon(Icons.linear_scale)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('cut-name-pill')),
        matching: find.byIcon(Icons.edit_outlined),
      ),
      findsOneWidget,
    );
  });

  testWidgets('an add empties its fields; the button lets the keyboard go, '
      'Enter keeps typing', (t) async {
    await pumpRegister(t, const Size(1440, 900));
    String text(String k) =>
        t.widget<TextField>(find.byKey(Key(k))).controller!.text;
    FocusNode node(String k) =>
        t.widget<TextField>(find.byKey(Key(k))).focusNode!;
    // The button: fields empty, no focus (a phone's keyboard closes).
    await addRange(t, 3, 5);
    expect(text('reg-first'), isEmpty);
    expect(text('reg-last'), isEmpty);
    expect(
      FocusManager.instance.primaryFocus?.context?.widget is EditableText,
      isFalse,
    );
    expect(node('reg-first').hasFocus, isFalse);
    // Enter: added, and the first field keeps the focus for the next.
    await t.enterText(find.byKey(const Key('reg-first')), '9');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(blocks(t), contains('C009'));
    expect(node('reg-first').hasFocus, isTrue);
    await t.enterText(find.byKey(const Key('cut-add-name')), 'BANK');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(text('cut-add-name'), isEmpty);
    expect(node('cut-add-name').hasFocus, isTrue);
    expect(blocks(t).last, 'BANK');
  });

  testWidgets('the block tools: by the fold, right end; faint with none '
      'picked', (t) async {
    await pumpRegister(t, const Size(1440, 900));
    await addRange(t, 1, 3);
    const tools = ['cut-share', 'cut-rename', 'cut-delete', 'cut-clear'];
    bool on(String k) => t.widget<ToolbarButton>(find.byKey(Key(k))).enabled;
    for (final k in tools) {
      expect(on(k), isFalse, reason: '$k with nothing picked');
    }
    // On the fold's row, ending at the card's right padding.
    final fold = t.getRect(find.byKey(const Key('fold-new-cuts')));
    final card = t.getRect(find.byKey(const Key('reg-sec-cuts')));
    final clear = t.getRect(find.byKey(const Key('cut-clear')));
    expect((clear.center.dy - fold.center.dy).abs(), lessThan(4));
    expect(clear.right, closeTo(card.right - 12, 1));
    await tapIn(t, find.byKey(const Key('cell-C001')));
    expect(on('cut-rename'), isTrue);
    expect(on('cut-delete'), isTrue);
    expect(on('cut-share'), isFalse, reason: 'two to pair');
  });

  testWidgets('reset empties the form; its undo puts it back', (t) async {
    await pumpRegister(t, const Size(1440, 900));
    await pickWork(t);
    await addRange(t, 1, 12);
    expect(workPicked(t, '별빛 정류장'), isTrue);
    await t.tap(find.byKey(const Key('register-reset')));
    await t.pump();
    expect(workPicked(t, '별빛 정류장'), isFalse);
    expect(blocks(t), isEmpty, reason: 'the list as at first');
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.byKey(const Key('reset-undo')));
    await t.pump();
    await t.pump();
    expect(workPicked(t, '별빛 정류장'), isTrue);
    expect(blocks(t).length, 12);
  });

  testWidgets('a register starts the form over, with a note', (t) async {
    await pumpRegister(t, const Size(1440, 900));
    await pickWork(t);
    await t.tap(find.byKey(const Key('pick-episode')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('pick-search')), '#97');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pick-create')));
    await t.pumpAndSettle();
    await addRange(t, 1, 3);
    await tapIn(t, find.byKey(const Key('register')));
    await t.pump();
    expect(find.byKey(const Key('registered-snack')), findsOneWidget);
    expect(find.textContaining('3 cut'), findsWidgets);
    expect(workPicked(t, '별빛 정류장'), isFalse);
    expect(blocks(t), isEmpty);
  });

  // Found by the walk: a deadline picked before the start threw, and the
  // button did nothing.
  testWidgets('a deadline before the start brings the start with it', (
    t,
  ) async {
    final store = await pumpRegister(t, const Size(1440, 900));
    await pickWork(t);
    await t.tap(find.byKey(const Key('pick-episode')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('pick-search')), '#97');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pick-create')));
    await t.pumpAndSettle();
    await addRange(t, 1, 2);
    final due = find.byWidgetPredicate((w) => '${w.key}'.contains("'reg-due-"));
    await tapIn(t, due.first);
    await t.tap(find.text('10').last);
    await t.pump();
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    await tapIn(t, find.byKey(const Key('register')));
    expect(t.takeException(), isNull);
    final made = store
        .partGroups(includeDone: true)
        .firstWhere((g) => g.episodeNumber.contains('97'));
    expect(made.dueAt!.toLocal().day, 10);
    expect(made.kickoffAt!.toLocal().day, 10);
  });

  testWidgets('a cell\'s name is edited as its value, the C outside', (
    t,
  ) async {
    await pumpRegister(t, const Size(1440, 900));
    await addRange(t, 12, 12);
    await t.tap(find.byKey(const Key('cell-C012')));
    await t.pump();
    await t.tap(find.byKey(const Key('cut-rename')));
    await t.pumpAndSettle();
    final field = t.widget<TextField>(find.byKey(const Key('name-input')));
    expect(field.controller!.text, '12', reason: 'no C in the field');
    expect(field.decoration!.prefixText, 'C');
    await t.enterText(find.byKey(const Key('name-input')), '12A');
    await t.tap(find.byKey(const Key('name-ok')));
    await t.pumpAndSettle();
    expect(find.text('C012A'), findsOneWidget);
  });

  // 유저 2026-11-29: cuts registered for 作監 take 原画 too — the same
  // cut, another stage. Only a cut with every picked stage is red.
  testWidgets('an existing cut takes the stages it lacks; only one with '
      'them all is red, skipped and counted after', (t) async {
    final store = await pumpRegister(t, const Size(1440, 900));
    Future<void> episode({bool create = false}) async {
      await pickWork(t);
      await t.tap(find.byKey(const Key('pick-episode')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('pick-search')), '#96');
      await t.pumpAndSettle();
      await t.tap(
        create ? find.byKey(const Key('pick-create')) : find.text('#96').last,
      );
      await t.pumpAndSettle();
    }

    Color? edge(String cell) => t
        .widget<CutBlock>(
          find.descendant(
            of: find.byKey(Key('cell-$cell')),
            matching: find.byType(CutBlock),
          ),
        )
        .edge;
    final red = Theme.of(t.element(find.byType(Scaffold).first))
        .colorScheme
        .error;

    // 作監 (its stages only) for C001~C003.
    await episode(create: true);
    await tapIn(t, find.byKey(const Key('role-원화')));
    await tapIn(t, find.byKey(const Key('role-작감')));
    await addRange(t, 1, 3);
    await tapIn(t, find.byKey(const Key('register')));
    await t.pumpAndSettle();

    // 原画 for C001~C004: three reused, one new; nothing red.
    await episode();
    await addRange(t, 1, 4);
    for (final c in ['C001', 'C002', 'C003']) {
      expect(edge(c), isNotNull, reason: '$c: faintly ringed');
      expect(edge(c), isNot(red), reason: c);
    }
    expect(edge('C004'), isNull, reason: 'new');
    expect(find.byTooltip('기존 컷에 LO · 원화 추가'), findsNWidgets(3));
    final button = find.byKey(const Key('register'));
    expect(t.widget<FilledButton>(button).onPressed, isNotNull);
    await tapIn(t, button);
    await t.pump();
    expect(find.textContaining('건너뜀'), findsNothing);
    await t.pumpAndSettle();
    final work = store.works().firstWhere((w) => w.title == '별빛 정류장');
    final ep = store.episodes(work.id).firstWhere((e) => e.number == '#96');
    final cuts = store.cuts(ep.id);
    expect(cuts.map((c) => c.number), hasLength(4), reason: 'no copies');
    final c1 = cuts.firstWhere((c) => c.number == 'C001').id;
    expect(store.cutStageNames([c1])[c1], containsAll(['원화', '원화/작감']));

    // 原画 again on C001~C002, with C005: those two red; registering
    // skips them, adds C005 alone, and says so after.
    await episode();
    await addRange(t, 1, 2);
    await addOne(t, '5');
    expect(edge('C001'), red);
    expect(edge('C002'), red);
    expect(edge(blocks(t).last), isNull, reason: 'C005: new');
    await tapIn(t, button);
    // The note before goes, this one comes.
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('1 cut'), findsWidgets);
    expect(find.textContaining('2개 건너뜀'), findsOneWidget);
    expect(
      store.cuts(ep.id).map((c) => c.number),
      containsAll(['C001', 'C002', 'C003', 'C004', 'C005']),
    );
    expect(store.cuts(ep.id), hasLength(5));
    expect(find.byKey(const Key('registered-snack')), findsOneWidget);
  });
}
