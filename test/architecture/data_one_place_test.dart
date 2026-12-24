import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../support/dart_sources.dart';
import '../support/source_ledger.dart';
import 'one_place_test.dart' as ui show noMoney, rules;

/// One law, one place — the data side (CLAUDE.md 「고치는 방식」; the
/// views' rules are in `one_place_test.dart`). Each rule reads the
/// sources under `lib/` for the thing done by hand outside its [home];
/// what is still there is owed in its ledger with a reason, and a ledger
/// only shrinks.
typedef Rule = ({
  String name,
  RegExp by,
  // The files the rule reads (null: all of `lib/`).
  RegExp? within,
  Set<String> home,
  Map<String, Owed> owed,
  // A line that breaks the rule, and the file it is planted in: the
  // check must catch it.
  String planted,
  String plantedIn,
});

/// Everything but the views.
final _data = RegExp('^src/(core|models|services|controllers|platform)/');

const _migrations =
    'Migrations v16 and v20 keep the reading rule as it was when they '
    'ran: a migration never calls today\'s code';

final rules = <Rule>[
  (
    name:
        'the document\'s writes are heard in one place (documentUpdates: '
        'not this device\'s change log)',
    by: RegExp(r'\.updatesSync\b'),
    within: null,
    // The log's own owner listens to the log.
    home: {'src/services/document_rows.dart', 'src/services/undo_history.dart'},
    owed: {},
    planted: 'store.updatesSync.listen((_) => a = 2);',
    plantedIn: 'src/services/new_session.dart',
  ),
  (
    name:
        'the document\'s tables are listed in one place (tableNames · '
        'localTableNames)',
    by: RegExp("type = 'table'"),
    within: null,
    home: {'src/services/document_rows.dart'},
    owed: {},
    planted: "store.select(\"SELECT name FROM sqlite_master WHERE type = 'table'\");",
    plantedIn: 'src/services/new_codec.dart',
  ),
  (
    name:
        'a number\'s leading zeros are read in one place (storedNumber; '
        'naturalSortKey for labels)',
    by: RegExp(r'\^0[+*]'),
    within: null,
    home: {'src/models/number_style.dart', 'src/models/catalogue.dart'},
    owed: {'src/services/schema.dart': (4, _migrations)},
    planted: "final v = typed.replaceFirst(RegExp('^0+'), '');",
    plantedIn: 'src/ui/new_view.dart',
  ),
  (
    name:
        'a typed value is upper-cased in one place (storedNumber, '
        'storedScene)',
    by: RegExp(r'\.toUpperCase\(\)'),
    within: _data,
    home: {'src/models/number_style.dart'},
    owed: {'src/services/schema.dart': (2, _migrations)},
    planted: 'final scene = typed.trim().toUpperCase();',
    plantedIn: 'src/controllers/new_rule.dart',
  ),
  (
    name:
        'a working day begins in one place (workDayStart · workDayOf · '
        'dayRange)',
    by: RegExp(
      r'Duration\(\s*minutes:\s*[\w.]*[dD]ayStart\w*\s*\)'
      r'|,\s*0,\s*[\w.]*[dD]ayStart\w*,?\s*\)',
    ),
    within: null,
    home: {'src/models/work_day.dart'},
    owed: {},
    planted: 'final from = day.add(Duration(minutes: dayStartMinutes));',
    plantedIn: 'src/services/new_read.dart',
  ),
  (
    name:
        'an instant is stored and read back in one place (msOf · utcOf); a '
        'timer row in one (interval_rows.dart)',
    by: RegExp(
      r'DateTime\.fromMillisecondsSinceEpoch\(|WorkInterval\(\s*id: r\[',
    ),
    within: _data,
    home: {
      'src/services/catalogue/values.dart',
      'src/services/catalogue/interval_rows.dart',
    },
    owed: {
      'src/services/document_session_io.dart': (
        1,
        'The recent-documents list of document.json, a file of this device, '
            'not a column of the document',
      ),
      'src/services/recovery_snapshots_io.dart': (
        1,
        'The time in a snapshot\'s file name, not a column of the document',
      ),
    },
    planted: 'final t = DateTime.fromMillisecondsSinceEpoch(a, isUtc: true);',
    plantedIn: 'src/services/new_read.dart',
  ),
  (
    name:
        'the wall clock is read in one place (systemClock), in the user\'s '
        'zone',
    by: RegExp(r'DateTime\.now\(\)'),
    within: null,
    home: {'src/core/clock.dart'},
    owed: {
      'src/services/document_files_io.dart': (
        1,
        'A number no other temporary file has, not a time',
      ),
      'src/services/schema.dart': (1, _migrations),
      'src/ui/due_button.dart': (
        1,
        'The scope\'s own default, when no ClockScope is above (tests)',
      ),
    },
    planted: 'final today = DateTime.now();',
    plantedIn: 'src/services/new_read.dart',
  ),
  (
    name:
        'an instant becomes the user\'s date in one place (calendarDay; '
        'dateOf for what is a date already)',
    // UTC midnight of a year, month and day read off another value; and
    // that value taken to local time only if it is UTC.
    by: RegExp(
      r'DateTime\.utc\(\s*(\w+)\.year,\s*\1\.month,\s*\1\.day,?\s*\)'
      r'|isUtc\s*\?\s*\w+\.toLocal\(\)',
    ),
    within: null,
    home: {'src/models/work_day.dart'},
    owed: {'src/services/schema.dart': (2, _migrations)},
    planted: 'final d = DateTime.utc(a.year, a.month, a.day);',
    plantedIn: 'src/controllers/new_rule.dart',
  ),
  (
    name: 'days are counted by dates (daysBetween), not by hours over 24',
    // The day the clocks change has 23 or 25 of them.
    by: RegExp(r'\.inHours\s*(~/|/)\s*24'),
    within: null,
    home: {},
    owed: {},
    planted: 'final n = b.difference(a).inHours ~/ 24;',
    plantedIn: 'src/ui/new_view.dart',
  ),
  (
    name: 'a card\'s key is written in one place (cardKey)',
    // Dart interpolating both ends; a LIKE pattern over keys is not one.
    by: RegExp(r"'(part|nopart|items):\$[^':]*:\$"),
    within: null,
    home: {'src/models/card_key.dart'},
    owed: {},
    planted: r"final key = 'part:${a.partId}:${a.stageId}';",
    plantedIn: 'src/controllers/new_rule.dart',
  ),
  (
    name: 'a stored colour is checked in one place (the store\'s _opaque)',
    by: RegExp(r'[<>]=?\s*0xFF(000000|FFFFFF)\b'),
    within: null,
    home: {'src/services/catalogue/writes/work_writes.dart'},
    owed: {},
    planted: 'if (argb < 0xFF000000) throw ArgumentError.value(argb);',
    plantedIn: 'src/ui/new_view.dart',
  ),
  (
    name:
        'tasks are made in one place (register · registerItems, on the '
        'store\'s addTask)',
    by: RegExp(r'INSERT INTO tasks\b|\.addTask\('),
    within: null,
    home: {
      'src/services/catalogue/writes/task_writes.dart',
      'src/controllers/registration.dart',
    },
    owed: {
      'src/services/sample_data.dart': (
        2,
        'The example catalogue: tasks in given states and deadlines, laid '
            'down as data, not registered by the user',
      ),
    },
    planted: 'store.addTask(stage, cutId: cut);',
    plantedIn: 'src/ui/new_view.dart',
  ),
  (
    // `this.end.isBefore(this.start)` is a bar checking itself.
    name: 'whether two bars share days is decided in one place (layoutLanes)',
    by: RegExp(
      r'\.end\.isBefore\(\s*(?!this\.)\w+(\.\w+)*\.start\s*\)'
      r'|\.start\.isAfter\(\s*(?!this\.)\w+(\.\w+)*\.end\s*\)',
    ),
    within: null,
    home: {'src/models/lanes.dart'},
    owed: {},
    planted: 'final clash = !a.end.isBefore(b.start);',
    plantedIn: 'src/ui/new_view.dart',
  ),
  (
    name:
        'the views read through the reader, not on the store (the reads '
        'the reader has)',
    by: RegExp(
      r'\b(store|st)\s*\??\s*\.(restDays|deletionSummary|stageKinds|stages'
      r'|taskRows|workUsesScenes)\b',
    ),
    within: RegExp(r'^(src/ui/|main\.dart)'),
    home: {},
    owed: {},
    planted: 'final rows = store.taskRows(includeDone: true);',
    plantedIn: 'src/ui/new_view.dart',
  ),
  (
    name:
        'what registering would do is asked in two places of PlanActions '
        '(the previews read the store on the main isolate)',
    by: RegExp(r'\b(registrationPreview|unitAddPreview)\('),
    within: RegExp(r'^(src/ui/|main\.dart)'),
    home: {},
    owed: {
      'src/ui/plan_actions.dart': (
        2,
        'Kept on the store, not the reader: register judges by the same '
            'function inside its write, the grid marks its cells in the '
            'frame they are typed, and one episode is read (300 cuts: 6 ms)',
      ),
    },
    planted: 'final plan = unitAddPreview(store, g, names);',
    plantedIn: 'src/ui/new_view.dart',
  ),
];

