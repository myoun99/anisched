// One device of test/time_zone_test.dart's pair, in the time zone of its
// process (`TZ`):
//   dart run test/zones/sync_probe.dart <folder> make
//   dart run test/zones/sync_probe.dart <folder> edit <name> <instant>
//   dart run test/zones/sync_probe.dart <folder> merge <name> <instant> <other>
// `make` writes the document both start from; `edit` opens it, changes it
// at <instant> (ms since the epoch) and saves <name>.anisched; `merge`
// does the same but merges the other's save before its own, and prints
// what came of it as JSON.
import 'dart:convert';
import 'dart:io';

import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/document_codec.dart';
import 'package:anisched/src/services/document_merge.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:anisched/src/services/work_timer.dart';

Future<void> main(List<String> args) async {
  final folder = args[0];
  String at(String name) => '$folder/$name.anisched';
  if (args[1] == 'make') {
    final path = '$folder/make.db';
    final db = openAppDatabase(path);
    final s = CatalogueStore(db, clock: () => DateTime.utc(2026, 12));
    final w = s.createWork('W');
    final lo = s.stages(w).firstWhere((x) => x.name == 'LO').id;
    final cut = s.addCut(s.addEpisode(w, '1'), '1');
    s.addTask(lo, cutId: cut);
    exportDocumentSync(path, at('base'));
    db.close();
    exit(0);
  }

  final name = args[2];
  // As `systemClock` answers: in this device's zone.
  final now = DateTime.fromMillisecondsSinceEpoch(int.parse(args[3]));
  final path = '$folder/$name.db';
  final db = openAppDatabase(path);
  File(at('base')).copySync('$folder/$name-in');
  await prepareImport('$folder/$name-in');
  importDocumentInto(db, '$folder/$name-in');
  final log = UndoHistory.attach(db, clock: () => now)..syncing = true;
  final s = CatalogueStore(db, clock: () => now);
  final task = s.taskRows().single.id;
  s
    ..renameWork(1, name)
    ..setTaskNote(task, name)
    ..setStatus(task, TaskStatus.submitted);
  WorkTimerStore(db, clock: () => now).addInterval(
    start: now.subtract(const Duration(minutes: 30)),
    stop: now,
    taskId: task,
  );
  await Future<void>.value();
  if (args[1] == 'merge') {
    File(at(args[4])).copySync('$folder/theirs');
    await prepareImport('$folder/theirs');
    exportDocumentSync(path, '$folder/mine');
    rebaseOnto(db, remotePath: '$folder/theirs', localPath: '$folder/mine');
    await Future<void>.value();
  }
  log.stamp(
    upTo: log.lastSeq,
    device: (id: name, name: name, platform: 'test'),
    now: now,
  );
  exportDocumentSync(path, at(name));
  Object? one(String sql) => db.select(sql).single.values.first;
  stdout.writeln(
    'RESULT ${jsonEncode({
      'offset': now.timeZoneOffset.inMinutes,
      'title': one('SELECT title FROM works;'),
      'titleAt': one('SELECT changed_at FROM works;'),
      'note': one('SELECT note FROM tasks;'),
      'submittedAt': one('SELECT submitted_at FROM tasks;'),
      'timers': [for (final r in db.select('SELECT started_at, stopped_at FROM work_intervals ORDER BY 1;')) r.values],
      'savedAt': {for (final r in db.select('SELECT id, saved_at FROM devices ORDER BY id;')) r['id'] as String: r['saved_at']},
    })}',
  );
  await log.detach();
  db.close();
  exit(0);
}
