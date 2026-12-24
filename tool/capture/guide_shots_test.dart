// The guide's pictures (anisched-site/guide, as Anicel's): screens and
// panels, and every button the pages name cut out of the real screen by
// its widget key, light, at twice its size — in each of the five
// languages, the example document in that language. A button with words
// on it goes to its language's folder; one that is only an icon is the
// same in every language and goes once to the shared folder. Run:
//   flutter test tool/capture/guide_shots_test.dart
// PNGs land in build/guide-shots/<lang>/img/ and build/guide-shots/img/,
// laid out as the site's guide/ folder. SHOTS=start,card limits the run to
// those pages; a whole run starts from an empty folder.
import 'dart:io';

import 'package:anisched/src/models/document.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/controllers/timer_cut.dart';
import 'package:anisched/src/services/device_settings.dart';
import 'package:anisched/src/services/work_timer.dart';
import 'package:anisched/src/ui/cut_add_tools.dart';
import 'package:anisched/src/ui/empty_start.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/text/strings.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:anisched/src/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test/support/hands.dart';
import '../../test/support/navigate.dart';
import 'capture_test.dart'
    show
        Crop,
        MenuSession,
        Scenario,
        byKeyPrefix,
        loadFonts,
        now,
        openBar,
        shoot;
import 'site_shots_test.dart' show dressed, langs, planned;

/// The guide's desktop window and a phone.
const desk = Size(1280, 800);
const phone = Size(390, 844);

final out = Directory('build/guide-shots');

/// A language's picture.
File own(String dir, String name) => File('${out.path}/$dir/img/$name.png');

/// A picture the same in every language.
File shared(String name) => File('${out.path}/img/$name.png');

/// The example document's name, as a user would call it.
const docName = {
  Lang.ja: '12月のスケジュール',
  Lang.ko: '12월 일정',
  Lang.en: 'December schedule',
  Lang.fr: 'Planning de décembre',
  Lang.zhHans: '12月日程',
};

/// The recent files' names.
const _recent = {
  Lang.ja: ['11月のスケジュール', 'MVコンテ'],
  Lang.ko: ['11월 일정', 'MV 콘티'],
  Lang.en: ['November schedule', 'MV storyboard'],
  Lang.fr: ['Planning de novembre', 'Storyboard du clip'],
  Lang.zhHans: ['11月日程', 'MV分镜'],
};

class _Session extends MenuSession {
  _Session({super.document, super.recents, required this.dirty});

  @override
  final bool dirty;
}

/// A document named as the user would see it.
MenuSession named(Lang lang, {bool dirty = false}) {
  DocumentRef ref(String n) =>
      DocumentRef(location: '/docs/$n.anisched', name: '$n.anisched');
  return _Session(
    document: ref(docName[lang]!),
    dirty: dirty,
    recents: [
      for (final n in _recent[lang]!)
        (ref: ref(n), openedAt: DateTime(2026, 11, 20), needsReconnect: false),
    ],
  );
}

/// A window tall enough to show a long panel whole; still lying.
const tall = Size(1240, 1160);

Future<void> settle(WidgetTester t, Size size) => t.pumpAndSettle();

/// One shot of the guide: what it plays and what it keeps.
class GuideShot {
  const GuideShot(
    this.view, {
    this.size = desk,
    this.act = settle,
    this.prepare = dressed,
    this.base,
    this.blank = false,
    this.dirty = false,
    this.screen,
    this.worded = const {},
    this.plain = const {},
  });

  final AppView view;
  final Size size;
  final Scenario act;
  final void Function(CatalogueStore store)? prepare;

  /// The capture scenario whose data it wants (rich statistics, records).
  final String? base;
  final bool blank;
  final bool dirty;

  /// The screen itself, under this name (null: only its pieces).
  final String? screen;

  /// Pieces with words (a language's own) and without (shared).
  final Map<String, Crop> worded;
  final Map<String, Crop> plain;
}

// ---- pieces ----

Crop at(Finder f, {EdgeInsets out = EdgeInsets.zero}) =>
    (at: f, out: out, word: false, round: 0);

/// What has this key.
Crop on(String key, {EdgeInsets out = EdgeInsets.zero}) =>
    at(find.byKey(Key(key)).hitTestable(), out: out);

/// A line of a window: its icon and word.
Crop lineAt(Finder f) => (at: f, out: EdgeInsets.zero, word: true, round: 0);
Crop line(String key) => lineAt(find.byKey(Key(key)).hitTestable());

