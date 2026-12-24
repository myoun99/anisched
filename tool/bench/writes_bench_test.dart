// The writes the screens make, timed as the app makes them: with the undo
// history listening and the background reader asked for the board after
// each. Not part of `flutter test`; run it with
//   flutter test tool/bench/writes_bench_test.dart
// `write` is how long the main isolate is held, `to board` until the
// reader has answered. Medians, in milliseconds. (Timing a write by
// itself, over and over, hides what the history does between two: that is
// how a new document's drags went unseen at 300 ms.)

import 'dart:io';

import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime(2026, 11, 27, 14);
const runs = 11;

void main() {
  // 800 cards of 25 cuts. All in hand is the worst there is; 40 with the
  // rest handed in is nearer to a year's use.
  for (final open in [800, 40]) {
    for (final saved in [true, false]) {
      final what = '$open open cards, ${saved ? 'saved' : 'new'} document';
      test(what, () async {
        final dir = Directory.systemTemp.createTempSync('writes');
        final path = '${dir.path}/app.db';
        final db = openAppDatabase(path);
        final store = CatalogueStore(db, clock: () => now);
        store.batch(() => _fill(store, open));
        final log = UndoHistory.attach(db)..syncing = saved;
        final reader = await BackgroundCatalogueReader.open(
          path,
          writer: db,
          clock: () => now,
        );
        await reader.board();
        final planned = store
            .partGroups()
            .where((g) => g.planSpans.isNotEmpty)
            .toList();
        final span = planned.first.planSpans.single.id;
        final cuts = planned[1].tasks;
        final free = store.board().unplaced;
        final lines = <String>[];
        Future<void> bench(String name, void Function(int i) write) async {
          final writes = <int>[];
          final answers = <int>[];
          for (var i = 0; i < runs; i++) {
            final w = Stopwatch()..start();
            write(i);
            writes.add(w.elapsedMicroseconds);
            await reader.board();
            answers.add(w.elapsedMicroseconds);
          }
          writes.sort();
          answers.sort();
          String ms(int us) => (us / 1000).toStringAsFixed(1);
          lines.add(
            '| $name | ${ms(writes[runs ~/ 2])} | ${ms(answers[runs ~/ 2])} |',
          );
        }

        DateTime day(int d) => DateTime(2026, 12, d);
        await bench(
          'move a bar',
          (i) => store.updatePlanSpan(span, day(1 + i), day(4 + i)),
        );
        await bench(
          'drag its end',
          (i) => store.updatePlanSpan(span, day(1), day(4 + i)),
        );
        await bench(
          'to another lane',
          (i) => store.pinLane('span:$span', i % 2),
        );
        await bench('put in the plan', (i) => store.placeInPlan([free[i]]));
        await bench(
          'a cut done',
          (i) => store.setStatus(cuts[i].id, TaskStatus.submitted),
        );
        await bench(
          'a cut undone',
          (i) => store.setStatus(cuts[i].id, TaskStatus.inProgress),
        );
        final rest = store.board().unplaced;
        final all = Stopwatch()..start();
        store.placeInPlan(rest);
        lines.add(
          '| put all ${rest.length} in the plan | ${all.elapsedMilliseconds} '
          '| |',
        );
        // ignore: avoid_print
        print(
          [
            '| $what | write | to board |',
            '|---|---:|---:|',
            ...lines,
          ].join('\n'),
        );
        await reader.close();
        await log.detach();
        db.close();
        dir.deleteSync(recursive: true);
      }, timeout: const Timeout(Duration(minutes: 5)));
    }
  }
}

/// 20 works × 5 episodes × 4 parts × 25 cuts, LO and 원화 on each: 20,000
/// tasks, [open] of the 800 cards in hand and half of those planned.
void _fill(CatalogueStore store, int open) {
  final inHand = <String>[];
  var n = 0;
  for (var w = 0; w < 20; w++) {
    final work = store.createWork('W$w');
    final stages = [
      for (final s in store.stages(work))
        if (s.name == 'LO' || s.name == '원화') s.id,
    ];
    for (var e = 0; e < 5; e++) {
      final episode = store.addEpisode(work, '${e + 1}');
      for (var p = 0; p < 4; p++) {
        final part = store.addPart(episode, 'P$p');
        final cuts = store.addCuts(episode, [
          for (var c = 1; c <= 25; c++) '${p * 25 + c}',
        ], partId: part).added;
        for (final stage in stages) {
          final tasks = [for (final c in cuts) store.addTask(stage, cutId: c)];
          store.setPartDue(
            part,
            stage,
            now.add(Duration(days: 5 + (w * 3 + e + p) % 60)),
          );
          if (n++ % (800 ~/ open) == 0) {
            inHand.add('part:$part:$stage');
          } else {
            store.setStatusMany(tasks, TaskStatus.submitted);
          }
        }
      }
    }
  }
  for (final (i, card) in inHand.indexed) {
    if (i.isOdd) continue;
    final from = DateTime(2026, 11, 27 + i % 50);
    store.addPlanSpan(card, from, from.add(const Duration(days: 3)));
  }
}
