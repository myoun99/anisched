// The new frame's layout (docs/redesign 「확인」), on every shape of screen,
// in every language, in every state a screen can be in: the tabs never
// move (유저 2026-12-24: 「오늘 탭을 누르면 아래 탭이 밀려 사라졌음」), the timer
// is always there and pressable, nothing covers anything.
import 'package:anisched/src/controllers/timer_cut.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/device_settings.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:anisched/src/services/work_timer.dart';
import 'package:anisched/src/ui/app.dart' show largestLetters;
import 'package:anisched/src/ui/frame.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/text/strings.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:flutter/material.dart' hide UndoHistory;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_fonts.dart';
import 'support/fake_session.dart';
import 'support/layout_check.dart';
import 'support/sample_catalogue.dart';
import 'support/store_reads.dart';

final now = DateTime(2026, 11, 27, 14);

const _phone = EdgeInsets.only(top: 47, bottom: 34);
const _phoneLying = EdgeInsets.fromLTRB(47, 0, 47, 21);

/// Screens and their safe edges; [all]: in every language.
const _screens = <(Size, EdgeInsets, {bool all})>[
  (Size(320, 568), EdgeInsets.only(top: 20), all: true),
  (Size(390, 844), _phone, all: true),
  (Size(568, 320), EdgeInsets.zero, all: true),
  (Size(844, 390), _phoneLying, all: true),
  (Size(800, 1280), EdgeInsets.only(top: 24), all: true),
  (Size(1280, 800), EdgeInsets.only(top: 24), all: true),
  (Size(1920, 1080), EdgeInsets.zero, all: false),
];

