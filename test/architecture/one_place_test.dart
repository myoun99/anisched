import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../support/dart_sources.dart';
import '../support/source_ledger.dart';

/// One law, one place (CLAUDE.md 「고치는 방식」): what has been made
/// the one place for something stays the only one. Each rule reads the
/// sources under `lib/` for the thing done by hand outside its [home];
/// what is still there is owed in its ledger, with a reason, and a
/// ledger only shrinks.
typedef Rule = ({
  String name,
  RegExp by,
  Set<String> home,
  Map<String, Owed> owed,
  // A line that breaks the rule: the check must catch it.
  String planted,
});

final rules = <Rule>[
  (
    name: 'the app\'s keys are heard in one place (AppKeys)',
    by: RegExp(
      r'\b(Shortcuts|CallbackShortcuts|KeyboardListener|RawKeyboardListener)\('
      r'|\.addHandler\(|\bonKeyEvent:|\bonKey:',
    ),
    home: {'src/ui/undo.dart'},
    owed: {
      'src/ui/views/chart_controls.dart': (
        1,
        'Space held to pan the chart: a key being down, not a key that '
            'runs an action',
      ),
      'src/ui/views/settings_view.dart': (
        1,
        'The settings row that waits for the next key combination to keep '
            'it (keyChooser tells AppKeys)',
      ),
    },
    planted: 'Shortcuts(shortcuts: {}, child: x)',
  ),
  (
    name: 'lengths of time are worded in one place (unitsText)',
    by: RegExp(r'\bS\.len[A-Z]\w*'),
    home: {'src/ui/format.dart', 'src/ui/text/strings.dart'},
    owed: {},
    planted: r"Text('$h ${S.lenHours.t}')",
  ),
  (
    name: 'colours are picked in one place (ColorPickButton)',
    by: RegExp(r'\bcolorPresets\b|\b(showColorWheel|ColorWheel|WheelShape)\('),
    home: {'src/ui/color_pick.dart', 'src/ui/palette.dart'},
    owed: {},
    planted: 'for (final c in colorPresets) Swatch(c)',
  ),
  (
    name: 'a day is picked in one place (pickDay)',
    by: RegExp(
      r'\b(showDatePicker|showDateRangePicker|showInstantDatePicker'
      r'|DatePickerDialog|CalendarDatePicker)\(',
    ),
    home: {'src/ui/due_button.dart', 'src/ui/instant.dart'},
    owed: {},
    planted: 'await showDatePicker(context: context)',
  ),
  (
    name: 'a time of day is picked in one place (pickTime)',
    by: RegExp(r'\b(showTimePicker|TimePickerDialog)\('),
    home: {'src/ui/due_button.dart'},
    owed: {},
    planted: 'await showTimePicker(context: context)',
  ),
  (
    name: 'one of a few is chosen with SegmentGroup, not a Material chooser',
    by: RegExp(
      r'\b(SegmentedButton|ToggleButtons|DropdownButton|DropdownMenu'
      r'|DropdownButtonFormField)\b\s*[<(]',
    ),
    home: {},
    owed: {},
    planted: 'SegmentedButton<int>(segments: const [])',
  ),
  (
    name: 'now comes from the clock given (ClockScope, an injected clock)',
    by: RegExp(r'\bDateTime\.now\(\)'),
    home: {'src/core/clock.dart'},
    owed: {
      'src/ui/due_button.dart': (
        1,
        'ClockScope.nowOf itself: the wall clock when no scope is above',
      ),
      'src/services/document_files_io.dart': (
        1,
        'A unique temp file name while saving, not a time anyone reads',
      ),
      'src/services/schema.dart': (
        1,
        'Migration v12 stamps the revisions it makes with when it ran: '
            'migrate() is given no clock, and nothing shows the stamp',
      ),
    },
    planted: 'final now = DateTime.now();',
  ),
  (
    name:
        'menus and dialogs open through instant.dart (at once, no fade): '
        'AppMenu · showAppMenu · showInstantDialog',
    by: RegExp(
      r'\b(showDialog|showMenu|showModalBottomSheet|showGeneralDialog)\b\s*[<(]'
      r'|\bPopupMenuButton\b|\bMenuAnchor\(',
    ),
    home: {'src/ui/instant.dart'},
    owed: {},
    planted: 'PopupMenuButton<int>(itemBuilder: (_) => [])',
  ),
  (
    name:
        'which bars overlap and which overflow is judged in one place '
        '(models/lanes.dart; the work chart draws ahead by calling it)',
    by: RegExp(r'\b(layoutLanes|settledPins|LaneLayout)\('),
    home: {
      'src/models/lanes.dart',
      'src/services/catalogue/reads/board_reads.dart',
      'src/services/catalogue/writes/place_writes.dart',
      'src/ui/views/work_view.dart',
    },
    owed: {},
    planted: 'final l = layoutLanes(spans, 2)',
  ),
  (
    name:
        'when a cut was handed in is written in two places: setStatus '
        '(stamped) and setHandedInDay (corrected)',
    by: RegExp(
      r'UPDATE\s+(tasks|retakes|\$\w+)\s+SET\b[^;]*?\bsubmitted_at\s*=',
    ),
    home: {},
    // Counted exactly: a third writer in the store breaks the count.
    owed: {
      'src/services/catalogue/writes/status_writes.dart': (
        3,
        '_setOneStatus stamps the first hand-in and a retake take; '
            '_setOneHandedIn corrects either (one UPDATE on its table)',
      ),
      'src/services/schema.dart': (
        2,
        'Migrations of old documents: done tasks given the submitted '
            'status and a hand-in time once',
      ),
    },
    planted: "db.execute('UPDATE tasks SET submitted_at = ? WHERE id = ?')",
  ),
  (
    name:
        'the document is changed through PlanActions, one write a time '
        '(the views and the shell only call its actions)',
    by: RegExp(
      r'\b_?data\b\s*(\.\.?\s*\w+\([^;]*\)\s*)?\.\.?\s*write\b|\.batch\(',
    ),
    home: {
      'src/ui/plan_actions.dart',
      'src/controllers/catalogue_controller.dart',
      'src/controllers/registration.dart',
      'src/services/catalogue_store.dart',
      'src/services/sample_data.dart',
    },
    owed: {},
    planted: 'data.write((s) => s.addLane())',
  ),
  (
    name:
        'the cards are read in one place (CatalogueController.load), and '
        'the filter applied in one (CatalogueController.visible)',
    by: RegExp(r'\b_?reader\b\s*[!?]?\s*\.\s*board\(|\bfilter\.matches\('),
    home: {'src/controllers/catalogue_controller.dart'},
    owed: {},
    planted: 'reader.board(includeDone: true)',
  ),
  (
    name:
        'the timer is run and its cut chosen in one place (TimerCut: the '
        'pill, its window and the cut chips call it)',
    by: RegExp(
      r'\b_?timer\s*[!?]?\s*\.\s*(toggle|start|stop|selectionChanged)\('
      r'|\bsetTimerTarget\(',
    ),
    home: {
      'src/controllers/timer_cut.dart',
      'src/services/catalogue_store.dart',
    },
    owed: {},
    planted: 'timer.toggle(taskId: 1)',
  ),
  (
    name:
        'the document is saved, opened and made anew in one place '
        '(DocumentMenu: the save button, the menu and the keys call it)',
    by: RegExp(
      r'\bsession\s*[!?]?\s*\.\s*'
      r'(save|saveAs|saveAsPlaced|openDocument|startUntitled)\b',
    ),
    home: {'src/ui/document_menu.dart'},
    owed: {},
    planted: 'await session.save(force: true)',
  ),
  (
    name:
        'the screen is framed in one place (AppFrame: tabs, head, what '
        'opens beside them); a window is AppWindow',
    by: RegExp(r'\bScaffold\(|\bbottomNavigationBar:'),
    home: {'src/ui/frame.dart'},
    owed: {},
    planted: 'Scaffold(body: x)',
  ),
  (
    name:
        'the charts\' days, span and ruler are set up in one '
        'place (ChartFrame)',
    by: RegExp(
      r'\b(RunningWindow|FixedWindow|PeriodStack|PeriodRuler|PeriodCorner'
      r'|ChartViewport)\((?!\{|this\.)',
    ),
    home: {'src/ui/views/chart_frame.dart'},
    owed: {
      'src/ui/views/chart_days.dart': (
        1,
        'ChartHeader draws one window at a time and hands it to its day '
            'layers as a still one',
      ),
    },
    planted: 'final w = RunningWindow(now, size)',
  ),
  (
    name:
        'where and how long a card is planned by itself is decided in one '
        'place (placeInPlan, by models/auto_plan.dart)',
    by: RegExp(r'\b(autoPlan|daysNeeded)\('),
    home: {
      'src/models/auto_plan.dart',
      'src/services/catalogue/writes/plan_writes.dart',
    },
    owed: {
      'src/ui/views/work_view.dart': (
        1,
        'A card dropped by hand keeps the day and lane it was dropped on; '
            'its length alone is the rule\'s',
      ),
    },
    planted: 'final p = autoPlan(today: now, days: 3);',
  ),
  (
    name:
        'a date is not taken through the time zone (dateOf); chartDay is for '
        'instants, on their way into a chart',
    by: RegExp(
      r'\bchartDay\(\s*(DateTime\(|dateOf\(|(\w+\.)*(day|date|from|to)\s*\))',
    ),
    home: {},
    owed: {},
    planted: 'final at = chartDay(e.date);',
  ),
  (
    name:
        'which days carry a number (and a weekday) is judged in one place '
        '(DayLabels: one ladder, hung on each month\'s 1st)',
    by: RegExp(
      r'%\s*\w*[sS]tep\b'
      r'|\b\w*([sS]teps|[lL]adder)\s*=\s*\[\s*1\s*,'
      r'|\bstep\s*==\s*1\b',
    ),
    home: {'src/ui/views/chart_days.dart'},
    owed: {},
    planted: 'if (i % step == 0) label(i)',
  ),
  (
    name:
        'a work\'s or a client\'s colour is read and drawn in one place '
        '(palette · ColorBand/ColorChip · ColorPickButton)',
    by: RegExp(
      r'\b(workColorOf|clientColorOf|ownColor)\('
      r'|\.(workColor|clientColor)\b'
      r'|\bColor\((?!0x)[A-Za-z_]',
    ),
    home: {
      'src/ui/palette.dart',
      'src/ui/client_chip.dart',
      'src/ui/color_pick.dart',
      // The document's own fields and sums of them (data lane).
      'src/models/task_rows.dart',
      'src/models/stats.dart',
      'src/models/work_time.dart',
      'src/services/catalogue/reads/stats_reads.dart',
      'src/services/catalogue/reads/work_time_reads.dart',
    },
    owed: {
      'src/ui/views/work_time_card.dart': (
        6,
        'workKeyColor, the card\'s one function from a key to its colour, '
            'and the day list handing a stretch\'s colour to its row',
      ),
      'src/ui/part_line.dart': (
        2,
        'The list line hands its work\'s colour to ColorBand (one read)',
      ),
      'src/ui/views/timeline_view.dart': (
        2,
        'The schedule label hands its work\'s colour to ColorBand (one read)',
      ),
      'src/ui/views/stats_view.dart': (
        2,
        'The works table hands a work\'s colour to ColorChip (one read)',
      ),
      'src/ui/catalogue_lists.dart': (
        2,
        'The lists of what is registered give each line its colour for '
            'ColorPickButton',
      ),
    },
    planted: 'Container(color: Color(argb))',
  ),
  (
    // ・ (U+30FB) is a separator, not a word.
    name: 'screen words live in the language table (S), not in the code',
    by: RegExp('[぀-ヺー-ヿ㐀-鿿가-힣]+'),
    home: {
      'src/ui/text/strings.dart',
      // Not screen text of the UI's making: names kept in the document
      // and their seeds (data lane).
      'src/models/catalogue.dart',
      'src/models/holidays.dart',
      'src/models/stage_names.dart',
      'src/services/sample_data.dart',
      'src/services/schema.dart',
    },
    owed: {
      'src/ui/views/settings_view.dart': (
        3,
        'Each language named in itself (日本 · 한국 · 中文): the same in '
            'every language, so not a row of the table',
      ),
    },
    planted: "Text('저장')",
  ),
  (
    name:
        'a list of names is edited a line each in one place (NameLines): '
        'no other list of text fields',
    by: RegExp(r'<TextEditingController>\s*[\[{]|List<TextEditingController>'),
    home: {'src/ui/name_lines.dart'},
    owed: {},
    planted: 'final _fields = <TextEditingController>[];',
  ),
  (
    // 유저 2026-12-25: a preview stayed after its drag was gone.
    name:
        'what a drag would do shows through one place (DragPreview), which '
        'takes it away with its owner',
    by: RegExp(r'ValueNotifier<ChartDrag\b'),
    home: {},
    owed: {},
    planted: 'final _drag = ValueNotifier<ChartDrag?>(null);',
  ),
  (
    // 유저 2026-12-25: done work is not faded, it carries a mark.
    name:
        'what is done is marked in one place (DoneMark), and never by '
        'fading it',
    by: RegExp(
      r'Icons\.check,\s*size:|\bopacity:[^,\n]*\b(done|isHanded|submitted)\b',
    ),
    home: {'src/ui/widgets.dart'},
    owed: {},
    planted: 'Opacity(opacity: g.done ? 0.35 : 1)',
  ),
  (
    // 유저 2026-12-06: done work shows on both charts the same way.
    name:
        'what is drawn faded is judged in one place (PartGroup.faded): '
        'the list line and both charts\' bars',
    by: RegExp(
      r'waiting\s*>\s*0\s*&&\s*\w+\.inHand\s*==\s*0'
      r'|\bfaded:\s*[^,\n]*\b(isOpen|isHanded|archived|handedOff)\b',
    ),
    home: {'src/models/task_rows.dart'},
    owed: {},
    planted: 'ChartBar(faded: !g.status.isOpen)',
  ),
  (
    name:
        'the charts lay out the groups the shared filter shows (board): '
        'no second read of the cards for the lanes',
    by: RegExp(r'\b_?(layoutOf|laid)\(\s*[^,]*partGroups\('),
    home: {},
    owed: {},
    planted: 'layoutOf(plain ? groups : partGroups(), basis)',
  ),
];

