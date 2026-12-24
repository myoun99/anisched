import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/models/lanes.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/store_reads.dart';

/// 유저 2026-12-01: on the work chart, a bar adjusted (moved, stretched)
/// onto another bar of its lane goes to the overflow rows — no two bars
/// share days in a lane — and stays there until it is dragged back.
void main() {
  late AppDatabase db;
  late CatalogueStore store;
  late int lo;
  late int episode;
  final cards = <String, String>{}; // part label → card key
  final spans = <String, int>{}; // part label → its plan span

  DateTime d(int day) => DateTime(2026, 12, day);

  /// A part with one cut on LO; its card key.
  String card(String label) {
    final p = store.addPart(episode, label);
    store
      ..addCut(episode, 'C$label', partId: p)
      ..addTasksForPart(p, lo);
    return cards[label] = 'part:$p:$lo';
  }

  /// A part whose plan is one span on [lane].
  void planned(String label, int start, int end, int lane) => spans[label] =
      store.addPlanSpan(card(label), d(start), d(end), lane: lane);

  LaneLayout layout() => store.calendarLayout().layout;

  /// Each planned part: its lane, `over` on the overflow rows, or `gone`
  /// with no bar (handed in).
  Map<String, Object> where() {
    final l = layout();
    return {
      for (final MapEntry(key: label, value: id) in spans.entries)
        label: l.overflow.contains('span:$id')
            ? 'over'
            : l.laneOf['span:$id'] ?? 'gone',
    };
  }

  int? pinOf(String label) =>
      db.select('SELECT lane FROM plan_spans WHERE id = ?;', [
            spans[label],
          ]).single['lane']
          as int?;

  setUp(() {
    db = openAppDatabase(':memory:');
    store = CatalogueStore(db, clock: () => DateTime(2026, 11, 28, 9));
    final w = store.createWork('W');
    lo = store.stages(w).firstWhere((s) => s.name == 'LO').id;
    episode = store.addEpisode(w, '1');
    cards.clear();
    spans.clear();
    expect(store.settings.parallelLanes, greaterThanOrEqualTo(2));
    planned('A', 1, 5, 0);
    planned('B', 8, 12, 0);
    planned('C', 1, 12, 1);
  });

  tearDown(() => db.close());

  test('stretched onto the next bar of its lane, the stretched bar goes to '
      'the overflow rows — not the one that was there, not another lane', () {
    expect(where(), {'A': 0, 'B': 0, 'C': 1});
    store.updatePlanSpan(spans['A']!, d(1), d(9));
    expect(where(), {'A': 'over', 'B': 0, 'C': 1});
    expect(pinOf('A'), overflowPin);
    expect((pinOf('B'), pinOf('C')), (0, 1));
  });

  test('the bar that moved goes, whichever starts later', () {
    // B pulled back over A: B (the later one) goes.
    store.updatePlanSpan(spans['B']!, d(4), d(12));
    expect(where(), {'A': 0, 'B': 'over', 'C': 1});
    // And moved as a whole to before the others: it is still the one.
    store
      ..updatePlanSpan(spans['B']!, d(8), d(12))
      ..pinLane('span:${spans['B']}', 0);
    expect(where(), {'A': 0, 'B': 0, 'C': 1});
    store.updatePlanSpan(spans['B']!, d(1), d(2));
    expect(where(), {'A': 0, 'B': 'over', 'C': 1});
  });

  test('made short again it stays on the overflow rows until dragged back', () {
    store
      ..updatePlanSpan(spans['A']!, d(1), d(9))
      ..updatePlanSpan(spans['A']!, d(1), d(5));
    expect(where()['A'], 'over');
    // Nor does it come back when the other bar gets out of its way.
    store.updatePlanSpan(spans['B']!, d(20), d(22));
    expect(where(), {'A': 'over', 'B': 0, 'C': 1});
    store.pinLane('span:${spans['A']}', 0);
    expect(where(), {'A': 0, 'B': 0, 'C': 1});
  });

  test('a bar that meets nothing keeps its lane, and so do the others', () {
    store
      ..updatePlanSpan(spans['A']!, d(1), d(7))
      ..updatePlanSpan(spans['B']!, d(8), d(20))
      ..updatePlanSpan(spans['A']!, d(2), d(6));
    expect(where(), {'A': 0, 'B': 0, 'C': 1});
  });

  test(
    'the dates and the move to the overflow rows are one undo step',
    () async {
      final history = UndoHistory.attach(db);
      addTearDown(history.detach);
      await Future<void>.value();
      store.updatePlanSpan(spans['A']!, d(1), d(9));
      await Future<void>.value();
      expect(where()['A'], 'over');
      expect(history.undo(), isTrue);
      expect(where(), {'A': 0, 'B': 0, 'C': 1});
      expect(pinOf('A'), 0);
      expect(
        store.partGroups().firstWhere((g) => g.key == cards['A']).planEndAt,
        isNotNull,
      );
      expect(history.redo(), isTrue);
      expect(where()['A'], 'over');
    },
  );

  test('a new span put on taken days of a lane goes to the overflow rows', () {
    spans['A2'] = store.addPlanSpan(cards['A']!, d(10), d(11), lane: 0);
    expect(where(), {'A': 0, 'B': 0, 'C': 1, 'A2': 'over'});
    // On free days it takes the lane.
    spans['A3'] = store.addPlanSpan(cards['A']!, d(6), d(7), lane: 0);
    expect(where()['A3'], 0);
  });

  test('dropped on a lane where it meets a bar, the dropped bar goes to the '
      'overflow rows; a drop past the lanes is the overflow rows', () {
    store.pinLane('span:${spans['A']}', 1); // C is there on every day
    expect(where(), {'A': 'over', 'B': 0, 'C': 1});
    store.pinLane('span:${spans['B']}', store.settings.parallelLanes);
    expect(where()['B'], 'over');
    expect(pinOf('B'), overflowPin);
  });

  // 유저 2026-12-24: only what the user planned is a bar.
  test('a card with no plan has no bar, whatever its production dates and '
      'its old pin; the pin stays in the document', () {
    final e = card('E');
    final part = int.parse(e.split(':')[1]);
    db.execute('INSERT INTO lane_pins (group_key, lane) VALUES (?, 0);', [e]);
    store.setPartSchedule(part, lo, kickoffAt: d(1), dueAt: d(5));
    expect(layout().spans.map((s) => s.group), isNot(contains(e)));
    expect(store.board().unplaced, [e]);
    // Nor does it push anything: its days and its lane are A's.
    store.setPartDue(part, lo, d(9));
    expect(where(), {'A': 0, 'B': 0, 'C': 1});
    expect(
      db.select('SELECT group_key, lane FROM lane_pins;').map((r) => r.values),
      [
        [e, 0],
      ],
    );
  });

  test('two bars changed in one write: the later start gives way', () {
    store.batch(() {
      store
        ..updatePlanSpan(spans['A']!, d(1), d(9))
        ..updatePlanSpan(spans['B']!, d(7), d(12));
    });
    expect(where(), {'A': 0, 'B': 'over', 'C': 1});
  });

  test('one write after another, with nothing else written between', () {
    // The second write starts from what the first left (kept, not read
    // again): its own change is still what decides.
    store.updatePlanSpan(spans['A']!, d(1), d(6));
    expect(store.placesHeld, isTrue);
    store.updatePlanSpan(spans['B']!, d(5), d(12));
    expect(where(), {'A': 0, 'B': 'over', 'C': 1});
    store.updatePlanSpan(spans['C']!, d(1), d(3));
    expect(where(), {'A': 0, 'B': 'over', 'C': 1});
  });

  group('the bars kept from one write to the next', () {
    late UndoHistory history;
    setUp(() async {
      history = UndoHistory.attach(db);
      addTearDown(history.detach);
      await Future<void>.value();
    });

    test('outlive what the undo history writes for itself, not a write to '
        'the document', () async {
      for (final syncing in [false, true]) {
        history.syncing = syncing;
        store.updatePlanSpan(spans['A']!, d(1), d(3));
        final after = store.revision;
        await Future<void>.value();
        expect(store.revision, after, reason: 'syncing $syncing');
        history.markSynced(history.lastSeq);
        expect(store.revision, after);
        store.renameWork(1, 'W$syncing');
        expect(store.revision, isNot(after));
      }
    });

    test('are not used past an undo or a redo', () async {
      // Another work's bar: a write reads its own work's bars again, so
      // only this one can be an old one.
      final w2 = store.createWork('W2');
      final lo2 = store.stages(w2).firstWhere((s) => s.name == 'LO').id;
      final p2 = store.addPart(store.addEpisode(w2, '1'), 'Z');
      store
        ..addCut(store.episodes(w2).single.id, 'CZ', partId: p2)
        ..addTasksForPart(p2, lo2);
      spans['Z'] = store.addPlanSpan('part:$p2:$lo2', d(14), d(16), lane: 0);
      await Future<void>.value();

      // Z leaves its days and the undo puts it back: B meets it there.
      store.updatePlanSpan(spans['Z']!, d(24), d(26));
      await Future<void>.value();
      expect(history.undo(), isTrue);
      await Future<void>.value();
      store.updatePlanSpan(spans['B']!, d(8), d(15));
      await Future<void>.value();
      expect(where(), {'A': 0, 'B': 'over', 'C': 1, 'Z': 0});

      // Gone again by the redo: its days are free.
      expect(history.undo(), isTrue);
      store.updatePlanSpan(spans['Z']!, d(24), d(26));
      await Future<void>.value();
      expect(history.undo(), isTrue);
      await Future<void>.value();
      expect(history.redo(), isTrue);
      await Future<void>.value();
      store.updatePlanSpan(spans['B']!, d(8), d(15));
      expect(where(), {'A': 0, 'B': 0, 'C': 1, 'Z': 0});
    });
  });

  test('a document saved with bars overlapping in a lane: the later start '
      'shows on the overflow rows, and is held there at the next date '
      'write', () {
    // As the old rule left it: both pinned to lane 0, sharing days.
    db.execute('UPDATE plan_spans SET start_at = ? WHERE id = ?;', [
      d(4).toUtc().millisecondsSinceEpoch,
      spans['B'],
    ]);
    expect((pinOf('A'), pinOf('B')), (0, 0));
    expect(where(), {'A': 0, 'B': 'over', 'C': 1});
    // Nothing is written by reading.
    expect(pinOf('B'), 0);
    // A date write elsewhere: what shows is what is kept.
    store.updatePlanSpan(spans['C']!, d(1), d(11));
    expect(pinOf('B'), overflowPin);
    store.updatePlanSpan(spans['A']!, d(1), d(2));
    expect(where(), {'A': 0, 'B': 'over', 'C': 1});
  });

  test('lanes added or removed leave the overflow rows\' bars there', () {
    store.updatePlanSpan(spans['A']!, d(1), d(9));
    final count = store.settings.parallelLanes;
    store.addLane();
    expect(where(), {'A': 'over', 'B': 0, 'C': 1});
    store.removeLane(count);
    expect(pinOf('A'), overflowPin);
    expect(where(), {'A': 'over', 'B': 0, 'C': 1});
    // A bar held on the overflow rows before lanes had a pin of their own
    // (the row's number) stays there too when a lane is added.
    db.execute('UPDATE plan_spans SET lane = ? WHERE id = ?;', [
      count,
      spans['A'],
    ]);
    store.addLane();
    expect(pinOf('A'), overflowPin);
    expect(where()['A'], 'over');
  });

  test('bars with no room are held on the overflow rows as such', () {
    store.clearLanePins();
    final lanes = store.settings.parallelLanes;
    for (var i = 0; i < lanes; i++) {
      planned('X$i', 14, 18, i);
    }
    spans['Y'] = store.addPlanSpan(card('Y'), d(15), d(16));
    expect(where()['Y'], 'over');
    store.holdPlaces();
    expect(pinOf('Y'), overflowPin);
  });

  test('across works: the bar it meets may be another work\'s, and what was '
      'written between the two date writes counts', () {
    // A second work with a bar on lane 0, 12/14–16.
    final w2 = store.createWork('W2');
    final lo2 = store.stages(w2).firstWhere((s) => s.name == 'LO').id;
    final ep2 = store.addEpisode(w2, '1');
    final p2 = store.addPart(ep2, 'Z');
    store.addCut(ep2, 'CZ', partId: p2);
    final z = store.addTasksForPart(p2, lo2).single;
    spans['Z'] = store.addPlanSpan('part:$p2:$lo2', d(14), d(16), lane: 0);
    expect(where(), {'A': 0, 'B': 0, 'C': 1, 'Z': 0});
    // Two date writes in the first work, nothing between: B onto Z.
    store
      ..updatePlanSpan(spans['B']!, d(8), d(13))
      ..updatePlanSpan(spans['B']!, d(8), d(14));
    expect(where(), {'A': 0, 'B': 'over', 'C': 1, 'Z': 0});
    // Z is handed in (its bar goes), then B comes back and A is stretched
    // over where Z was: nothing is there to meet.
    store
      ..setStatus(z, TaskStatus.submitted)
      ..pinLane('span:${spans['B']}', 0)
      ..updatePlanSpan(spans['B']!, d(8), d(16));
    expect(where()['B'], 0);
    // And a date write in the second work leaves the first work's bars.
    store
      ..setStatus(z, TaskStatus.inProgress)
      ..updatePlanSpan(spans['Z']!, d(20), d(22))
      ..updatePlanSpan(spans['Z']!, d(15), d(22));
    expect(where(), {'A': 0, 'B': 0, 'C': 1, 'Z': 'over'});
  });

  test('every kind of date write settles the same way as a fresh look', () {
    // Whatever was written, no two bars of a lane share a day afterwards
    // and nothing is left for the layout to move.
    void settled(String after) {
      final l = layout();
      final byLane = <int, List<Span>>{};
      for (final s in l.spans) {
        (byLane[l.laneOf[s.key]!] ??= []).add(s);
      }
      for (final MapEntry(key: lane, value: bars) in byLane.entries) {
        for (final a in bars) {
          for (final b in bars) {
            if (identical(a, b)) continue;
            expect(
              a.end.isBefore(b.start) || b.end.isBefore(a.start),
              isTrue,
              reason: '$after: ${a.key} and ${b.key} on lane $lane',
            );
          }
        }
      }
      final pins = {
        for (final r in db.select(
          'SELECT id, lane FROM plan_spans WHERE lane IS NOT NULL;',
        ))
          'span:${r['id']}': r['lane'] as int,
        for (final r in db.select('SELECT group_key, lane FROM lane_pins;'))
          r['group_key'] as String: r['lane'] as int,
      };
      for (final key in l.overflow) {
        expect(pins[key], anyOf(isNull, overflowPin), reason: '$after: $key');
      }
    }

    int partOf(String label) => int.parse(cards[label]!.split(':')[1]);
    final e = card('E');
    final tasks = store
        .taskRows()
        .where((t) => t.groupKey == e)
        .map((t) => t.id)
        .toList();
    store
      ..setPartSchedule(partOf('E'), lo, kickoffAt: d(20), dueAt: d(22))
      ..addPlanSpan(e, d(20), d(22), lane: 0);
    settled('set up');
    store.setPartKickoff(partOf('E'), lo, d(10));
    settled('setPartKickoff');
    store
      ..setPartKickoff(partOf('E'), lo, d(20))
      ..extendDue(DueTarget.part(partOf('E'), lo), d(30));
    settled('extendDue');
    store.updatePlanSpan(spans['B']!, d(8), d(25));
    settled('updatePlanSpan');
    store.archiveTasks(tasks);
    settled('archiveTasks');
    store.updatePlanSpan(spans['B']!, d(8), d(12));
    store.pinLane('span:${spans['B']}', 0);
    store.updatePlanSpan(spans['B']!, d(8), d(25));
    settled('with E put away');
    store.restoreTasks(tasks);
    settled('restoreTasks');
    store.setPartPlan(partOf('A'), lo, start: d(1), end: d(30));
    settled('setPartPlan');
    store.deleteTasks(tasks);
    settled('deleteTasks');
  });
}