/// Files of the data side holding words of a language: none are screen
/// words (those live in the views' table) — each is named with what its
/// words are.
const wordsInData = {
  'src/models/catalogue.dart':
      'The stage names a new document is seeded with, kept in the '
      'document from then on (the user renames them)',
  'src/models/holidays.dart':
      'Public holidays by their own names, per country: data of the '
      'calendar, shown as it is',
  'src/models/stage_names.dart':
      'Reading a stage name the user typed (작업/검수자): the words are '
      'what is matched, not shown',
  'src/services/sample_data.dart':
      'The example catalogue\'s titles and names in the five languages '
      '(sampleWords, the one table): a document\'s content, as a user '
      'would have typed it',
  'src/services/schema.dart':
      'Seeds and renames written by past migrations, frozen as they '
      'ran',
};

/// The store's public reads with no counterpart on the reader. The
/// views read through the reader (off the main isolate where there is
/// one); a read is here because nothing outside asks for it or a write
/// asks for it inside its own transaction. (A view reading the store
/// where the reader has the member is the last rule above.)
const readsNotOnReader = {
  'partGroups':
      'The cards the board, the dashboard and the places are made of; no '
      'view asks for them bare',
  'stagePaces': 'The board carries the paces; bare for the store and tests',
  'runningTimer': 'The dashboard carries it; the bar asks WorkTimerStore',
  'revision':
      'total_changes() of the writing connection: the reader\'s own '
      'connection counts differently, so it cannot answer',
  'cutKey': 'Read by register and the unit actions inside their own write',
  'sceneKey': 'Read by register and the unit actions inside their own write',
  'cutKeys':
      'cutKey for many names at once (the style read once), for the same '
      'callers',
  'cutStageNames':
      'Read by the registration preview and register on the store they '
      'then write to',
  'items': 'Read by registerItems inside its own write, to reuse an item',
  'placesHeld': 'The cheap check before a date write; public for its test only',
  'defaultPresetId': 'Asked by the store\'s own createWork and by tests',
  'inUse': 'The pickers\' rows carry it; asked by the store and tests only',
};