// 유저 2026-12-01: the app keeps schedules, not money — no rate,
// pay, currency or rounding on any screen (the data goes in v28).
final noMoney = RegExp(
  r'\.(pay|earned|perHour|hourly|currency|unpriced|defaultRateUnit|'
  r'ownRounding|secondsRounding|retakePay)\b'
  r'|\b(monthlyTotals|MonthlyTotals|formatMoney|payFor|setEpisodeRate|'
  'setTaskRate|episodeRates|workSettings|WorkSettings|setWorkCurrency|'
  'setWorkDefaultRateUnit|setWorkRounding|setClientClosingDay|closingDay|'
  r'Rate|RateUnit|SecondsRounding|Money)\b',
);

void main() {
  final sources = dartSources('lib');

  for (final rule in rules) {
    test(rule.name, () {
      expectCountsMatchLedger(
        countIn(sources, rule.by, home: rule.home),
        rule.owed,
        rule: rule.name,
      );
      for (final file in rule.home) {
        expect(sources, contains(file), reason: 'the home is gone: $file');
      }
    });

    test('${rule.name} — a planted one is caught', () {
      final root = Directory.systemTemp.createTempSync('one_place');
      addTearDown(() => root.deleteSync(recursive: true));
      File('${root.path}/src/ui/new_view.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync('''
// ${rule.planted} — written about, not done
/// ${rule.planted}
final a = 1; /* ${rule.planted} */
final b = ${rule.planted};
''');
      final found = countIn(dartSources(root.path), rule.by, home: rule.home);
      expect(found, {'src/ui/new_view.dart': 1});
      expect(
        () => expectCountsMatchLedger(found, rule.owed, rule: rule.name),
        throwsA(isA<TestFailure>()),
      );
    });
  }

  Map<String, String> ui(Map<String, String> all) => {
    for (final e in all.entries)
      if (e.key.startsWith('src/ui/')) e.key: e.value,
  };
  test('no money on any screen', () {
    expectCountsMatchLedger(
      countIn(ui(sources), noMoney),
      const {},
      rule: 'no rate, pay, currency or rounding in lib/src/ui',
    );
  });
  test('no money on any screen — a planted one is caught', () {
    expect(
      countIn(
        ui({'src/ui/x.dart': 'final a = g.pay; final b = Rate(1);'}),
        noMoney,
      ),
      {'src/ui/x.dart': 2},
    );
    expect(
      countIn(
        ui({
          'src/ui/x.dart': withoutComments('// g.pay\nfinal r = t.retakeRate;'),
        }),
        noMoney,
      ),
      const <String, int>{},
      reason: 'not in comments; retakeRate is not money',
    );
  });

  group('the ledger', () {
    const why = 'a reason long enough to say something';
    const rule = 'rule';
    test('more than owed fails; fewer fails too (it only shrinks)', () {
      expectCountsMatchLedger({'a.dart': 2}, {'a.dart': (2, why)}, rule: rule);
      for (final found in [
        {'a.dart': 3},
        {'a.dart': 1},
        <String, int>{},
        {'a.dart': 2, 'b.dart': 1},
      ]) {
        expect(
          () =>
              expectCountsMatchLedger(found, {'a.dart': (2, why)}, rule: rule),
          throwsA(isA<TestFailure>()),
          reason: '$found',
        );
      }
    });

    test('an exception without a real reason fails', () {
      expect(
        () => expectCountsMatchLedger(
          {'a.dart': 1},
          {'a.dart': (1, 'because')},
          rule: rule,
        ),
        throwsA(isA<TestFailure>()),
      );
      expect(
        () => expectSetMatchesLedger({'a'}, {'a': 'legacy'}, rule: rule),
        throwsA(isA<TestFailure>()),
      );
    });

    test('a set: new ones and gone ones both fail', () {
      expectSetMatchesLedger({'a'}, {'a': why}, rule: rule);
      for (final found in [
        {'a', 'b'},
        <String>{},
      ]) {
        expect(
          () => expectSetMatchesLedger(found, {'a': why}, rule: rule),
          throwsA(isA<TestFailure>()),
        );
      }
    });
  });

  test('comments are blanked, strings and line numbers kept', () {
    expect(
      withoutComments('''
a = 'http://x'; // gone
/* gone /* nested */ still gone */ b = "// kept";
/// gone
c = r'\\' ; // gone
d = \'\'\'
// kept
\'\'\';'''),
      '''
a = 'http://x'; 
 b = "// kept";

c = r'\\' ; 
d = \'\'\'
// kept
\'\'\';''',
    );
  });
}
