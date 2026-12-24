import 'package:flutter_test/flutter_test.dart';

import '../support/dart_sources.dart';

/// The catalogue's pieces (`lib/src/services/catalogue/`): which piece may
/// ask which, that a read piece writes nothing, that a write goes through
/// the one transaction, that none reads this device's own tables
/// (`local_*`: the stamp of the document does not count them), and that no
/// two pieces answer to one name (the
/// later mixin would silently win).
///
/// The compiler keeps a piece to what its `on` clause names; this map
/// makes a new dependency a decision, not an accident. A piece asks as
/// little as it can: take one off the list before adding one.
const pieces = <String, Set<String>>{
  // ---- reads ----
  'WorkReads': {},
  'CutReads': {},
  'PresetReads': {},
  'PlanReads': {},
  'TaskReads': {'CutReads', 'PlanReads'},
  'DueReads': {},
  'EventReads': {},
  'TimerReads': {},
  'WorkTimeReads': {'EventReads'},
  'PaceReads': {'EventReads', 'TaskReads'},
  'StatsReads': {'TaskReads', 'PaceReads', 'TimerReads'},
  'BoardReads': {'TaskReads', 'PaceReads'},
  'DashboardReads': {
    'TaskReads',
    'PaceReads',
    'StatsReads',
    'TimerReads',
    'EventReads',
  },
  'ArchiveReads': {},
  'DeviceReads': {},
  // ---- writes ----
  'Transactions': {},
  'PlaceWrites': {'Transactions', 'BoardReads'},
  'LaneWrites': {'PlaceWrites'},
  'ScheduleWrites': {'PlaceWrites', 'DueReads'},
  'PlanWrites': {'PlaceWrites'},
  'ArchiveWrites': {'PlaceWrites'},
  'DeleteWrites': {'PlaceWrites', 'WorkReads'},
  'StageWrites': {'Transactions', 'WorkReads'},
  'PresetWrites': {'Transactions', 'PresetReads'},
  'WorkWrites': {'Transactions', 'WorkReads', 'PresetReads', 'StageWrites'},
  'CutWrites': {'Transactions', 'CutReads', 'WorkWrites', 'ArchiveWrites'},
  'TaskWrites': {'ScheduleWrites', 'StageWrites'},
  'StatusWrites': {'Transactions'},
  'WaitingWrites': {'Transactions'},
  'EventWrites': {'Transactions', 'EventReads'},
};

const _base = 'CatalogueDb';
final _mixin = RegExp(r'^mixin (\w+)\s+on ([\w,\s]+?)\s*\{', multiLine: true);

/// The rows change, or a transaction of one's own opens.
final _writes = RegExp(
  r'\b(INSERT (OR \w+ )?INTO|UPDATE [\w$]+( SET\b)?|DELETE FROM|SAVEPOINT|BEGIN)\b'
  r'|\.execute\(|\.prepare\(|\btransaction\(',
);

/// A transaction opened by hand.
final _opens = RegExp(r'SAVEPOINT|\bBEGIN\b|\bCOMMIT\b|ROLLBACK');

/// A public member a mixin declares (at two spaces, not `static`).
final _member = RegExp(
  r'^  (?!static\b|final\b|const\b|late\b|return\b|@)'
  r'(?:[A-Za-z(][^\n=;]*?\s)?(?:get |set )?([a-z]\w*)\s*(?:<T>)?(?=\(|\s=>|\s\{)',
  multiLine: true,
);