/// Names that begin a write: what such a member answers (an id, the
/// rows it made) is not a read.
final _writes = RegExp(
  '^(add|create|set|remove|delete|rename|clear|move|pin|unpin|archive'
  '|restore|extend|edit|update|request|hold|apply|hand|undo|register'
  r'|batch|link|unlink|renumber|follow)(?=[A-Z]|$)',
);

/// The public members of class or mixin [name] in [code] (comments
/// blanked): each with the text before its name — its return type.
/// `@protected` ones are the pieces' own.
Map<String, String> publicMembers(String code, String name) {
  code = code.replaceAll(RegExp(r'@protected\s+'), 'static ');
  final from = code.indexOf(RegExp('(class|mixin) $name\\b'));
  if (from < 0) return const {};
  final body = code.substring(from, code.indexOf('\n}\n', from));
  final member = RegExp(
    r'^  (?!static\b|final\b|const\b|late\b|var\b|@|factory\b)'
    r'(?:([A-Za-z(][^\n=;]*?)\s+)?(?:get\s+)?([a-z]\w*)\s*(?=[(<]|=>|\{)',
    multiLine: true,
  );
  final out = <String, String>{};
  for (final m in member.allMatches(body)) {
    final member = m[2]!;
    if (member.startsWith('_')) continue;
    // A name on a line of its own: the type is the line before.
    final type =
        m[1] ?? body.substring(0, m.start).trimRight().split('\n').last.trim();
    out.putIfAbsent(member, () => type);
  }
  return out;
}

/// The store's public members: its own and its pieces'.
Map<String, String> storeMembers(Map<String, String> sources) => {
  for (final MapEntry(key: file, value: code) in sources.entries)
    if (file == 'src/services/catalogue_store.dart' ||
        file.startsWith('src/services/catalogue/'))
      for (final m in RegExp(
        r'^(?:abstract class|class|mixin) (Catalogue\w+|\w+(?=\s+on ))',
        multiLine: true,
      ).allMatches(code))
        ...publicMembers(code, m[1]!),
};

/// The store's reads the reader has no member for.
Set<String> readsMissing(Map<String, String> store, String reader) {
  final asked = publicMembers(reader, 'CatalogueReader').keys.toSet();
  return {
    for (final MapEntry(key: name, value: type) in store.entries)
      if (!type.startsWith('void') &&
          !_writes.hasMatch(name) &&
          !asked.contains(name))
        name,
  };
}

Map<String, String> _in(Map<String, String> sources, RegExp? within) => {
  for (final e in sources.entries)
    if (within == null || within.hasMatch(e.key)) e.key: e.value,
};

