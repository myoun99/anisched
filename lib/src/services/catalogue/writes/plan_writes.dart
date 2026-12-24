import '../../../models/auto_plan.dart';
import '../../../models/card_key.dart';
import '../../../models/lanes.dart';
import '../../../models/progress.dart';
import '../reads/pace_reads.dart';
import '../values.dart';
import 'place_writes.dart';

/// The work plan: several spans per card (유저 2026-11-29).
mixin PlanWrites on PlaceWrites {
  /// Adds a span to [card]'s plan (a [PartGroup.key], or `task:<id>` for a
  /// cut's own); [lane] pins its bar. Spans of one card may overlap — each
  /// stays its own bar. Answers its id.
  int addPlanSpan(String card, DateTime start, DateTime end, {int? lane}) {
    _checkSpan(start, end);
    final at = cardPlace(card);
    return transaction(() {
      holdBeforeSpan(at);
      _insertSpan(at, start, end, lane);
      return db.lastInsertRowId;
    });
  }

  /// Puts the cards [keys] on the work chart, each in one span where
  /// [autoPlan] finds it a place: the days its cuts left take at the usual
  /// speed (the one its signal goes by), to end on its deadline, on the
  /// first lane with room. The soonest deadline first, each beside the
  /// ones before it; all of them one write and one undo step.
  ///
  /// A card that has a plan already, or no open work in hand, is left as
  /// it is. Answers the new spans by card, in the order they were put —
  /// where each went ([overflowPin]: no lane had room), to say so.
  Map<String, PlanSpan> placeInPlan(Iterable<String> keys) => transaction(() {
    final wanted = keys.toSet();
    if (wanted.isEmpty) return const <String, PlanSpan>{};
    final stages = [
      jsonIds({for (final k in wanted) ?cardPlace(k).stage}),
    ];
    // First, so that the lanes read below are the ones the bars keep.
    final there = barsBeforeDates(worksOfStages, stages);
    // One work's cards by themselves, a small part of the document; of
    // several, all: equal deadlines go in the order the list shows.
    final works = db.select(worksOfStages, stages);
    final cards = [
      for (final g in partGroups(
        workId: works.length == 1 ? works.single['work_id'] as int : null,
      ))
        if (wanted.contains(g.key) && g.live && g.planSpans.isEmpty) g,
    ];
    if (cards.isEmpty) return const <String, PlanSpan>{};
    final at = {for (final (i, g) in cards.indexed) g.key: i};
    cards.sort((a, b) {
      final c = byDue(a, b);
      return c != 0 ? c : at[a.key]!.compareTo(at[b.key]!);
    });

    final layout = laidOut(there);
    final bars = [for (var i = 0; i < layout.lanes; i++) <Span>[]];
    for (final s in layout.spans) {
      final lane = layout.laneOf[s.key]!;
      if (lane < bars.length) bars[lane].add(s);
    }
    final now = clock();
    final calendar = workCalendar(
      from: workDayOf(now, settings.dayStartMinutes),
    );
    final paces = pacesNow();
    DateTime? dayOf(DateTime? t) => t == null ? null : calendar.dayOf(t);

    final placed = <String, PlanSpan>{};
    for (final g in cards) {
      final p = autoPlan(
        today: calendar.dayOf(now),
        days: daysNeeded(g.toSubmit, PaceReads.recentPerDay(paces, g)),
        due: dayOf(g.dueAt),
        kickoff: dayOf(g.kickoffAt),
        off: calendar.isOff,
        bars: bars,
      );
      final (start, end) = wholeDays(p.start, p.end);
      final id = addPlanSpan(g.key, start, end, lane: p.lane ?? overflowPin);
      placed[g.key] = PlanSpan(
        id: id,
        start: start,
        end: end,
        lane: p.lane ?? overflowPin,
      );
      if (p.lane case final lane?) {
        bars[lane].add(Span('span:$id', start, end, group: g.key));
      }
    }
    return placed;
  });

  /// Moves span [id] to [start]..[end]; its bar keeps its lane.
  void updatePlanSpan(int id, DateTime start, DateTime end) {
    _checkSpan(start, end);
    transaction(() {
      holdBeforeDates(worksOfSpan, [id]);
      db.execute(
        'UPDATE plan_spans SET start_at = ?, end_at = ? WHERE id = ?;',
        [msOf(start), msOf(end), id],
      );
    });
  }

  void deletePlanSpan(int id) => transaction(() {
    holdBeforeDates(worksOfSpan, [id]);
    db.execute('DELETE FROM plan_spans WHERE id = ?;', [id]);
  });

  /// Makes a part × stage's plan one span; both null removes the plan.
  void setPartPlan(int partId, int stageId, {DateTime? start, DateTime? end}) =>
      _replacePlan(
        cardKey(
          stageId: stageId,
          partId: partId,
          episodeId: null,
          items: false,
        ),
        start,
        end,
      );

  /// One task's plan as one span: a cut's own inside its part; for an
  /// item or a cut outside any part, its card's (an episode × stage shares
  /// one plan). Both null removes it.
  void setTaskPlan(int taskId, {DateTime? start, DateTime? end}) {
    final r = db.select(
      'SELECT t.stage_id, c.part_id, COALESCE(c.episode_id, i.episode_id) '
      'AS episode_id FROM tasks t LEFT JOIN cuts c ON c.id = t.cut_id '
      'LEFT JOIN items i ON i.id = t.item_id WHERE t.id = ?;',
      [taskId],
    ).first;
    final card = r['part_id'] == null
        ? cardKey(
            stageId: r['stage_id'] as int,
            partId: null,
            episodeId: r['episode_id'] as int,
            items: false,
          )
        : taskPlanKey(taskId);
    _replacePlan(card, start, end);
  }

  /// Replaces [card]'s spans with one ([start]..[end]); both null removes
  /// them all. The bar keeps the first span's lane.
  void _replacePlan(String card, DateTime? start, DateTime? end) {
    final at = cardPlace(card);
    final where = at.task != null
        ? 'task_id = ${at.task}'
        : at.part != null
        ? 'part_id = ${at.part} AND stage_id = ${at.stage}'
        : 'episode_id = ${at.episode} AND part_id IS NULL '
              'AND stage_id = ${at.stage}';
    transaction(() {
      holdBeforeSpan(at);
      final lane = db.select(
        'SELECT lane FROM plan_spans WHERE $where ORDER BY start_at, id '
        'LIMIT 1;',
      );
      if (start == null && end == null) {
        db.execute('DELETE FROM plan_spans WHERE $where;');
        return;
      }
      var (from, to) = (start, end);
      if (from == null || to == null) {
        // One end given: the other as the work bar showed it — the card's
        // plan (for a cut's own), else the kickoff and the deadline; a
        // start-only plan past the deadline is one day.
        final fb = _planFallback(at);
        from ??= fb.start ?? clock();
        to ??= fb.end ?? from;
        if (to.isBefore(from)) to = from;
      }
      _checkSpan(from, to);
      db.execute('DELETE FROM plan_spans WHERE $where;');
      _insertSpan(at, from, to, lane.firstOrNull?['lane'] as int?);
    });
  }

  void _insertSpan(CardPlace at, DateTime start, DateTime end, int? lane) =>
      db.execute(
        'INSERT INTO plan_spans (part_id, episode_id, stage_id, task_id, '
        'start_at, end_at, lane) VALUES (?, ?, ?, ?, ?, ?, ?);',
        [at.part, at.episode, at.stage, at.task, msOf(start), msOf(end), lane],
      );

  /// The start and end a one-sided plan of [at] takes: for a task, its
  /// card's plan, then its own kickoff and deadline, then its part's; for
  /// a card, its kickoff and deadline.
  ({DateTime? start, DateTime? end}) _planFallback(CardPlace at) {
    final r = db.select(switch (at) {
      (task: final int _, part: _, episode: _, stage: _) =>
        '''
SELECT COALESCE(
         (SELECT MIN(s.start_at) FROM plan_spans s
          WHERE (s.part_id = c.part_id AND s.stage_id = t.stage_id)
             OR (c.part_id IS NULL AND s.episode_id = c.episode_id
                 AND s.part_id IS NULL AND s.stage_id = t.stage_id)),
         t.kickoff_at, k.kickoff_at) AS s,
       COALESCE(
         (SELECT MAX(s.end_at) FROM plan_spans s
          WHERE (s.part_id = c.part_id AND s.stage_id = t.stage_id)
             OR (c.part_id IS NULL AND s.episode_id = c.episode_id
                 AND s.part_id IS NULL AND s.stage_id = t.stage_id)),
         t.due_at, d.due_at) AS e
FROM tasks t LEFT JOIN cuts c ON c.id = t.cut_id
LEFT JOIN part_stage_kickoffs k
  ON k.part_id = c.part_id AND k.stage_id = t.stage_id
LEFT JOIN part_stage_dues d ON d.part_id = c.part_id AND d.stage_id = t.stage_id
WHERE t.id = ${at.task};''',
      (part: final int p, task: _, episode: _, stage: final st) =>
        '''
SELECT (SELECT kickoff_at FROM part_stage_kickoffs
        WHERE part_id = $p AND stage_id = $st) AS s,
       (SELECT due_at FROM part_stage_dues
        WHERE part_id = $p AND stage_id = $st) AS e;''',
      (episode: final ep, stage: final st, part: _, task: _) =>
        '''
SELECT MIN(t.kickoff_at) AS s, MAX(t.due_at) AS e
FROM tasks t JOIN cuts c ON c.id = t.cut_id
WHERE c.episode_id = $ep AND c.part_id IS NULL AND t.stage_id = $st;''',
    });
    if (r.isEmpty) return (start: null, end: null);
    return (start: utcOrNull(r.first['s']), end: utcOrNull(r.first['e']));
  }

  static void _checkSpan(DateTime start, DateTime end) {
    if (end.isBefore(start)) {
      throw ArgumentError('A plan span cannot end before it starts.');
    }
  }
}