/// The window in front.
final Crop window = (
  at: find.byKey(const Key('app-window')).last,
  out: EdgeInsets.zero,
  word: false,
  round: 18,
);

/// The [T] around what has this key.
Crop around<T extends Widget>(String key) =>
    at(find.ancestor(of: find.byKey(Key(key)), matching: find.byType(T)));

/// The first whose key starts so.
Finder first(String prefix) => byKeyPrefix(prefix).hitTestable().first;

// ---- what is played ----

/// The timer running for 47 minutes on the first card's cut in hand.
void running(CatalogueStore store) {
  dressed(store);
  final cut = store.partGroups().first.tasks.firstWhere((x) => x.isOpen);
  WorkTimerStore(
    store.db,
    clock: () => now.subtract(const Duration(minutes: 47)),
  ).start(taskId: cut.id);
  store.setTimerTarget(cut.id);
}

Future<void> press(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> pressKey(WidgetTester t, String key) =>
    press(t, find.byKey(Key(key)).first);

/// Settles, then presses each in turn.
Scenario pressing(List<String> keys) => (t, size) async {
  await t.pumpAndSettle();
  for (final k in keys) {
    await pressKey(t, k);
  }
};

Scenario opened(String prefix, [Scenario? then]) => (t, size) async {
  await t.pumpAndSettle();
  await press(t, first(prefix));
  await then?.call(t, size);
};

/// The first card's cut that is done, or not.
Future<void> openCut(WidgetTester t, {required bool done}) async {
  await t.pumpAndSettle();
  await press(t, first('line-'));
  final store = t.widget<AppShell>(find.byType(AppShell)).store!;
  final cut = store.partGroups().first.tasks.firstWhere(
    (x) => x.isOpen != done,
  );
  await pressKey(t, 'cut-${cut.id}');
}

/// The rows round the bar being dragged, for its picture.
Finder get _rows => find.byType(ChartBoard);

/// The plan's second bar pressed: whole in sight, both its ends out.
Future<void> pressBar(WidgetTester t) async {
  await t.pumpAndSettle();
  await t.tap(find.byKey(const Key('bar-tap')).hitTestable().at(1));
  await t.pumpAndSettle();
}

/// Two lines picked.
Future<void> pickTwo(WidgetTester t, Size size) async {
  await t.pumpAndSettle();
  final lines = byKeyPrefix('line-');
  await pickRow(t, lines.at(0));
  await t.pumpAndSettle();
  await t.tap(lines.at(2));
  await t.pumpAndSettle();
}

/// The add form as it stands before 「등록」: a title pressed, four cuts.
Future<void> filled(WidgetTester t, Size size) async {
  await t.pumpAndSettle();
  final store = t.widget<AppShell>(find.byType(AppShell)).store!;
  await pressKey(t, 'recent-work-${store.partGroups().first.workId}');
  final from = find.byKey(const Key('reg-first'));
  await t.ensureVisible(from);
  await t.enterText(from, '51');
  await t.enterText(find.byKey(const Key('reg-last')), '54');
  await t.pumpAndSettle();
  await pressKey(t, 'cut-add-range');
  FocusManager.instance.primaryFocus?.unfocus();
  await t.pumpAndSettle();
  await t.ensureVisible(find.byKey(const Key('add-work')));
  final scroll = find.descendant(
    of: find.byKey(const Key('reg-sec-work')),
    matching: find.byType(Row),
  );
  await t.ensureVisible(scroll.first);
  await t.pumpAndSettle();
}

final shots = <String, List<GuideShot>>{
  // 처음 시작: an empty document's first screen — register, or the
  // example to look around.
  'start': [
    GuideShot(
      AppView.list,
      blank: true,
      prepare: null,
      screen: 'start-empty',
      worded: {
        'icon-empty-register': on('empty-register'),
        'icon-empty-sample': on('empty-sample'),
        // The words and buttons with their margin, not the whole empty view.
        'start-empty-panel': at(
          find.descendant(
            of: find.byType(EmptyStart),
            matching: find.byType(SingleChildScrollView),
          ),
        ),
      },
    ),
  ],
  // 화면 구성: the whole window, its tabs and its head; a phone.
  'screen': [
    GuideShot(
      AppView.timeline,
      prepare: running,
      screen: 'overview',
      worded: {'tabs-side': on('view-switch')},
      plain: {'icon-undo': on('undo')},
    ),
    GuideShot(
      AppView.timeline,
      act: pressing(['undo']),
      plain: {
        'icon-file-menu': on('file-menu'),
        'icon-redo': on('redo'),
        'icon-save': on('save'),
        'icon-today': on('chart-today'),
        'icon-view': on('view-button'),
      },
    ),
    GuideShot(
      AppView.timeline,
      size: phone,
      screen: 'overview-phone',
      worded: {
        for (final v in AppView.tabs)
          if (v != AppView.register)
            'icon-tab-${v.name}': on('view-tab-${v.name}'),
        'tabs-bottom': on('view-switch'),
        'head': on('app-head'),
      },
      plain: {'icon-tab-register': on('view-tab-register')},
    ),
    GuideShot(
      AppView.settings,
      dirty: true,
      plain: {'icon-save-dot': on('save'), 'icon-back': on('head-back')},
    ),
  ],
  // 메뉴 · 문서.
  'menu': [
    GuideShot(
      AppView.dashboard,
      size: phone,
      act: pressing(['file-menu']),
      screen: 'menu-phone',
      worded: {
        'menu': window,
        for (final k in ['save', 'open', 'new', 'save-as'])
          'icon-menu-$k': on('file-$k'),
        for (final k in ['pick', 'names', 'days-off', 'archive', 'settings'])
          'icon-menu-$k': line('menu-$k'),
      },
    ),
    GuideShot(
      AppView.dashboard,
      size: phone,
      act: (t, size) async {
        await pressing(['file-menu', 'file-save-as'])(t, size);
        // The name from its first letter, without the cursor's handle.
        final name = t.state<EditableTextState>(find.byType(EditableText).last);
        name.widget.focusNode.unfocus();
        await t.pumpAndSettle();
        name.bringIntoView(const TextPosition(offset: 0));
        await t.pumpAndSettle();
      },
      worded: {
        'save-as': (
          at: find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(Material),
          ),
          out: EdgeInsets.zero,
          word: false,
          round: 14,
        ),
      },
    ),
    GuideShot(
      AppView.dashboard,
      size: phone,
      act: pressing(['file-menu', 'menu-names']),
      worded: {'names': window},
    ),
  ],
  // ＋: work, an event, days off.
  'add': [
    GuideShot(
      AppView.register,
      size: phone,
      act: filled,
      screen: 'add-work',
      worded: {
        'add-kinds': around<SegmentGroup>('add-work'),
        'add-foot': on('register-actions'),
        'icon-register': on('register'),
      },
      plain: {'icon-reset': on('register-reset')},
    ),
    GuideShot(
      AppView.register,
      size: tall,
      act: filled,
      screen: 'add-work-wide',
      worded: {
        'icon-cut-range': around<CutToolPill>('cut-add-range'),
        'icon-cut-one': around<CutToolPill>('cut-add-one'),
        'add-recent': line('recent-works'),
        'add-roles': on('reg-sec-roles'),
        'add-dates': on('reg-sec-dates'),
        'add-cuts': on('reg-sec-cuts'),
      },
    ),
    GuideShot(
      AppView.register,
      size: phone,
      act: pressing(['add-event']),
      screen: 'add-event',
    ),
    GuideShot(
      AppView.register,
      size: phone,
      act: pressing(['add-dayOff']),
      screen: 'add-day-off',
    ),
  ],
  // 오늘.
  'today': [
    GuideShot(
      AppView.dashboard,
      base: 'dashboard',
      size: phone,
      screen: 'today-phone',
      worded: {'today-plan': on('dash-plan'), 'today-late': on('dash-past')},
    ),
    const GuideShot(AppView.dashboard, base: 'dashboard', screen: 'today'),
  ],
  // 스케줄 · 작업 예정: the bars, by hand.
  'chart': [
    const GuideShot(AppView.timeline, screen: 'schedule'),
    const GuideShot(AppView.timeline, size: phone, screen: 'schedule-phone'),
    const GuideShot(AppView.list, screen: 'schedule-list'),
    const GuideShot(AppView.list, size: phone, screen: 'schedule-list-phone'),
    GuideShot(
      AppView.work,
      prepare: planned,
      screen: 'plan',
      worded: {'icon-lane-add': on('lane-add')},
    ),
    const GuideShot(
      AppView.work,
      prepare: planned,
      size: phone,
      screen: 'plan-phone',
    ),
    // A bar pressed: its card, and the circles at its ends.
    GuideShot(
      AppView.work,
      act: (t, size) => pressBar(t),
      screen: 'bar-picked',
      plain: {
        // The circle alone.
        'icon-bar-end': (
          at: find.descendant(
            of: find.byKey(const Key('bar-end')).hitTestable(),
            matching: find.byType(DecoratedBox),
          ),
          out: EdgeInsets.zero,
          word: false,
          round: 11,
        ),
      },
    ),
    // Held and carried five days on, a line down.
    GuideShot(
      AppView.work,
      act: (t, size) async {
        await t.pumpAndSettle();
        final bar = find.byKey(const Key('bar-move')).hitTestable().at(2);
        final g = await hold(t, t.getCenter(bar));
        await g.moveBy(const Offset(190, 46));
        await t.pump();
      },
      screen: 'bar-move',
    ),
    // An end's circle dragged three days on.
    GuideShot(
      AppView.work,
      act: (t, size) async {
        await pressBar(t);
        final end = find.byKey(const Key('bar-end')).hitTestable().last;
        final g = await t.startGesture(t.getCenter(end));
        for (var i = 0; i < 6; i++) {
          await g.moveBy(const Offset(19, 0));
          await t.pump();
        }
      },
      screen: 'bar-length',
    ),
    // Empty days held and dragged over.
    GuideShot(
      AppView.work,
      act: (t, size) async {
        await t.pumpAndSettle();
        final board = t.getRect(_rows);
        final lane = t.getRect(find.byKey(const Key('drop-lane-0')));
        final g = await hold(t, Offset(board.right - 190, lane.center.dy));
        for (var i = 0; i < 4; i++) {
          await g.moveBy(const Offset(28, 0));
          await t.pump();
        }
      },
      screen: 'empty-days',
    ),
  ],
  // 아직 예정에 없는 작업.
  'strip': [
    GuideShot(
      AppView.work,
      worded: {
        'strip': on('unplanned'),
        'icon-place-all': on('unplanned-all'),
        'strip-card': at(first('unplanned-part:')),
      },
    ),
    GuideShot(
      AppView.work,
      size: phone,
      worded: {'strip-phone': on('unplanned')},
    ),
    GuideShot(
      AppView.work,
      act: (t, size) async {
        await t.pumpAndSettle();
        final chip = first('unplanned-part:');
        final lane = t.getRect(find.byKey(const Key('drop-lane-1')));
        final g = await t.startGesture(t.getCenter(chip));
        await g.moveBy(const Offset(0, -30));
        await t.pump();
        await g.moveTo(Offset(lane.right - 330, lane.center.dy));
        await t.pump();
      },
      screen: 'strip-drag',
    ),
    GuideShot(
      AppView.work,
      size: phone,
      act: (t, size) async {
        await t.pumpAndSettle();
        await openBar(t);
        await t.pumpAndSettle();
      },
      worded: {'strip-folded': on('unplanned')},
    ),
  ],
  // 카드와 컷.
  'card': [
    GuideShot(
      AppView.timeline,
      act: opened('tl-label-'),
      screen: 'card-beside',
    ),
    GuideShot(
      AppView.timeline,
      size: phone,
      act: opened('tl-label-'),
      screen: 'card-phone',
    ),
    GuideShot(
      AppView.list,
      size: tall,
      act: opened('line-', (t, _) => pressKey(t, 'card-more')),
      worded: {
        'card': on('card-panel'),
        'icon-card-start': on('card-start'),
        'icon-card-finish': on('card-finish'),
        'icon-card-more': line('card-more'),
        'card-schedule': at(first('span-production-')),
        'card-plan': at(first('span-work-part')),
        for (final k in ['names', 'archive', 'delete'])
          'icon-card-$k': line('card-$k'),
        'icon-card-hold': lineAt(first('hold-part')),
      },
      plain: {
        'icon-card-close': on('card-close'),
        'icon-cut-add': at(first('cut-add-')),
        'icon-cut-done': at(first('cut-done-')),
        'cut-chip-done': at(
          find.ancestor(
            of: byKeyPrefix('cut-done-').first,
            matching: find.byType(Material),
          ),
        ),
        'cut-chip': at(
          find.ancestor(
            of: byKeyPrefix('cut-done-').last,
            matching: find.byType(Material),
          ),
        ),
        'icon-cut-circle': at(byKeyPrefix('cut-done-').hitTestable().last),
      },
    ),
    // A card with no plan yet: 「마감에 맞춰 놓기」.
    GuideShot(
      AppView.list,
      size: tall,
      act: (t, size) async {
        await t.pumpAndSettle();
        final store = t.widget<AppShell>(find.byType(AppShell)).store!;
        final g = store.partGroups().firstWhere((g) => g.unplanned);
        await pressKey(t, 'line-${g.key}');
      },
      worded: {'icon-card-fit': on('card-fit')},
    ),
    GuideShot(
      AppView.list,
      size: tall,
      act: (t, size) => openCut(t, done: false),
      worded: {
        'cut-window': window,
        for (final k in ['start', 'finish']) 'icon-cut-$k': on('cut-$k'),
        for (final k in [
          'record',
          'rename',
          'part',
          'due',
          'hold',
          'share',
          'drop',
          'takeout',
          'archive',
          'delete',
        ])
          'icon-cut-$k': line('cut-$k'),
        'icon-cut-memo': on('cut-memo'),
      },
    ),
    GuideShot(
      AppView.list,
      size: tall,
      act: (t, size) => openCut(t, done: true),
      worded: {
        'cut-window-done': window,
        'icon-cut-undo-done': on('cut-finish'),
        'icon-cut-retake': line('cut-retake'),
        'icon-cut-handed': lineAt(first('handed-')),
      },
    ),
  ],
  // 여러 개 고르기.
  'pick': [
    GuideShot(
      AppView.list,
      size: phone,
      act: pickTwo,
      screen: 'picking-phone',
      worded: {
        'selection-bar': on('pick-bar'),
        'icon-pick-done': on('apply-submitted'),
        for (final k in ['due', 'plan', 'archive', 'more'])
          'icon-pick-$k': on('pick-$k'),
      },
      plain: {'icon-pick-clear': on('pick-clear')},
    ),
    GuideShot(
      AppView.list,
      size: tall,
      // One card's cuts: what is for one card, or for some cuts, is on.
      act: (t, size) async {
        await t.pumpAndSettle();
        await pickRow(t, first('line-'));
        await t.pumpAndSettle();
        await pressKey(t, 'pick-more');
      },
      worded: {
        'pick-more': window,
        for (final k in [
          'edit',
          'share',
          'hold',
          'handed-in',
          'drop',
          'takeout',
          'delete',
        ])
          'icon-pick-$k': line('pick-$k'),
        for (final k in ['in_progress', 'retake', 'received'])
          'icon-pick-$k': line('apply-$k'),
      },
    ),
    // One cut alone: its name.
    GuideShot(
      AppView.list,
      size: tall,
      act: (t, size) async {
        await t.pumpAndSettle();
        await press(t, first('line-'));
        final store = t.widget<AppShell>(find.byType(AppShell)).store!;
        await pickCuts(t, [store.partGroups().first.tasks.last.id]);
        await pressKey(t, 'pick-more');
      },
      worded: {'icon-pick-rename': line('pick-rename')},
    ),
  ],
  // 타이머.
  'timer': [
    GuideShot(
      AppView.list,
      worded: {'timer-pill': on('timer-pill')},
      plain: {'icon-timer-start': on('timer-toggle')},
    ),
    GuideShot(
      AppView.list,
      prepare: running,
      worded: {'timer-bar': on('timer-pill')},
      plain: {'icon-timer-toggle': on('timer-toggle')},
    ),
    GuideShot(
      AppView.list,
      prepare: running,
      size: phone,
      act: pressing(['timer-cut']),
      screen: 'timer-phone',
      worded: {
        'timer-window': window,
        'icon-timer-pause': on('timer-window-toggle'),
        'icon-timer-finish': on('timer-finish'),
        'icon-timer-record': on('timer-record'),
      },
      plain: {'icon-timer-find': on('timer-browse')},
    ),
    GuideShot(
      AppView.list,
      size: phone,
      act: pressing(['timer-cut', 'timer-browse']),
      worded: {'find-cut': window},
    ),
  ],
  // 「보기」.
  'view': [
    GuideShot(
      AppView.timeline,
      size: tall,
      act: pressing(['view-button']),
      worded: {
        'view-window': window,
        'icon-shape-bars': on('shape-bars'),
        'icon-shape-list': on('shape-list'),
        'icon-sort-by-due': on('sort-by-due'),
        for (final p in ChartPeriod.values)
          'icon-span-${p.name}': on('chart-span-${p.name}'),
        for (final k in ['done', 'dropped', 'archived'])
          'icon-filter-$k': on('filter-$k'),
      },
      plain: {'icon-zoom-in': on('zoom-in'), 'icon-zoom-out': on('zoom-out')},
    ),
    GuideShot(
      AppView.work,
      size: tall,
      act: pressing(['view-button']),
      worded: {'view-window-plan': window},
    ),
    GuideShot(
      AppView.timeline,
      size: phone,
      act: (t, size) async {
        await t.pumpAndSettle();
        await setView(t, ['filter-due-within14', 'filter-done']);
      },
      worded: {'filter-chips': line('filter-chips')},
    ),
    GuideShot(
      AppView.timeline,
      act: (t, size) async {
        await t.pumpAndSettle();
        await setView(t, ['chart-span-month']);
      },
      screen: 'schedule-months',
    ),
  ],
  // 통계.
  'stats': [
    GuideShot(
      AppView.stats,
      base: 'stats',
      screen: 'stats',
      worded: {'stats-tools': line('stats-tools')},
    ),
    const GuideShot(
      AppView.stats,
      base: 'stats',
      size: phone,
      screen: 'stats-phone',
    ),
    GuideShot(
      AppView.stats,
      base: 'stats',
      act: pressing(['stats-table']),
      screen: 'stats-table',
    ),
    GuideShot(
      AppView.stats,
      base: 'stats',
      size: const Size(1240, 1500),
      worded: {'work-time': around<Panel>('work-time')},
    ),
  ],
  // 설정: each panel whole, on a window as tall as all of them.
  'settings': [
    const GuideShot(AppView.settings, screen: 'settings'),
    GuideShot(
      AppView.settings,
      size: const Size(560, 2900),
      worded: {
        for (final (name, key) in [
          ('display', 'theme-system'),
          ('days-off', 'rest-1'),
          ('plan', 'goal-none'),
          ('stages', 'stage-presets'),
          ('notation', 'notation-preview'),
          ('keys', 'keys-undo'),
        ])
          'settings-$name': around<TitledPanel>(key),
      },
    ),
  ],
};