void main() {
  final sources = dartSources('lib');

  /// A tree with one file, [code] in it four times: three written about
  /// (comments), one done.
  Map<String, String> plantedTree(String file, String code) {
    final root = Directory.systemTemp.createTempSync('data_one_place');
    addTearDown(() => root.deleteSync(recursive: true));
    File('${root.path}/$file')
      ..createSync(recursive: true)
      ..writeAsStringSync('''
// $code — written about, not done
/// $code
const a = 1; /* $code */
void f(dynamic a, dynamic b, dynamic day, dynamic typed, dynamic store) {
  $code
}
''');
    return dartSources(root.path);
  }

  for (final rule in rules) {
    test(rule.name, () {
      expectCountsMatchLedger(
        countIn(_in(sources, rule.within), rule.by, home: rule.home),
        rule.owed,
        rule: rule.name,
      );
      for (final file in rule.home) {
        expect(sources, contains(file), reason: 'the home is gone: $file');
        expect(
          rule.by.hasMatch(sources[file]!),
          isTrue,
          reason: 'the home no longer does it: $file — is the pattern stale?',
        );
      }
    });

    test('${rule.name} — a planted one is caught', () {
      final found = countIn(
        _in(plantedTree(rule.plantedIn, rule.planted), rule.within),
        rule.by,
        home: rule.home,
      );
      expect(found, {rule.plantedIn: 1});
      expect(
        () => expectCountsMatchLedger(found, rule.owed, rule: rule.name),
        throwsA(isA<TestFailure>()),
      );
    });
  }

  // 유저 2026-12-01: no pay in the app (v28) — the views' rule, over the
  // data side too: nothing there to show, nothing to keep.
  test('no money in the data side either', () {
    expectCountsMatchLedger(
      countIn(_in(sources, _data), ui.noMoney),
      const {},
      rule: 'no rate, pay, currency or rounding outside lib/src/ui',
    );
  });

  test('no money in the data side — a planted one is caught', () {
    final found = countIn(
      _in(
        plantedTree('src/services/new_read.dart', 'final p = row.pay;'),
        _data,
      ),
      ui.noMoney,
    );
    expect(found, {'src/services/new_read.dart': 1});
  });

  group('words of a language on the data side are the document\'s, each '
      'file named', () {
    // The views' rule knows a word of a language when it sees one.
    final words = ui.rules.singleWhere((r) => r.name.contains('screen words'));
    Set<String> withWords(Map<String, String> tree) =>
        countIn(_in(tree, _data), words.by).keys.toSet();

    test('the files', () {
      expectSetMatchesLedger(
        withWords(sources),
        wordsInData,
        rule: 'words of a language on the data side',
      );
      // The views' rule leaves exactly these to this one.
      expect(
        words.home.where(_data.hasMatch).toSet(),
        wordsInData.keys.toSet(),
      );
    });

    test('a planted one is caught', () {
      final found = withWords(
        plantedTree('src/models/new_model.dart', "final label = '저장';"),
      );
      expect(found, {'src/models/new_model.dart'});
      expect(
        () => expectSetMatchesLedger(found, wordsInData, rule: 'words'),
        throwsA(isA<TestFailure>()),
      );
    });
  });

  group('every read of the store has its reader, or says why not', () {
    test('the reads', () {
      final store = storeMembers(sources);
      final reader = sources['src/services/catalogue_reader.dart']!;
      // The reading finds the classes (a rename would empty it).
      expect(store.length, greaterThan(120));
      expect(publicMembers(reader, 'CatalogueReader').length, greaterThan(30));
      expectSetMatchesLedger(
        readsMissing(store, reader),
        readsNotOnReader,
        rule: 'a read of the store without a reader',
      );
    });

    test('a planted one is caught; a write and a read with its reader are '
        'not', () {
      const store = '''
class CatalogueStore {
  final int db = 0;
  List<int> newRead({int? workId}) => const [];
  ({int id, String label})
  newRecordRead(int id) {
    return (id: id, label: '');
  }
  bool get newFlag => true;
  List<int> works() => const [];
  int addThing(String name) => 1;
  void setThing(int id) {}
  List<int> _private() => const [];
  static int helper() => 0;
  @protected
  List<int> amongPieces() => const [];
}
''';
      const reader = '''
abstract class CatalogueReader {
  Future<List<int>> works();
  void close();
}
''';
      final found = readsMissing(
        storeMembers({'src/services/catalogue_store.dart': store}),
        reader,
      );
      expect(found, {'newRead', 'newRecordRead', 'newFlag'});
      expect(
        () => expectSetMatchesLedger(found, readsNotOnReader, rule: 'reads'),
        throwsA(isA<TestFailure>()),
      );
    });
  });
}
