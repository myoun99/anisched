import 'package:meta/meta.dart';

import '../../../models/card_key.dart';
import '../../../models/lanes.dart';
import '../../../models/progress.dart';
import '../reads/board_reads.dart';
import '../values.dart';
import 'transactions.dart';

/// Where bars and rows stand, kept through every write (유저 2026-11-28 ·
/// 2026-12-01): whatever changes a date says so first
/// ([holdBeforeDates]), and what then overlaps is settled as the
/// transaction ends ([beforeCommit]). The one place for both.
mixin PlaceWrites on Transactions, BoardReads {
  /// Keeps everything where it is now (유저 2026-11-28: lines and row order
  /// change only when the user moves something or asks to sort): every
  /// calendar bar not pinned yet is pinned to the lane it shows on, and
  /// every unit without a saved place in the row order is added after the
  /// saved ones, in the order shown. Runs by itself before any date
  /// changes, so an edited bar or row stays put; new units find a free lane
  /// (or the end of the list) the first time they show, and are held from
  /// then on. `clearLanePins` and `clearGroupOrder` — the 「자동 정렬」
  /// buttons — let everything be placed afresh.
  void holdPlaces() => transaction(() => _hold(partGroups()));

  void _hold(List<PartGroup> groups) {
    final layout = layoutOf(groups, CalendarBasis.work).layout;
    for (final MapEntry(key: key, value: shown) in layout.laneOf.entries) {
      // Pinned already, or not worked on (held only while in hand).
      if (layout.pinned.contains(key) || layout.trailing.contains(key)) {
        continue;
      }
      // A bar on the overflow rows is held there, whatever the lane count.
      final lane = shown >= layout.lanes ? overflowPin : shown;
      db.execute(
        'UPDATE plan_spans SET lane = ? WHERE id = ? AND lane IS NULL;',
        [lane, _spanId(key)],
      );
    }
    final listed = {
      for (final r in db.select('SELECT group_key FROM group_order;'))
        r['group_key'] as String,
    };
    var next =
        db
                .select(
                  'SELECT COALESCE(MAX(position) + 1, 0) AS n FROM group_order;',
                )
                .first['n']
            as int;
    for (final g in groups) {
      if (listed.contains(g.key)) continue;
      db.execute(
        'INSERT INTO group_order (group_key, position) VALUES (?, ?);',
        [g.key, next++],
      );
    }
  }

  /// After a merge with another device's copy: bars the two copies put in
  /// one lane on the same days go to the overflow rows, the later one
  /// ([_settleLanes] — the rule of every write).
  void settleLanes() =>
      transaction(() => _settleLanes(barsOf(partGroups(), CalendarBasis.work)));

  /// Bars never share days in a lane (유저 2026-12-01): a bar of [spans]
  /// pinned to a lane where it would overlap another is pinned to the
  /// overflow rows instead, and stays there until the user drags it back
  /// — of the two, the one in [moved] (just adjusted or dropped), else
  /// the one that starts later (see [layoutLanes]).
  ///
  /// The trailing bars of [bars] (not worked on) are laid last and never
  /// push a bar in hand off its lane; their own pins are kept as they are.
  void _settleLanes(CalendarBars bars, {Set<String> moved = const {}}) {
    final pins = lanePins();
    final settled = settledPins(
      bars.spans,
      settings.parallelLanes,
      pinned: pins,
      moved: moved,
      trailing: bars.trailing,
    );
    for (final MapEntry(:key, value: lane) in settled.entries) {
      if (pins[key] != lane) writePin(key, lane);
    }
  }

  /// Pins a calendar bar ([Span.key], a plan span's) to [lane], as after a drag between lanes; a lane past the lane count is
  /// the overflow rows ([overflowPin]). Dropped where it would overlap a
  /// bar of that lane, it goes to the overflow rows instead (유저
  /// 2026-12-01: bars never share days in a lane).
  void pinLane(String key, int lane) => transaction(() {
    final stamp = revision;
    final inLanes = lane < settings.parallelLanes;
    writePin(key, inLanes ? lane : overflowPin);
    if (!inLanes) return;
    final kept = _barsSettled;
    final bars = kept != null && kept.revision == stamp
        ? kept.bars
        : barsOf(partGroups(), CalendarBasis.work);
    _settleLanes(bars, moved: {key});
    _barsSettled = (revision: revision, bars: bars);
  });

  /// Writes the pin of the bar [key], a card's or a plan span's; null
  /// takes it off.
  @protected
  void writePin(String key, int? lane) {
    if (_spanId(key) case final id?) {
      return db.execute('UPDATE plan_spans SET lane = ? WHERE id = ?;', [
        lane,
        id,
      ]);
    }
    if (lane == null) {
      return db.execute('DELETE FROM lane_pins WHERE group_key = ?;', [key]);
    }
    db.execute(
      'INSERT INTO lane_pins (group_key, lane) VALUES (?, ?) '
      'ON CONFLICT (group_key) DO UPDATE SET lane = excluded.lane;',
      [key, lane],
    );
  }

  /// A plan span's id from its bar's key (`span:<id>`), else null.
  static int? _spanId(String key) =>
      key.startsWith('span:') ? int.tryParse(key.substring(5)) : null;

  /// Drops the lane pin and manual order of the unit [key].
  @protected
  void forgetPlace(String key) {
    db
      ..execute('DELETE FROM group_order WHERE group_key = ?;', [key])
      ..execute('DELETE FROM lane_pins WHERE group_key = ?;', [key]);
  }

  /// [forgetPlace] for every unit whose key matches the LIKE [pattern].
  @protected
  void forgetPlaces(String pattern) {
    db
      ..execute('DELETE FROM group_order WHERE group_key LIKE ?;', [pattern])
      ..execute('DELETE FROM lane_pins WHERE group_key LIKE ?;', [pattern]);
  }

  /// The calendar's bars before this transaction's first date write, and
  /// those of the last settled state with its [revision] — the next write
  /// starts from them when nothing was written between.
  CalendarBars? _barsBefore;
  ({int revision, CalendarBars bars})? _barsSettled;

  /// The works whose dates this transaction changes; null once a write
  /// could not say (then every bar is read again).
  Set<int>? _dateWorks = {};

  /// Whether this transaction has held the places already.
  bool _heldNow = false;

  @override
  @protected
  void transactionEnded() {
    super.transactionEnded();
    _heldNow = false;
    _barsBefore = null;
    _dateWorks = {};
  }

  /// Before a date changes: [holdPlaces], once per outermost transaction —
  /// unless everything is held already ([placesHeld]) — and the
  /// bars as they are, for [beforeCommit]. [works] is an SQL query
  /// (with [args]) for the works whose dates the write changes.
  @protected
  void holdBeforeDates([String? works, List<Object?> args = const []]) {
    _dateWorks = works == null
        ? null
        : (_dateWorks?..addAll([
            for (final r in db.select(works, args))
              if (r.values.first case final int id) id,
          ]));
    if (_heldNow) return;
    _heldNow = true;
    final kept = _barsSettled;
    var bars = kept != null && kept.revision == revision ? kept.bars : null;
    if (!placesHeld) {
      final groups = partGroups();
      _hold(groups);
      bars = barsOf(groups, CalendarBasis.work);
    } else if (bars != null) {
      _barsBefore = bars;
      return;
    }
    bars ??= barsOf(partGroups(), CalendarBasis.work);
    // What shows is what is kept: bars overlapping in a lane already (a
    // document of the old rule) are settled before anything moves.
    _settleLanes(bars);
    _barsBefore = bars;
  }

  /// [holdBeforeDates], answering the bars as they stand now — for a
  /// write that looks for room among them.
  @protected
  CalendarBars barsBeforeDates(String works, List<Object?> args) {
    final first = !_heldNow;
    holdBeforeDates(works, args);
    // Held earlier in this transaction, a date may have changed since.
    return first ? _barsBefore! : barsOf(partGroups(), CalendarBasis.work);
  }

  /// After the date writes of a transaction: a bar whose dates changed
  /// and now overlaps another in its lane goes to the overflow rows
  /// ([_settleLanes]) — part of the same write, so one undo step. Only
  /// the works the writes named are read again.
  @override
  @protected
  void beforeCommit() {
    super.beforeCommit();
    final before = _barsBefore;
    if (before == null) return;
    _barsBefore = null;
    final touched = _dateWorks;
    late final CalendarBars bars;
    if (touched == null) {
      bars = barsOf(partGroups(), CalendarBasis.work);
    } else {
      final spans = [
        for (final s in before.spans)
          if (!touched.contains(before.works[s.key])) s,
      ];
      final works = {
        for (final e in before.works.entries)
          if (!touched.contains(e.value)) e.key: e.value,
      };
      final trailing = {
        for (final k in before.trailing)
          if (works.containsKey(k)) k,
      };
      for (final work in touched) {
        final again = barsOf(partGroups(workId: work), CalendarBasis.work);
        spans.addAll(again.spans);
        works.addAll(again.works);
        trailing.addAll(again.trailing);
      }
      bars = (
        spans: spans,
        unplaced: const [],
        works: works,
        trailing: trailing,
      );
    }
    final was = {for (final s in before.spans) s.key: (s.start, s.end)};
    _settleLanes(
      bars,
      moved: {
        for (final s in bars.spans)
          if (was[s.key] != (s.start, s.end)) s.key,
      },
    );
    _barsSettled = (revision: revision, bars: bars);
  }

  /// [holdBeforeDates] before [target]'s deadline changes.
  @protected
  void holdBeforeDue(DueTarget target) => target.taskId != null
      ? holdBeforeDates(worksOfTask, [target.taskId])
      : holdBeforeDates(worksOfStage, [target.stageId]);

  /// Before a write to the plan of [at] (a [cardPlace]).
  @protected
  void holdBeforeSpan(CardPlace at) => at.task != null
      ? holdBeforeDates(worksOfTask, [at.task])
      : holdBeforeDates(worksOfStage, [at.stage]);
}

// The works whose dates a write changes, for [holdBeforeDates].
const worksOfStage = 'SELECT work_id FROM work_stages WHERE id = ?;';
const worksOfStages =
    'SELECT DISTINCT work_id FROM work_stages WHERE id $inJsonIds;';
const worksOfTask =
    'SELECT s.work_id FROM tasks t '
    'JOIN work_stages s ON s.id = t.stage_id WHERE t.id = ?;';
const worksOfTasks =
    'SELECT DISTINCT s.work_id FROM tasks t '
    'JOIN work_stages s ON s.id = t.stage_id WHERE t.id $inJsonIds;';
const worksOfPart =
    'SELECT e.work_id FROM parts p '
    'JOIN episodes e ON e.id = p.episode_id WHERE p.id = ?;';
const worksOfSpan =
    'SELECT s.work_id FROM plan_spans sp '
    'LEFT JOIN tasks t ON t.id = sp.task_id '
    'JOIN work_stages s ON s.id = COALESCE(sp.stage_id, t.stage_id) '
    'WHERE sp.id = ?;';