void main() {
  setUpAll(loadAppFonts);

  // The tight screens and the tablets in every language; and with the
  // device's letters made large, the user's own.
  final cases = [
    for (final (size, safe, :all) in _screens)
      for (final lang in all ? Lang.values : [Lang.ko]) (size, safe, lang, 1.0),
    for (final (size, safe, all: _) in _screens.skip(1).take(4))
      (size, safe, Lang.ko, largestLetters),
  ];
  for (final (size, safe, lang, letters) in cases) {
    {
      testWidgets('${size.width.toInt()}×${size.height.toInt()} '
          '${lang.name}${letters == 1 ? '' : ', letters ×$letters'}: '
          'every screen, every state', (t) async {
        t.platformDispatcher.textScaleFactorTestValue = letters;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        t.view
          ..physicalSize = size
          ..devicePixelRatio = 1
          ..padding = FakeViewPadding(
            left: safe.left,
            top: safe.top,
            right: safe.right,
            bottom: safe.bottom,
          )
          ..viewPadding = t.view.padding;
        appLang.value = lang;
        addTearDown(() {
          t.view.reset();
          appLang.value = Lang.ko;
        });
        final store = sampleCatalogue(now, lang: lang.choice);
        final history = UndoHistory.attach(store.db);
        addTearDown(history.detach);
        final timer = WorkTimerStore(store.db, clock: () => now);
        store.setTimerTarget(store.taskRows().first.id);
        await t.pumpWidget(
          MaterialApp(
            locale: lang.locale,
            supportedLocales: [for (final l in Lang.values) l.locale],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: AppTheme.light(lang),
            home: AppShell(
              initialView: AppView.dashboard,
              reader: SyncCatalogueReader(store),
              store: store,
              timer: timer,
              session: FakeSession.named('11월 일정', recents: 3, dirty: true),
              clock: () => now,
            ),
          ),
        );
        await t.pump();
        await t.pump();

        void check(String state, {bool window = false}) {
          final e = t.takeException();
          final where = e is FlutterError
              ? '${e.toStringDeep()} ${e.diagnostics}'
              : '';
          expect(e, isNull, reason: '$state $where');
          expect(
            layoutTroubles(t, safe: safe, window: window),
            isEmpty,
            reason: state,
          );
        }

        Future<void> tap(String key) async {
          await t.tap(find.byKey(Key(key)));
          await t.pump();
        }

        for (final v in AppView.tabs) {
          await tap('view-tab-${v.name}');
          check(v.name);
          // The keyboard up: the screen gives way, the tabs do not.
          t.view.viewInsets = FakeViewPadding(bottom: size.height * 0.4);
          await t.pump();
          expect(t.takeException(), isNull, reason: '${v.name}, keyboard');
          expect(
            t.getRect(find.byKey(const Key('view-switch'))).bottom,
            size.height,
          );
          t.view.viewInsets = FakeViewPadding.zero;
          await t.pump();
        }
        // The timer running, its window, a cut done there; the menu.
        await tap('timer-toggle');
        check('timer running');
        await tap('timer-cut');
        check('timer window', window: true);
        await tap('timer-browse');
        expect(find.byKey(const Key('browser')), findsOneWidget);
        expect(t.takeException(), isNull, reason: 'find a cut');
        final finder = t.getRect(find.byKey(const Key('app-window')).last);
        expect(
          (Offset.zero & size).expandToInclude(finder),
          Offset.zero & size,
        );
        await t.tap(find.byKey(const Key('window-close')).last);
        await t.pump();
        await tap('timer-finish');
        await t.pump();
        check('timer window, done', window: true);
        await tap('timer-back');
        await tap('window-close');
        await tap('file-menu');
        check('menu', window: true);
        await tap('window-close');

        // The schedule's other shape, picking, and a card on each side.
        await tap('view-tab-timeline');
        await tap('view-button');
        check('view window', window: true);
        await tap('shape-list');
        check('view window, the list', window: true);
        for (final on in ['filter-done', 'filter-dropped', 'filter-archived']) {
          await t.ensureVisible(find.byKey(Key(on)));
          await tap(on);
        }
        await tap('window-close');
        check('list');
        await tap('file-menu');
        await t.ensureVisible(find.byKey(const Key('menu-pick')));
        await tap('menu-pick');
        check('picking, nothing picked');
        await t.tap(
          find.byWidgetPredicate((w) => '${w.key}'.contains("'line-")).first,
        );
        await t.pump();
        check('picking');
        await tap('pick-more');
        check('picking, the rest', window: true);
        await tap('window-close');
        await tap('pick-clear');

        // ＋: its forms; the names behind the menu.
        await tap('view-tab-register');
        for (final k in ['event', 'dayOff', 'work']) {
          await tap('add-$k');
          check('add $k');
        }
        await tap('file-menu');
        await t.ensureVisible(find.byKey(const Key('menu-names')));
        await tap('menu-names');
        await t.pump();
        check('names', window: true);
        await tap('names-clients');
        await t.pump();
        check('names, the clients', window: true);
        await tap('window-close');

        // The pill put elsewhere: still inside, still pressable, a notice
        // beside it.
        addTearDown(() => pillPlace.value = defaultPillPlace);
        Future<void> places(String state) async {
          for (final p in const <PillPlace>[
            (left: true, down: 1),
            (left: true, down: 0),
            (left: false, down: 0.5),
          ]) {
            pillPlace.value = p;
            await t.pump();
            check('$state, pill at $p');
          }
          pillPlace.value = defaultPillPlace;
          await t.pump();
        }

        await tap('view-tab-work');
        final bar = store.calendarLayout().layout;
        final open = find.byWidgetPredicate(
          (w) => '${w.key}'.contains("'work-bar-"),
        );
        expect(bar.spans, isNotEmpty);
        for (final e in open.hitTestable().evaluate().take(1).toList()) {
          final r = t.getRect(find.byElementPredicate((x) => x == e));
          await t.tapAt(r.centerLeft + const Offset(24, 0));
          await t.pump();
        }
        expect(find.byKey(const Key('card-panel')), findsOneWidget);
        check('card');
        await places('card');

        // Dragged to each corner, past it: inside all the same, and no
        // button of it pressed by letting go.
        final ran = timer.running() != null;
        for (final to in [
          Offset.zero,
          Offset(size.width, 0),
          Offset(0, size.height),
          Offset(size.width, size.height),
        ]) {
          final from = t.getCenter(find.byKey(const Key('timer-toggle')));
          await t.dragFrom(from, to - from);
          await t.pump();
          check('card, pill dragged to $to');
          expect(timer.running() != null, ran);
          expect(find.byKey(const Key('app-window')), findsNothing);
        }
        // Low by the card, it goes back down once there is room.
        final low = t.getRect(find.byKey(const Key('timer-pill'))).bottom;
        await tap('card-close');
        check('card closed, pill low');
        if (size.height > size.width) {
          expect(
            t.getRect(find.byKey(const Key('timer-pill'))).bottom,
            greaterThan(low),
          );
        }
        for (final e in open.hitTestable().evaluate().take(1).toList()) {
          final r = t.getRect(find.byElementPredicate((x) => x == e));
          await t.tapAt(r.centerLeft + const Offset(24, 0));
          await t.pump();
        }
        // The card is every screen's; its fold, and a cut's own window.
        for (final v in ['dashboard', 'timeline', 'work']) {
          await tap('view-tab-$v');
          expect(find.byKey(const Key('card-panel')), findsOneWidget);
          check('card on $v');
        }
        await t.ensureVisible(find.byKey(const Key('card-more')));
        await tap('card-more');
        check('card, more');
        final chip = find.byWidgetPredicate(
          (w) => RegExp(r"'cut-\d+'").hasMatch('${w.key}'),
        );
        await t.ensureVisible(chip.first);
        await t.pump();
        await t.tap(chip.first);
        await t.pump();
        expect(find.byKey(const Key('cut-window')), findsOneWidget);
        check('cut window', window: true);
        await tap('window-close');
        await t.ensureVisible(find.byKey(const Key('card-more')));
        await t.pump();
        await tap('card-more');
        await tap('view-button');
        check('work, view window', window: true);
        await tap('window-close');

        await tap('file-menu');
        await t.ensureVisible(find.byKey(const Key('menu-settings')));
        await tap('menu-settings');
        check('settings');
        await tap('head-back');
        check('back from the settings');
        expect(find.byKey(const Key('card-panel')), findsOneWidget);
      });
    }
  }

  // Passing proves nothing unless the check can fail.
  group('planted breaks are caught', () {
    Widget pill() => const Material(
      key: Key('timer-pill'),
      child: SizedBox(
        width: 200,
        height: 52,
        child: IconButton(
          key: Key('timer-toggle'),
          onPressed: null,
          icon: Icon(Icons.play_arrow),
        ),
      ),
    );
    Widget tabs({double width = 390, String word = '오늘'}) => SizedBox(
      key: const Key('view-switch'),
      width: width,
      height: AppFrame.tabRow,
      child: Row(
        children: [
          for (var i = 0; i < 5; i++)
            Expanded(
              child: SizedBox(
                key: Key('view-tab-$i'),
                height: AppFrame.tabRow,
                child: Text(word, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
        ],
      ),
    );
    const head = SizedBox(key: Key('app-head'), height: AppHead.height);

    Future<List<String>> troubles(
      WidgetTester t,
      Widget child, {
      bool window = false,
    }) async {
      t.view
        ..physicalSize = const Size(390, 844)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(home: Material(child: child)));
      return layoutTroubles(t, window: window);
    }

    Widget frame({
      Widget bottom = const SizedBox(),
      double pillBottom = 70,
      String word = '오늘',
      Widget top = head,
      double tabsBottom = 0,
    }) => Stack(
      children: [
        Positioned(left: 0, right: 0, top: 0, child: top),
        Positioned(
          left: 0,
          right: 0,
          bottom: tabsBottom,
          child: tabs(word: word),
        ),
        Positioned(left: 0, right: 0, bottom: AppFrame.tabRow, child: bottom),
        Positioned(right: 12, bottom: pillBottom, child: pill()),
      ],
    );

    testWidgets('a sound frame has none', (t) async {
      expect(await troubles(t, frame()), isEmpty);
    });
    testWidgets('tabs pushed off by what is above them', (t) async {
      final out = await troubles(t, frame(tabsBottom: -40));
      expect(out.join(), contains('tabs moved'));
    });
    testWidgets('the pill over the tabs', (t) async {
      final out = await troubles(t, frame(pillBottom: 20));
      expect(out, contains('pill over the tabs'));
    });
    testWidgets('a card over the pill', (t) async {
      final out = await troubles(
        t,
        frame(bottom: const SizedBox(key: Key('card-panel'), height: 300)),
      );
      expect(out, contains('pill over the card'));
    });
    testWidgets('a strip floating in the middle', (t) async {
      final out = await troubles(
        t,
        frame(
          pillBottom: 400,
          bottom: const Padding(
            padding: EdgeInsets.only(bottom: 200),
            child: SizedBox(key: Key('pick-bar'), height: 50),
          ),
        ),
      );
      expect(out.join(), contains('strip off the floor'));
    });
    testWidgets('the unplanned strip over the card, not on it', (t) async {
      final out = await troubles(
        t,
        frame(
          pillBottom: 500,
          bottom: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(key: Key('unplanned'), height: 50),
              SizedBox(height: 40),
              SizedBox(key: Key('card-panel'), height: 200),
            ],
          ),
        ),
      );
      expect(out.join(), contains('unplanned off the floor'));
    });
    testWidgets('a head of two lines', (t) async {
      final out = await troubles(
        t,
        frame(top: const SizedBox(key: Key('app-head'), height: 90)),
      );
      expect(out.join(), contains('head not one line'));
    });
    testWidgets('a tab\'s word cut', (t) async {
      final out = await troubles(t, frame(word: 'a word far too long for it'));
      expect(out.join(), contains('tab word cut'));
    });
    testWidgets('a window past the screen, without its ✕', (t) async {
      final out = await troubles(
        t,
        Stack(
          children: [
            frame(),
            const Positioned(
              left: 0,
              right: 0,
              top: 100,
              height: 900,
              child: ColoredBox(key: Key('app-window'), color: Colors.white),
            ),
          ],
        ),
        window: true,
      );
      expect(out.join(), contains('window off the screen'));
      expect(out, contains('window without its close'));
    });
  });
}
