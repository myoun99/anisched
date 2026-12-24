import 'package:meta/meta.dart';

import '../../../models/dashboard.dart';
import '../../../models/lanes.dart';
import '../../../models/progress.dart';
import 'pace_reads.dart';
import 'task_reads.dart';

/// The schedule and work tabs' board: the cards as bars on the lanes.
mixin BoardReads on TaskReads, PaceReads {
  /// [partGroups], [signals], [calendarLayout] and [stagePaces] in one
  /// answer from one read of the tasks — what a schedule tab loads, and
  /// loads again after a write. The calendar lays out the same groups
  /// the list shows (유저 2026-12-06: the two charts show done work the
  /// same way): with a flag, done, handed off or put away cards come as
  /// trailing bars, in the room the work in hand leaves.
  ScheduleBoard board({
    bool includeDone = false,
    bool includeHandedOff = false,
    bool includeArchived = false,
    CalendarBasis basis = CalendarBasis.work,
  }) {
    final groups = partGroups(
      includeDone: includeDone,
      includeHandedOff: includeHandedOff,
      includeArchived: includeArchived,
    );
    final lanes = layoutOf(groups, basis);
    return ScheduleBoard(
      groups: groups,
      signals: signalsOf(groups, clock()),
      layout: lanes.layout,
      unplaced: lanes.unplaced,
      paces: stagePaces(),
    );
  }

  /// The calendar: every open unit as a bar over [basis] dates, laid out
  /// on the parallel-lanes setting. Units missing either end are not
  /// placed and are listed in `unplaced` (group keys).
  ({LaneLayout layout, List<String> unplaced}) calendarLayout({
    CalendarBasis basis = CalendarBasis.work,
  }) => layoutOf(partGroups(), basis);

  @protected
  ({LaneLayout layout, List<String> unplaced}) layoutOf(
    List<PartGroup> groups,
    CalendarBasis basis,
  ) {
    final l = _laid(groups, basis);
    return (layout: l.layout, unplaced: l.unplaced);
  }

  /// [layoutOf] with the pins it used.
  ({LaneLayout layout, List<String> unplaced, Map<String, int> pins}) _laid(
    List<PartGroup> groups,
    CalendarBasis basis,
  ) {
    final bars = barsOf(groups, basis);
    final pins = lanePins();
    return (
      layout: layoutLanes(
        bars.spans,
        settings.parallelLanes,
        pinned: pins,
        trailing: bars.trailing,
      ),
      unplaced: bars.unplaced,
      pins: pins,
    );
  }

  /// The calendar's bars on [basis] dates for [groups] (what the shared
  /// filter shows), each with its work; the bars of cards not
  /// [PartGroup.live] (done, handed off, put away) as trailing ones —
  /// laid in the room left, never moving another ([layoutLanes]); and
  /// the live cards with no bar (missing an end).
  @protected
  CalendarBars barsOf(List<PartGroup> groups, CalendarBasis basis) {
    final spans = <Span>[];
    final unplaced = <String>[];
    final works = <String, int>{};
    final trailing = <String>{};
    for (final g in groups) {
      final live = g.live;
      // The work plan's spans (유저 2026-11-29): a bar each.
      final plan = basis == CalendarBasis.work
          ? g.planSpans
          : const <PlanSpan>[];
      if (plan.isNotEmpty) {
        for (final p in plan) {
          spans.add(Span(p.key, p.start, p.end, group: g.key));
          works[p.key] = g.workId;
          if (!live) trailing.add(p.key);
        }
        continue;
      }
      final (start, end) = switch (basis) {
        CalendarBasis.production => (g.kickoffAt, g.dueAt),
        CalendarBasis.work => (
          g.planStartAt ?? g.kickoffAt,
          g.planEndAt ?? g.dueAt,
        ),
      };
      if (start == null || end == null || end.isBefore(start)) {
        if (live) unplaced.add(g.key);
      } else {
        spans.add(Span(g.key, start, end));
        works[g.key] = g.workId;
        if (!live) trailing.add(g.key);
      }
    }
    return (spans: spans, unplaced: unplaced, works: works, trailing: trailing);
  }

  /// Every pinned bar's lane: the cards' and the plan spans'.
  @protected
  Map<String, int> lanePins() => {
    for (final r in db.select('SELECT group_key, lane FROM lane_pins;'))
      r['group_key'] as String: r['lane'] as int,
    for (final r in db.select(
      'SELECT id, lane FROM plan_spans WHERE lane IS NOT NULL;',
    ))
      'span:${r['id']}': r['lane'] as int,
  };

  /// The lanes in order: their names, null for an unnamed one.
  List<String?> lanes() => settings.laneNames;

  /// True when a drag order is saved.
  bool get hasGroupOrder =>
      db.select('SELECT 1 FROM group_order LIMIT 1;').isNotEmpty;

  /// Whether everything is held already (`holdPlaces` would change
  /// nothing that shows).
  ///
  /// The cheap check that lets most date writes skip [holdPlaces]: every
  /// open unit has a place in the row order, and every open unit that
  /// could be on the calendar (some start and some end, at any level — a
  /// superset of the bars actually placed, so a miss only costs time) is
  /// pinned. One grouped query instead of the whole layout. The keys are
  /// [TaskRow.groupKey]'s, written in SQL; a test holds the two together.
  bool get placesHeld =>
      db.select('''
WITH units AS (
  SELECT CASE WHEN t.item_id IS NOT NULL
                THEN 'items:' || i.episode_id || ':' || t.stage_id
              WHEN c.part_id IS NULL
                THEN 'nopart:' || c.episode_id || ':' || t.stage_id
              ELSE 'part:' || c.part_id || ':' || t.stage_id END AS key,
         MAX(t.kickoff_at IS NOT NULL OR k.kickoff_at IS NOT NULL)
           AND MAX(t.due_at IS NOT NULL OR d.due_at IS NOT NULL) AS dated,
         MAX(sp.id IS NOT NULL) AS spanned,
         MAX(sp.id IS NOT NULL AND sp.lane IS NULL) AS loose
  FROM live_tasks t
  LEFT JOIN cuts c ON c.id = t.cut_id
  LEFT JOIN items i ON i.id = t.item_id
  LEFT JOIN part_stage_dues d
    ON d.part_id = c.part_id AND d.stage_id = t.stage_id
  LEFT JOIN part_stage_kickoffs k
    ON k.part_id = c.part_id AND k.stage_id = t.stage_id
  -- The card's plan spans (its bars): a part's, or an episode × stage's
  -- (the part-less cuts', the items').
  LEFT JOIN plan_spans sp
    ON (c.part_id IS NOT NULL AND sp.part_id = c.part_id
        AND sp.stage_id = t.stage_id)
    OR (c.part_id IS NULL AND sp.part_id IS NULL
        AND sp.episode_id = COALESCE(c.episode_id, i.episode_id)
        AND sp.stage_id = t.stage_id)
  WHERE t.handed_off_at IS NULL AND t.status <> 'submitted'
  GROUP BY key
)
SELECT NOT EXISTS (
  SELECT 1 FROM units u
  WHERE NOT EXISTS (SELECT 1 FROM group_order o WHERE o.group_key = u.key)
     OR u.loose
     OR (NOT u.spanned AND u.dated AND NOT EXISTS (
           SELECT 1 FROM lane_pins l WHERE l.group_key = u.key))
) AS held;''').first['held'] ==
      1;
}

/// The calendar's bars, the work of each (bar key → work id), and the open
/// cards with no bar.
typedef CalendarBars = ({
  List<Span> spans,
  List<String> unplaced,
  Map<String, int> works,
  Set<String> trailing,
});
