// Screen captures for review on real fonts, not part of `flutter test`
// (it only runs test/). Run:
//   flutter test tool/capture/capture_test.dart
// PNGs land in build/captures/<scenario>-<size>.png. CAPTURE=a,b limits
// the run to those scenarios (light and dark).
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:anisched/src/models/document.dart';
import 'package:anisched/src/services/document_session.dart';
import 'package:anisched/src/ui/document_menu.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/controllers/timer_cut.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/device_settings.dart';
import 'package:anisched/src/services/sample_data.dart';
import 'package:anisched/src/services/document_rows.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:anisched/src/services/work_timer.dart';
import 'package:anisched/src/ui/document_trouble.dart';
import 'package:anisched/src/ui/fold.dart';
import 'package:anisched/src/ui/hold.dart';
import 'package:anisched/src/ui/pick_field.dart';
import 'package:anisched/src/ui/palette.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/text/strings.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:anisched/src/ui/views/stats_view.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide UndoHistory;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test/support/app_fonts.dart';
import '../../test/support/hands.dart';
import '../../test/support/navigate.dart';
import '../../test/support/sample_catalogue.dart';
import '../../test/support/store_reads.dart';
import 'rich_stats.dart';

final now = DateTime(2026, 11, 27, 14);

final sizes = {
  'phone-portrait': const Size(390, 844),
  'phone-landscape': const Size(844, 390),
  'tablet-portrait': const Size(800, 1280),
  'tablet-landscape': const Size(1280, 800),
  // A desktop window too, when asked (DESKTOP=1): a fifth of the shots
  // otherwise for nothing.
  if (Platform.environment['DESKTOP'] != null)
    'desktop': const Size(1920, 1080),
};