/// What is wrong with the pieces of [sources] (paths from the catalogue's
/// folder), one line each.
List<String> faults(
  Map<String, String> sources,
  Map<String, Set<String>> allowed,
) {
  final out = <String>[];
  final seen = <String>{};
  final namedIn = <String, String>{};
  for (final MapEntry(key: file, value: code) in sources.entries) {
    final reads = file.startsWith('reads/');
    if (!reads && !file.startsWith('writes/')) continue;
    if (reads && _writes.hasMatch(code)) {
      out.add('$file: a read piece writes: ${_writes.firstMatch(code)![0]}');
    }
    if (reads && code.contains('writes/')) out.add('$file: asks a write piece');
    if (code.contains('local_')) {
      out.add('$file: reads this device\'s own tables');
    }
    if (file != 'writes/transactions.dart' && _opens.hasMatch(code)) {
      out.add('$file: opens a transaction of its own');
    }
    for (final m in _mixin.allMatches(code)) {
      final name = m[1]!;
      seen.add(name);
      final asks = {for (final a in m[2]!.split(',')) a.trim()}..remove(_base);
      final may = allowed[name];
      if (may == null) {
        out.add('$file: $name is not on the map');
      } else {
        for (final a in asks.difference(may)) {
          out.add('$file: $name asks $a');
        }
        for (final a in may.difference(asks)) {
          out.add('$file: $name no longer asks $a — take it off the map');
        }
      }
      final body = code.substring(m.end, code.indexOf('\n}\n', m.end));
      for (final member in _member.allMatches(body)) {
        final lead = body.substring(0, member.start).trimRight().split('\n');
        if (lead.any((l) => l.trim() == '@override') &&
            lead.reversed
                .takeWhile((l) => l.trim().startsWith('@'))
                .any((l) => l.trim() == '@override')) {
          continue;
        }
        final was = namedIn.putIfAbsent(member[1]!, () => name);
        if (was != name) out.add('$file: ${member[1]} is $was\'s name too');
      }
    }
  }
  for (final gone in allowed.keys.toSet().difference(seen)) {
    out.add('$gone is on the map and nowhere else');
  }
  return out;
}

/// A way round from a piece back to itself in [map], or null.
List<String>? cycleIn(Map<String, Set<String>> map) {
  List<String>? walk(String at, List<String> path) {
    if (path.contains(at)) return [...path.skip(path.indexOf(at)), at];
    for (final next in map[at] ?? const <String>{}) {
      if (walk(next, [...path, at]) case final found?) return found;
    }
    return null;
  }

  for (final p in map.keys) {
    if (walk(p, const []) case final found?) return found;
  }
  return null;
}

void main() {
  test('each piece asks only what the map allows, reads write nothing', () {
    final sources = dartSources('lib/src/services/catalogue');
    expect(faults(sources, pieces), isEmpty);
    // The reading finds the members (a new style would empty it).
    expect(
      _member
          .allMatches(sources['writes/status_writes.dart']!)
          .map((m) => m[1]),
      contains('setStatus'),
    );
  });

  test('no piece asks its way back to itself', () {
    expect(cycleIn(pieces), isNull);
    expect(
      cycleIn({
        'A': {'B'},
        'B': {'C'},
        'C': {'A'},
      }),
      ['A', 'B', 'C', 'A'],
    );
  });

  test('planted ones are caught', () {
    expect(
      faults(
        {
          'reads/a_reads.dart': '''
mixin AReads on CatalogueDb {
  int count() => db.select('SELECT 1 FROM local_changes;').length;
  void touch() => db.execute('DELETE FROM cuts;');
}
''',
          'writes/b_writes.dart': '''
mixin BWrites on CatalogueDb, AReads, CWrites {
  void go() {
    db.execute('SAVEPOINT mine;');
  }
  int count() => 2;
}
''',
          'writes/c_writes.dart': 'mixin CWrites on CatalogueDb {\n}\n',
        },
        {
          'AReads': {},
          'BWrites': {'AReads', 'DReads'},
          'DReads': {},
        },
      ),
      [
        'reads/a_reads.dart: a read piece writes: .execute(',
        'reads/a_reads.dart: reads this device\'s own tables',
        'writes/b_writes.dart: opens a transaction of its own',
        'writes/b_writes.dart: BWrites asks CWrites',
        'writes/b_writes.dart: BWrites no longer asks DReads — take it off '
            'the map',
        'writes/b_writes.dart: count is AReads\'s name too',
        'writes/c_writes.dart: CWrites is not on the map',
        'DReads is on the map and nowhere else',
      ],
    );
  });
}
