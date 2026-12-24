import 'package:meta/meta.dart';

import '../../../models/dashboard.dart';
import '../../../models/lanes.dart';
import '../../../models/progress.dart';
import 'pace_reads.dart';
import 'task_reads.dart';

/// The schedule and work tabs' board: the cards as bars on the lanes.
mixin BoardReads on TaskReads, PaceReads {
  /// [partGroups], their signals, the calendar and [stagePaces] in one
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
    final paces = pacesNow();
    return ScheduleBoard(
      groups: groups,
      signals: signalsOf(groups, clock(), paces),
      layout: lanes.layout,
      unplaced: lanes.unplaced,
      paces: paces.values.toList(),
    );
  }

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
  /// the cards with no bar that should have one, the soonest deadline
  /// first: on the work chart the [PartGroup.unplanned] ones, on the
  /// production chart the live ones missing an end.
  @protected
  CalendarBars barsOf(List<PartGroup> groups, CalendarBasis basis) {
    final spans = <Span>[];
    final unplaced = <PartGroup>[];
    final works = <String, int>{};
    final trailing = <String>{};
    void add(PartGroup g, Span s) {
      spans.add(s);
      works[s.key] = g.workId;
      if (!g.live) trailing.add(s.key);
    }

    for (final g in groups) {
      switch (basis) {
        case CalendarBasis.work:
          for (final p in g.planSpans) {
            add(g, Span(p.key, p.start, p.end, group: g.key));
          }
          if (g.unplanned) unplaced.add(g);
        case CalendarBasis.production:
          final (start, end) = (g.kickoffAt, g.dueAt);
          if (start != null && end != null && !end.isBefore(start)) {
            add(g, Span(g.key, start, end));
          } else if (g.live) {
            unplaced.add(g);
          }
      }
    }
    final at = {for (final (i, g) in unplaced.indexed) g.key: i};
    unplaced.sort((a, b) {
      final c = byDue(a, b);
      return c != 0 ? c : at[a.key]!.compareTo(at[b.key]!);
    });
    return (
      spans: spans,
      unplaced: [for (final g in unplaced) g.key],
      works: works,
      trailing: trailing,
    );
  }

  /// Every pinned bar's lane: the plan spans', and the ones kept by card.
  /// Those (`lane_pins`) are of bars the work chart no longer draws: they
  /// stay in the document, for an older app on another device.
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

  /// Whether everything is held already (`holdPlaces` would change
  /// nothing that shows).
  ///
  /// The cheap check that lets most date writes skip [holdPlaces]: every
  /// open unit has a place in the row order, and none has a plan span
  /// without a lane. One grouped query instead of the whole layout. The
  /// keys are [TaskRow.groupKey]'s, written in SQL; a test holds the two
  /// together.
  bool get placesHeld =>
      db.select('''
WITH units AS (
  SELECT CASE WHEN t.item_id IS NOT NULL
                THEN 'items:' || i.episode_id || ':' || t.stage_id
              WHEN c.part_id IS NULL
                THEN 'nopart:' || c.episode_id || ':' || t.stage_id
              ELSE 'part:' || c.part_id || ':' || t.stage_id END AS key,
         MAX(sp.id IS NOT NULL) AS loose
  FROM live_tasks t
  LEFT JOIN cuts c ON c.id = t.cut_id
  LEFT JOIN items i ON i.id = t.item_id
  -- The card's plan spans (its bars) with no lane yet: a part's, or an
  -- episode × stage's (the part-less cuts', the items').
  LEFT JOIN plan_spans sp
    ON sp.lane IS NULL AND sp.stage_id = t.stage_id
   AND ((c.part_id IS NOT NULL AND sp.part_id = c.part_id)
     OR (c.part_id IS NULL AND sp.part_id IS NULL
         AND sp.episode_id = COALESCE(c.episode_id, i.episode_id)))
  WHERE t.handed_off_at IS NULL AND t.status <> 'submitted'
  GROUP BY key
)
SELECT NOT EXISTS (
  SELECT 1 FROM units u
  WHERE u.loose
     OR NOT EXISTS (SELECT 1 FROM group_order o WHERE o.group_key = u.key)
) AS held;''').first['held'] ==
      1;
}

/// The calendar's bars, the work of each (bar key → work id), and the
/// cards that should have one ([BoardReads.barsOf]).
typedef CalendarBars = ({
  List<Span> spans,
  List<String> unplaced,
  Map<String, int> works,
  Set<String> trailing,
});