/// The pill floats over the screens: a piece it lies across would show it.
/// Every piece is whole on the screen, clear of the pill (or holds it).
void clear(WidgetTester t, Size size, String name, Crop crop) {
  if (crop.at.evaluate().isEmpty) fail('$name: not there');
  final r = t.getRect(crop.at.first);
  expect(
    (Offset.zero & size).expandToInclude(r.deflate(0.6)),
    Offset.zero & size,
    reason: '$name runs off the screen',
  );
  if (find.byKey(const Key('app-window')).evaluate().isNotEmpty ||
      find.byType(AlertDialog).evaluate().isNotEmpty) {
    return;
  }
  final pill = t.getRect(find.byKey(const Key('timer-pill')));
  expect(
    name.contains('timer') || !r.deflate(1).overlaps(pill),
    isTrue,
    reason: 'the pill lies over $name',
  );
}

void main() {
  setUpAll(loadFonts);
  final only = Platform.environment['SHOTS']?.split(',').toSet();
  if (only == null && out.existsSync()) out.deleteSync(recursive: true);
  final taken = <String>{};
  for (final MapEntry(key: page, value: list) in shots.entries) {
    if (only != null && !only.contains(page)) continue;
    for (final (i, s) in list.indexed) {
      for (final name in [?s.screen, ...s.worded.keys, ...s.plain.keys]) {
        if (!taken.add(name)) throw StateError('$name is shot twice');
      }
      for (final MapEntry(key: lang, value: dir) in langs.entries) {
        // The shared pieces once, from the first language.
        final once = lang == langs.keys.first;
        testWidgets('$page-$i $dir', (t) async {
          pillPlace.value = s.size.height > 1000
              ? (left: false, down: 1)
              : defaultPillPlace;
          addTearDown(() => pillPlace.value = defaultPillPlace);
          final sink = File('${out.path}/.scratch/$page-$i-$dir.png');
          await shoot(
            t,
            base: s.base ?? 'guide-$page',
            view: s.view,
            act: (t, size) async {
              await s.act(t, size);
              for (final MapEntry(key: name, value: crop) in {
                ...s.worded,
                ...s.plain,
              }.entries) {
                clear(t, size, name, crop);
              }
            },
            size: s.size,
            dark: false,
            lang: lang,
            blank: s.blank,
            session: named(lang, dirty: s.dirty),
            prepare: s.prepare,
            file: s.screen == null ? sink : own(dir, s.screen!),
            crops: {
              for (final MapEntry(key: name, value: c) in s.worded.entries)
                own(dir, name): c,
              if (once)
                for (final MapEntry(key: name, value: c) in s.plain.entries)
                  shared(name): c,
            },
          );
        });
      }
    }
  }
}