Future<void> loadFonts() async {
  await loadAppFonts();
  final root = Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter';
  final icons = File(
    '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ).readAsBytesSync();
  await (FontLoader(
    'MaterialIcons',
  )..addFont(Future.value(ByteData.sublistView(icons)))).load();
}

/// Widgets whose string key starts with [prefix] (`line-`, `cut-` …).
Finder byKeyPrefix(String prefix) => find.byWidgetPredicate(
  (w) =>
      w.key is ValueKey<String> &&
      (w.key! as ValueKey<String>).value.startsWith(prefix),
);

typedef Scenario = Future<void> Function(WidgetTester t, Size size);

/// A cut on the timer: the first one still in hand on the schedule.
Future<void> putOnTimer(WidgetTester t, {bool run = false}) async {
  await t.tap(find.byKey(const Key('timer-cut')));
  await t.pump();
  await t.tap(byKeyPrefix('timer-pick-').first);
  await t.pump();
  await t.tap(find.byKey(const Key('window-close')));
  await t.pump();
  if (run) await t.tap(find.byKey(const Key('timer-toggle')));
  await t.pump();
}

/// Opens the first work bar in sight (on a phone the first of all may lie
/// before the days shown).
Future<void> openBar(WidgetTester t) async {
  final bar = byKeyPrefix('work-bar-').hitTestable().first;
  await t.tapAt(t.getTopLeft(bar) + const Offset(30, 20));
  await t.pump();
}

DocumentSessionBase frameSession() {
  DocumentRef ref(String n) =>
      DocumentRef(location: '/docs/$n.anisched', name: '$n.anisched');
  return MenuSession(
    document: ref('11월 일정'),
    recents: [
      for (final n in ['10월 정산', 'MV 콘티', '극장판 원화'])
        (ref: ref(n), openedAt: now, needsReconnect: n == '극장판 원화'),
    ],
  );
}

final scenarios = <String, (AppView, Scenario)>{
  // The new frame (유저 2026-12-24): the tabs, the head, the timer.
  'frame-today': (AppView.dashboard, (t, size) async => putOnTimer(t)),
  'frame-schedule': (AppView.timeline, (t, size) async => putOnTimer(t)),
  'frame-list': (AppView.list, (t, size) async => putOnTimer(t)),
  'frame-plan': (AppView.work, (t, size) async => putOnTimer(t, run: true)),
  'frame-plan-card': (
    AppView.work,
    (t, size) async {
      await putOnTimer(t);
      await openBar(t);
    },
  ),
  'frame-schedule-fr': (
    AppView.timeline,
    (t, size) async => appLang.value = Lang.fr,
  ),
  'frame-timer-fr': (
    AppView.timeline,
    (t, size) async => appLang.value = Lang.fr,
  ),
  'frame-register': (AppView.register, (t, size) async => putOnTimer(t)),
  'frame-stats': (AppView.stats, (t, size) async => putOnTimer(t, run: true)),
  'frame-settings': (AppView.settings, (t, size) async => putOnTimer(t)),
  'frame-menu': (
    AppView.dashboard,
    (t, size) async {
      await t.tap(find.byKey(const Key('file-menu')));
      await t.pump();
    },
  ),
  'frame-timer': (
    AppView.timeline,
    (t, size) async {
      await putOnTimer(t, run: true);
      await t.tap(find.byKey(const Key('timer-cut')));
      await t.pump();
    },
  ),
  // The pill dragged to the left, half way up.
  'frame-pill-moved': (
    AppView.timeline,
    (t, size) async {
      await putOnTimer(t);
      await t.drag(
        find.byKey(const Key('timer-name')),
        const Offset(-600, -160),
      );
      await t.pump();
      addTearDown(() => pillPlace.value = defaultPillPlace);
    },
  ),
  'frame-picking': (
    AppView.timeline,
    (t, size) async {
      await putOnTimer(t);
      await pickRow(t, byKeyPrefix('tl-label-').first);
      await t.pump();
    },
  ),
  // Round 2: an opened line (cuts folded, D label is a button) and a cut
  // on the time bar, paused.
  // The dashboard tab.
  'dashboard': (
    AppView.dashboard,
    (t, size) async {
      await t.pump();
      await t.pump();
    },
  ),
  // Save As: the name window.
  'save-as-name': (
    AppView.list,
    (t, size) async {
      unawaited(
        askName(
          t.element(find.byType(AppShell)),
          title: S.fileSave.t,
          initial: '11월 일정',
          suffix: '.anisched',
          icon: Icons.save_as_outlined,
        ),
      );
      await t.pump();
    },
  ),
  // The catalogue browser from an empty time bar, two levels down.
  'browser': (
    AppView.list,
    (t, size) async {
      await t.tap(find.byKey(const Key('timer-cut')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('timer-browse')));
      await t.pumpAndSettle();
      for (var i = 0; i < 2; i++) {
        await t.tap(byKeyPrefix('browse-').first);
        await t.pumpAndSettle();
      }
    },
  ),
  // The browser searched from the top.
  'browser-search': (
    AppView.list,
    (t, size) async {
      await t.tap(find.byKey(const Key('timer-cut')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('timer-browse')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('browser-search')), '01');
      await t.pump();
    },
  ),
  // A card opened from the list, its 「더 보기」 open; a cut's own window.
  'card-open': (
    AppView.list,
    (t, size) async {
      await t.tap(byKeyPrefix('line-').at(1));
      await t.pump();
    },
  ),
  'card-more': (
    AppView.list,
    (t, size) async {
      Folds.cardMore.value = true;
      await t.tap(byKeyPrefix('line-').at(0));
      await t.pump();
      await t.pump();
      await t.ensureVisible(find.byKey(const Key('card-more')));
      await t.pump();
    },
  ),
  'card-today': (
    AppView.dashboard,
    (t, size) async {
      final due = byKeyPrefix('dash-due-part:').first;
      await t.ensureVisible(due);
      await t.pump();
      await t.tap(due);
      await t.pump();
    },
  ),
  'cut-window': (
    AppView.timeline,
    (t, size) async {
      final store = t.widget<AppShell>(find.byType(AppShell)).store!;
      final g = store.partGroups().firstWhere((g) => g.handed > 0);
      await t.tap(find.byKey(Key('tl-label-${g.key}')));
      await t.pump();
      final done = g.tasks.firstWhere((x) => x.handedIn.isNotEmpty);
      await t.ensureVisible(find.byKey(Key('cut-${done.id}')));
      await t.pump();
      await t.tap(find.byKey(Key('cut-${done.id}')));
      await t.pump();
    },
  ),

  // A card of the work chart's strip carried over lane 1's third day, its
  // landing shown on the board.
  'strip-drag': (
    AppView.work,
    (t, size) async {
      final chip = byKeyPrefix('unplanned-part:').first;
      final lane = t.getRect(find.byKey(const Key('drop-lane-1')));
      final ruler = t.getRect(find.byType(ChartHeader).first);
      final window = t.widget<ChartBoard>(find.byType(ChartBoard)).window.value;
      final dw = (lane.right - ruler.left) / window.shown;
      final g = await t.startGesture(t.getCenter(chip));
      await g.moveBy(const Offset(0, -30));
      await t.pump();
      await g.moveTo(Offset(ruler.left + dw * 2.5, lane.center.dy));
      await t.pump();
    },
  ),
  // One pressed: planned, said so.
  'strip-placed': (
    AppView.work,
    (t, size) async {
      await t.tap(byKeyPrefix('unplanned-part:').first);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
    },
  ),
  'strip-folded': (AppView.work, (t, size) => openBar(t)),
  // A bar of the work chart held and carried a day on, a lane down.
  'bar-carried': (
    AppView.work,
    (t, size) async {
      final bar = find.byKey(const Key('bar-move')).hitTestable().first;
      final g = await t.startGesture(t.getCenter(bar));
      await t.pump(const Duration(milliseconds: 400));
      await g.moveBy(const Offset(40, 46));
      await t.pump();
    },
  ),
  // A bar of the schedule pressed: its card, its ends' circles.
  'schedule-card': (
    AppView.timeline,
    (t, size) async {
      final store = t.widget<AppShell>(find.byType(AppShell)).store!;
      final g = store.partGroups().firstWhere((g) => g.dueAt != null);
      store.addPlanSpan(g.key, DateTime(2026, 11, 25), DateTime(2026, 11, 27));
      await t.tap(find.byKey(const Key('bar-tap')).hitTestable().first);
      await t.pump();
    },
  ),
  // The 「보기」 window: the schedule's, the work chart's.
  'view-schedule': (
    AppView.timeline,
    (t, size) async {
      await t.tap(find.byKey(const Key('view-button')));
      await t.pump();
    },
  ),
  'view-work': (
    AppView.work,
    (t, size) async {
      await t.tap(find.byKey(const Key('view-button')));
      await t.pump();
    },
  ),
  'view-chips': (
    AppView.timeline,
    (t, size) async {
      await setView(t, ['filter-due-within14', 'filter-done']);
    },
  ),
  // Data v23: the first card's estimate in two stretches (one taking in
  // today), the second card's in one.
  'spans-dashboard': (AppView.dashboard, (t, size) async {}),
  'spans-work': (AppView.work, (t, size) async {}),
  'spans-details': (
    AppView.list,
    (t, size) async {
      await t.tap(byKeyPrefix('line-').at(0));
      await t.pump();
    },
  ),
  'settings': (AppView.settings, (t, size) async {}),
  // Colours worn as bands (유저 2026-11-30): a client's chip, and a work
  // given a colour beside its name — in the list and the schedule chart.
  'bands-list': (AppView.list, (t, size) async {}),
  'bands-timeline': (AppView.timeline, (t, size) async {}),
  'bands-dashboard': (AppView.dashboard, (t, size) async {}),
  // The bands under a picked line and under a mouse: neither wash hides
  // them.
  'bands-picked': (
    AppView.list,
    (t, size) async {
      // The fourth line (a work with a colour) where that many show.
      final lines = byKeyPrefix('line-').hitTestable();
      final n = lines.evaluate().length;
      await pickRow(t, lines.at(n > 3 ? 3 : n - 1));
      await t.pump();
    },
  ),
  'bands-hover': (
    AppView.list,
    (t, size) async {
      final lines = byKeyPrefix('line-').hitTestable();
      final n = lines.evaluate().length;
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(t.getCenter(lines.at(n > 3 ? 3 : n - 1)));
      await t.pumpAndSettle();
    },
  ),
  // The work-time card in the statistics tab, on the example's timer
  // records: a day of the week pressed, the card brought into sight.
  'stats-time': (
    AppView.stats,
    (t, size) async {
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const Key('wt-bars')));
      await t.pumpAndSettle();
      final bars = t.getRect(find.byKey(const Key('wt-bars')));
      // Wednesday: the week's third column.
      await t.tapAt(
        Offset(bars.left + 26 + (bars.width - 26) / 7 * 2.5, bars.center.dy),
      );
      await t.pumpAndSettle();
      await Scrollable.ensureVisible(
        t.element(find.byKey(const Key('work-time'))),
        alignment: 0.02,
      );
      await t.pumpAndSettle();
    },
  ),
  // 표기: digit counts typed in a pill, like the register's cut fields.
  'notation': (
    AppView.settings,
    (t, size) async {
      await t.ensureVisible(find.byKey(const Key('notation-preview')));
      await t.pump();
    },
  ),
  'timeline': (AppView.timeline, (t, size) async {}),
  // Mid-drag: the days slid by part of a day, bars cut at the edges.
  'timeline-slide': (
    AppView.timeline,
    (t, size) async {
      chartView.value = chartView.value.scrolled(2.45);
      await t.pump();
    },
  ),

  // A bundle's row (LO and 原画 of one part): both bars on it, named.
  'bundle-timeline': (AppView.timeline, (t, size) async {}),
  // Zoomed all the way out: the grips stay 16 px, outside short bars.
  'bundle-timeline-zoomout': (
    AppView.timeline,
    (t, size) async {
      chartView.value = const ChartView(days: ChartView.maxDays);
      await t.pump();
    },
  ),

  // Round 3: the date area zoomed out two steps and scrolled a week on.
  'timeline-zoom': (
    AppView.timeline,
    (t, size) async {
      // Two steps out on the zoom, a week on.
      await setView(t, ['zoom-out', 'zoom-out']);
      chartView.value = chartView.value.scrolled(7);
      await t.pump();
    },
  ),
  // Zoomed out to a year: the ruler's labels thinned.
  'timeline-year': (
    AppView.timeline,
    (t, size) async {
      chartView.value = const ChartView(days: 365);
      await t.pump();
    },
  ),
  // The year view (유저 2026-11-30): a band a year, last year folded.
  'year-view': (
    AppView.timeline,
    (t, size) async {
      chartPeriod.value = ChartPeriod.year;
      await t.pump();
    },
  ),
  'year-work': (
    AppView.work,
    (t, size) async {
      chartPeriod.value = ChartPeriod.year;
      await t.pump();
    },
  ),
  // One zoom step in (on a phone the zoom tool sits behind the corner's
  // ⋯, so the step is taken on the shared view).
  'work-zoom': (
    AppView.work,
    (t, size) async {
      chartView.value = chartView.value.stepped(
        t.widget<ChartBoard>(find.byType(ChartBoard)).window.value.shown,
        zoomIn: true,
      );
      await t.pump();
    },
  ),
  // Round 4: holds and deadline rounds — the first line opened with its
  // rounds unfolded; another part on hold; one cut held on its own.
  'holds': (
    AppView.list,
    (t, size) async {
      Folds.cardMore.value = true;
      final lines = byKeyPrefix('line-');
      final extended = find.ancestor(
        of: find.byWidgetPredicate((w) => w is RoundBadge && w.revision == 2),
        matching: lines,
      );
      await t.tap(extended.first);
      await t.pump();
      await t.pump();
    },
  ),
  // Round 5: one cut pulled (引き上げ), shown through the filter, its
  // line opened; then two lines picked to show the bar's 빠짐 button.
  'dropped': (
    AppView.list,
    (t, size) async {
      await setView(t, ['filter-dropped']);
      final lines = byKeyPrefix('line-');
      await t.tap(lines.at(1));
      await t.pump();
      await pickRow(t, lines.at(0));
      await t.pump();
    },
  ),
  // Round 7: a timeline row opened (the list's details, board-wide).
  'timeline-open': (
    AppView.timeline,
    (t, size) async {
      await t.tap(byKeyPrefix('tl-label-').at(1));
      await t.pump();
      await t.pump();
    },
  ),
  // Round 7: a cut on the time bar, its picker open (this cut centred).
  // Round 8: the same cuts at two stages, one line (「LO・原画」).
  'bundle': (AppView.list, (t, size) async {}),
  // …opened: its stages, the first one opened too.
  'bundle-open': (
    AppView.list,
    (t, size) async {
      final bundle = byKeyPrefix('line-bundle:').first;
      await t.ensureVisible(bundle);
      await t.pump();
      await t.tap(bundle);
      await t.pump();
      final id = (t.widget(bundle).key! as ValueKey<String>).value.split(
        ':',
      )[2];
      final stage = byKeyPrefix('line-part:$id:').last;
      await t.ensureVisible(stage);
      await t.pump();
      await t.tap(stage);
      await t.pump();
      await t.pump();
    },
  ),
  // Round 8: a work bar tapped open, its panel beside the board.
  'work-open': (
    AppView.work,
    (t, size) async {
      await t.tap(
        find.descendant(
          of: byKeyPrefix('work-bar-').at(1),
          matching: find.byKey(const Key('bar-tap')),
        ),
        warnIfMissed: false,
      );
      await t.pump();
      await t.pump();
      await t.pump();
    },
  ),
  // Round 9: clients on works; bars in their stage's colour.
  'r9-list': (AppView.list, (t, size) async {}),
  'r9-timeline': (AppView.timeline, (t, size) async {}),
  'r9-timeline-open': (
    AppView.timeline,
    (t, size) async {
      await t.tap(byKeyPrefix('tl-label-').at(1));
      await t.pump();
      await t.pump();
    },
  ),
  'r9-work-open': (
    AppView.work,
    (t, size) async {
      await openBar(t);
      await t.pump();
      await t.pump();
    },
  ),
  // Round 10: rest weekdays (blue), a day off (orange), a holiday
  // (purple: 11/23) and today (red) on the chart backgrounds; one-day
  // bars at half-day grips; nothing picked (no actions).
  'r10-timeline': (AppView.timeline, (t, size) async {}),
  'r10-work': (AppView.work, (t, size) async {}),
  'r10-list': (AppView.list, (t, size) async {}),
  // Round 10: the month view — each month a band, the next under it.
  'r10-month-timeline': (
    AppView.timeline,
    (t, size) async {
      chartPeriod.value = ChartPeriod.month;
      await t.pump();
      await t.pump();
    },
  ),
  'r10-month-work': (
    AppView.work,
    (t, size) async {
      chartPeriod.value = ChartPeriod.month;
      await t.pump();
      await t.pump();
    },
  ),
  'r10-settings': (
    AppView.settings,
    (t, size) async {
      await t.ensureVisible(find.byKey(const Key('holiday-JP')));
      await t.pump();
    },
  ),
  // Round 7: the register screen's top (how many rows the roles take).
  'register-top': (AppView.register, (t, size) async {}),
  // The register screen with an item stage too (유저 2026-11-29): the
  // cut grid, then 「등록할 캐릭터디자인」 lines, the first opened.
  'register-items': (
    AppView.register,
    (t, size) async {
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pump();
        await t.tap(f);
        await t.pump();
      }

      // The roles come in with the reader's first answers.
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      await tap(find.byKey(const Key('role-캐릭터디자인')));
      // The empty line at the end is the next line's field.
      for (final (i, n) in ['리코', '유이', '하루토'].indexed) {
        final add = find.byKey(Key('item-캐릭터디자인-$i-name'));
        await t.ensureVisible(add);
        await t.enterText(add, n);
        await t.pump();
      }
      await tap(find.byKey(const Key('item-캐릭터디자인-0-open')));
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pump();
      await t.ensureVisible(find.byKey(const Key('item-lines-캐릭터디자인')));
      await t.pump();
    },
  ),
  // Round 4: the statistics tab, loaded.
  'stats': (
    AppView.stats,
    (t, size) async {
      await t.pump();
      await t.pump();
    },
  ),
  // Round 3: each language on the list and the settings.
  for (final l in Lang.values)
    if (l != Lang.ko) ...{
      'list-${l.name}': (AppView.list, (t, size) async => appLang.value = l),
      'settings-${l.name}': (
        AppView.settings,
        (t, size) async => appLang.value = l,
      ),
    },

  // ① The filter popover, open over the list.
  // ② The list with two units picked: the pick bar over the timer.
  'two-picked': (
    AppView.list,
    (t, size) async {
      final lines = byKeyPrefix('line-');
      await pickRow(t, lines.at(0));
      await t.pump();
      await pickRow(t, lines.at(1));
      await t.pump();
    },
  ),
  'pick-more': (
    AppView.list,
    (t, size) async {
      await pickRow(t, byKeyPrefix('line-').at(0));
      await t.tap(find.byKey(const Key('pick-more')));
      await t.pump();
    },
  ),
  'add-event': (
    AppView.register,
    (t, size) async {
      await t.tap(find.byKey(const Key('add-event')));
      await t.pump();
    },
  ),
  'add-day-off': (
    AppView.register,
    (t, size) async {
      await t.tap(find.byKey(const Key('add-dayOff')));
      await t.pump();
    },
  ),
  'names': (
    AppView.register,
    (t, size) async {
      await t.tap(find.byKey(const Key('file-menu')));
      await t.pump();
      await t.ensureVisible(find.byKey(const Key('menu-names')));
      await t.tap(find.byKey(const Key('menu-names')));
      await t.pump();
      await t.pump();
    },
  ),
  // The delete confirmation over the list, one line picked.
  'delete-confirm': (
    AppView.list,
    (t, size) async {
      await pickRow(t, byKeyPrefix('line-').at(1));
      await pickDo(t, 'pick-delete');
    },
  ),
  // A document that would not open: one line, details opened.
  'doc-trouble': (
    AppView.list,
    (t, size) async {
      final context = t.element(find.byType(AppShell));
      unawaited(
        showDocumentTrouble(
          context,
          NotADocumentException('일정.anisched', 'not an Anisched document'),
          retry: () async {},
        ),
      );
      await t.pump();
      await t.tap(find.byKey(const Key('doc-trouble-details')));
      await t.pump();
    },
  ),
  // Archived work shown by the filter (one card put away), faded.
  'archived-shown': (
    AppView.list,
    (t, size) async {
      await setView(t, ['filter-archived']);
    },
  ),
  // The edit dialog for one picked bundle.
  'bundle-edit': (
    AppView.list,
    (t, size) async {
      await pickRow(t, byKeyPrefix('line-').at(1));
      await pickDo(t, 'pick-edit');
      await t.pump();
    },
  ),
  // An opened unit's 「+」 and the add-cuts dialog, count 3.
  'add-cuts': (
    AppView.list,
    (t, size) async {
      await t.tap(byKeyPrefix('line-').at(1));
      await t.pump();
      final add = byKeyPrefix('cut-add-').first;
      await Scrollable.ensureVisible(t.element(add), alignment: 0.5);
      await t.pump();
      await t.tap(add);
      await t.pump();
      final first = t.widget<TextField>(find.byKey(const Key('reg-first')));
      final next = int.parse(first.controller!.text);
      await t.enterText(find.byKey(const Key('reg-last')), '${next + 2}');
      await t.pump();
      await t.tap(find.byKey(const Key('cut-add-range')));
      await t.pump();
    },
  ),
  // The client list open: each line's colour, rename and delete.
  'presets': (
    AppView.register,
    (t, size) async {
      await t.tap(find.byKey(const Key('pick-client')));
      await t.pump();
      await t.pump();
    },
  ),
  // Every ruler row on: year, month, days, weekdays, events.
  'ruler-all': (
    AppView.timeline,
    (t, size) async {
      rulerRows.value = (year: true, month: true, weekday: true);
      await t.pump();
    },
  ),
  // The month view: each band's month in its corner.
  'month-corner': (
    AppView.timeline,
    (t, size) async {
      chartPeriod.value = ChartPeriod.month;
      await t.pump();
    },
  ),
  // The stats' detail table, the first client opened down to a cut.
  'stats-table': (
    AppView.stats,
    (t, size) async {
      statsAsTable.value = true;
      await t.pump();
      await t.pump();
      for (var depth = 0; depth < 5; depth++) {
        final rows = byKeyPrefix('stats-row-');
        if (rows.evaluate().length <= depth) break;
        await t.tap(rows.at(depth));
        await t.pump();
      }
    },
  ),
  // ③ The register's list: a range added, a shared pair, one by name,
  // two blocks picked.
  'register-grid': (
    AppView.register,
    (t, size) async {
      await t.tap(find.byKey(const Key('pick-work')));
      await t.pumpAndSettle();
      // The first work, whatever the example's language names it.
      // By its name: on a phone the line's middle is its colour button.
      final line = find.byKey(const Key('pick-option-0'));
      await t.tapAt(t.getRect(line).centerLeft + const Offset(30, 0));
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pump();
        await t.tap(f);
        await t.pump();
      }

      await t.enterText(find.byKey(const Key('reg-first')), '1');
      await t.enterText(find.byKey(const Key('reg-last')), '24');
      await t.pump();
      await tap(find.byKey(const Key('cut-add-range')));
      await t.enterText(find.byKey(const Key('cut-add-name')), 'BANK1');
      await t.pump();
      await tap(find.byKey(const Key('cut-add-one')));
      await tap(find.byKey(const Key('cell-C004')));
      await tap(find.byKey(const Key('cell-C005')));
      await tap(find.byKey(const Key('cut-share')));
      await tap(find.byKey(const Key('cell-C010')));
      await tap(find.byKey(const Key('cell-C011')));
      await t.ensureVisible(find.byKey(const Key('reg-sec-cuts')));
      await t.pump();
    },
  ),
};

void main() {
  final out = Directory('build/captures')..createSync(recursive: true);
  setUpAll(loadFonts);
  final only = Platform.environment['CAPTURE']?.split(',').toSet();

  // Round 8: bars drawn 4× on the chart (today's column included): grips
  // 〈 〉 at the ends, the label between them; short bars by proposal.
  for (final days in [8, 16]) {
    for (final dark in [false, true]) {
      final name = 'bar-zoom-$days${dark ? '-dark' : ''}';
      if (only != null && !only.contains('bar-zoom')) continue;
      testWidgets(name, (t) async {
        const size = Size(420, 300);
        t.view.physicalSize = size * 4;
        t.view.devicePixelRatio = 4;
        addTearDown(t.view.reset);
        final shot = GlobalKey();
        final window = ChartWindow(DateTime(2026, 11, 20), days);
        // (days, opened)
        const rows = [
          (1, true),
          (1, false),
          (2, false),
          (3, false),
          (6, false),
        ];
        await t.pumpWidget(
          RepaintBoundary(
            key: shot,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: dark ? AppTheme.dark() : AppTheme.light(),
              home: Builder(
                builder: (context) => Scaffold(
                  body: ChartBoard(
                    window: FixedWindow(window),
                    today: DateTime(2026, 11, 21, 14),
                    days: const ChartDays(),
                    labelWidth: 56,
                    rowCount: rows.length,
                    label: (context, r) => Center(
                      child: Text(
                        '${rows[r].$1}d${rows[r].$2 ? ' ●' : ''}',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                    bars: (context, r, window) => [
                      ChartBar(
                        window: window,
                        start: DateTime(2026, 11, 21),
                        end: DateTime(2026, 11, 20 + rows[r].$1),
                        color: Theme.of(context).colorScheme.primary,
                        textColor: Colors.white,
                        label: '별빛 정류장 #07 · 원화 · 4 cut',
                        onDates: (a, b) {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pump();
        final boundary =
            shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await t.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 4);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          File('${out.path}/$name.png')
              .writeAsBytesSync(png!.buffer.asUint8List());
        });
      });
    }
  }

  for (final dark in [false, true]) {
    for (final MapEntry(key: base, value: (view, act)) in scenarios.entries) {
      if (only != null && !only.contains(base)) continue;
      final name = dark ? '$base-dark' : base;
      for (final MapEntry(key: label, value: size) in sizes.entries) {
        testWidgets(
          '$name $label',
          (t) => shoot(
            t,
            base: base,
            view: view,
            act: act,
            size: size,
            dark: dark,
            session: frameSession(),
            file: File('${out.path}/$name-$label.png'),
          ),
        );
      }
    }
  }
}

/// One capture: the example document on [view] at [size], [act] played
/// on it, the screen written to [file] at twice its size. [base] names
/// the scenario (some prepare the document by it); [lang] is the
/// screen's language, [prepare] anything more on the document. [blank]
/// starts from an empty document instead; [session] shows a document's
/// name and file menu. [crops]: pieces of the same picture (a button, a
/// panel) by what finds them, each to its own file.
/// A piece cut out of a shot: where [at] is, [out] more around it; [word]:
/// a line's icon and word alone, not the room (and the note) after them;
/// [round]: its corners cut to this radius (a window's, off the dimmed
/// screen behind).
typedef Crop = ({Finder at, EdgeInsets out, bool word, double round});

/// Where a line's first words end: before the first wide blank after them
/// ([r] in the image's own pixels, two to a logical one).
double _wordEnd(ByteData px, int wide, Rect r) {
  int at(int x, int y) => px.getUint32((y * wide + x) * 4);
  final (top, bottom) = (r.top.round() + 1, r.bottom.round() - 1);
  final ground = at(r.right.round() - 2, top);
  var last = -1;
  for (var x = r.left.round(); x < r.right.round(); x++) {
    var ink = false;
    for (var y = top; y < bottom && !ink; y++) {
      ink = at(x, y) != ground;
    }
    if (ink) last = x;
    if (last >= 0 && x - last > 56) return last + 16.0;
  }
  return r.right;
}

Future<void> shoot(
  WidgetTester t, {
  required String base,
  required AppView view,
  required Scenario act,
  required Size size,
  required bool dark,
  required File file,
  Lang lang = Lang.ko,
  void Function(CatalogueStore store)? prepare,
  bool blank = false,
  DocumentSessionBase? session,
  Map<File, Crop> crops = const {},
}) async {
  final shot = await raiseApp(
    t,
    base: base,
    view: view,
    act: act,
    size: size,
    dark: dark,
    lang: lang,
    prepare: prepare,
    blank: blank,
    session: session,
  );
  await t.pump(const Duration(milliseconds: 500));
  final boundary =
      shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    file
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
    final px = crops.values.any((c) => c.word)
        ? await image.toByteData()
        : null;
    for (final MapEntry(key: out, value: crop) in crops.entries) {
      if (crop.at.evaluate().isEmpty) {
        throw StateError('nothing to crop for ${out.path}');
      }
      final r = crop.out
          .inflateRect(t.getRect(crop.at.first))
          .intersect(Offset.zero & size);
      final right = crop.word
          ? _wordEnd(
                  px!,
                  image.width,
                  Rect.fromLTRB(
                    r.left * 2,
                    r.top * 2,
                    r.right * 2,
                    r.bottom * 2,
                  ),
                ) /
                2
          : r.right;
      final w = ((right - r.left) * 2).round();
      final h = (r.height * 2).round();
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      if (crop.round > 0) {
        canvas.clipRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
            Radius.circular(crop.round * 2),
          ),
        );
      }
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(r.left * 2, r.top * 2, w.toDouble(), h.toDouble()),
        Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        Paint(),
      );
      final piece = await recorder.endRecording().toImage(w, h);
      final bytes = await piece.toByteData(format: ui.ImageByteFormat.png);
      out
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(bytes!.buffer.asUint8List());
    }
  });
  debugDisableShadows = true;
}

/// The app as [shoot] shows it, up on the screen with [act] played: the key
/// of the boundary its picture is taken from. [clock] runs it (else it
/// stands at [now]); [over] lays more on the picture (a film's cursor).
Future<GlobalKey> raiseApp(
  WidgetTester t, {
  required String base,
  required AppView view,
  required Scenario act,
  required Size size,
  bool dark = false,
  Lang lang = Lang.ko,
  void Function(CatalogueStore store)? prepare,
  bool blank = false,
  DocumentSessionBase? session,
  DateTime Function()? clock,
  Widget Function(Widget app)? over,
}) async {
  final at = clock ?? () => now;
  chartPeriod.value = ChartPeriod.running;
  statsAsTable.value = false;
  rulerRows.value = defaultRulerRows;
  Folds.cardMore.value = false;
  chartView.value = const ChartView();
  chartPeriod.value = ChartPeriod.running;
  appLang.value = lang;
  addTearDown(() => appLang.value = Lang.ko);
  // A scenario that only switches the language does so up front.
  final langOnly =
      base.contains('-') && Lang.values.any((l) => base.endsWith('-${l.name}'));
  if (langOnly) await act(t, size);
  t.view.physicalSize = size * 2;
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  // The example's timer records where time is what is shown.
  final store = blank
      ? CatalogueStore(openAppDatabase(':memory:'), clock: at)
      : sampleCatalogue(
          now,
          timer: base.startsWith('stats') || base == 'dashboard',
          lang: appLang.value.choice, // the example in the screen's language
        );
  // As the app runs: every write can be undone (↶ ↷ shown).
  UndoHistory.attach(store.db);
  if (base.startsWith('bands')) {
    final works = store.works();
    store
      ..setWorkColor(works[0].id, colorPresets[7].toARGB32())
      ..setWorkColor(works[1].id, colorPresets[1].toARGB32());
  }
  prepare?.call(store);
  if (base == 'holds') prepareHolds(store);
  if (base == 'archived-shown') {
    final g = store.partGroups()[1];
    store.archiveTasks([for (final x in g.tasks) x.id]);
  }
  if (base.startsWith('bundle')) prepareBundles(store);
  if (base.startsWith('r9')) prepareClients(store);
  if (base.startsWith('spans')) prepareSpans(store);
  if (base.startsWith('r10')) {
    // A day off of the user's own next week; Japan's holidays.
    store.addRestDays(
      DateTime(2026, 12, 1),
      end: DateTime(2026, 12, 2),
      title: '여행',
    );
    // A note of no episode on the ruler.
    store.addEvent(date: DateTime(2026, 11, 30), title: '회의');
  }
  if (base == 'dropped') {
    final g = store.partGroups().where((g) => g.tasks.length > 2);
    store.handOff([g.elementAt(1).tasks.first.id]);
  }
  // Real shadows (tests draw them as solid outlines by default).
  debugDisableShadows = false;
  final shot = GlobalKey();
  final lay = over ?? (app) => app;
  await t.pumpWidget(
    RepaintBoundary(
      key: shot,
      child: lay(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: appLang.value.locale,
          supportedLocales: [for (final l in Lang.values) l.locale],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: dark ? AppTheme.dark() : AppTheme.light(),
          scrollBehavior: const AlwaysScrollbarBehavior(),
          home: AppShell(
            initialView: view,
            reader: base.startsWith('stats')
                ? RichStatsReader(store, now)
                : SyncCatalogueReader(store),
            store: store,
            timer: WorkTimerStore(store.db, clock: at),
            session: session,
            picker: const PathPromptPicker(),
            onSample: blank ? (s, at) {} : null,
            clock: at,
          ),
        ),
      ),
    ),
  );
  await t.pump();
  if (!langOnly) await act(t, size);
  return shot;
}

/// Two rounds on one part, a part on hold, one cut held on its own.
/// The example's work titles in the language being shot.
(String, String, String, String, String) get _titles =>
    sampleWords(appLang.value.choice).works;

void prepareSpans(CatalogueStore store) {
  final groups = store.partGroups();
  // Their own plans, instead of the example's.
  store
    ..setPartPlan(
      groups[0].partId!,
      groups[0].stageId,
      start: DateTime(2026, 11, 26),
      end: DateTime(2026, 11, 28, 23, 59),
    )
    ..addPlanSpan(
      groups[0].key,
      DateTime(2026, 12, 2),
      DateTime(2026, 12, 4, 23, 59),
    )
    ..setPartPlan(
      groups[1].partId!,
      groups[1].stageId,
      start: DateTime(2026, 11, 27),
      end: DateTime(2026, 12, 1, 23, 59),
    );
}

void prepareHolds(CatalogueStore store) {
  final parts = [
    for (final g in store.partGroups())
      if (g.kind == GroupKind.part) g,
  ];
  final a = parts[1];
  store.extendDue(
    DueTarget.part(a.partId!, a.stageId),
    a.dueAt!.add(const Duration(days: 3)),
  );
  final b = parts[2];
  store.setPartWaiting(
    b.partId!,
    b.stageId,
    waiting: true,
    reason: 'LO 待ち',
    until: now.add(const Duration(days: 4)),
  );
  store.setTaskWaiting(a.tasks.last.id, waiting: true, reason: '修正待ち');
}

/// 별빛 #07 parts B and C get 原画 after their LO: two bundles.
void prepareBundles(CatalogueStore store) {
  final lo = [
    for (final g in store.partGroups())
      if (g.workTitle == _titles.$1 &&
          g.episodeNumber == '#07' &&
          g.stageName == 'LO')
        g,
  ];
  for (final (i, g) in lo.indexed) {
    // LO from a week back, so its bar shows beside 原画's.
    store.setPartKickoff(
      g.partId!,
      g.stageId,
      DateTime(now.year, now.month, now.day - 8),
    );
    final genga = store.stages(g.workId).firstWhere((s) => s.name == '원화').id;
    store.addTasksForPart(g.partId!, genga);
    store.setPartDue(
      g.partId!,
      genga,
      DateTime(now.year, now.month, now.day + 5 + i * 4, 23, 59),
    );
  }
}

/// Clients on three of the works (round 9's chips) and two events on
/// the first card's episode: one on its bars, one past them. By order,
/// not by name: the example is in the screen's language.
void prepareClients(CatalogueStore store, {List<String>? events}) {
  final a = store.addClient('Studio Asa', color: 0xFFE0843B);
  final b = store.addClient('Studio Kumo', color: 0xFF2E9E6B);
  final groups = store.partGroups();
  final works = {for (final g in groups) g.workTitle: g.workId};
  store.setWorkClient(works[_titles.$1]!, a);
  store.setWorkClient(works[_titles.$2]!, b);
  store.setWorkClient(works[_titles.$4]!, a);
  final first = groups.firstWhere((g) => g.workTitle == _titles.$1);
  final (dub, meeting) = switch (events) {
    [final x, final y, ...] => (x, y),
    _ => ('アフレコ', '打ち合わせ'),
  };
  store.addEvent(
    episodeId: first.episodeId,
    date: now.add(const Duration(days: 2)),
    timeMinutes: 13 * 60,
    title: dub,
  );
  store.addEvent(
    episodeId: first.episodeId,
    date: now.add(const Duration(days: 9)),
    title: meeting,
  );
}

/// A document session for the file menu's capture alone.
class MenuSession implements DocumentSessionBase {
  MenuSession({this.document, this.recents = const []});

  @override
  final DocumentRef? document;
  @override
  bool get dirty => false;
  @override
  final List<RecentDocument> recents;

  @override
  Future<bool> needsReconnect(DocumentRef ref) async =>
      recents.any((r) => r.ref == ref && r.needsReconnect);

  @override
  Object? get lastSaveError => null;

  @override
  bool hasLastWritten(DocumentRef ref) => false;

  @override
  Stream<DocumentChange> get changes => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
