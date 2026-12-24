import 'package:meta/meta.dart';

import '../../../models/catalogue.dart';
import '../../../models/number_style.dart';
import '../../../models/progress.dart';
import '../unit_sql.dart';
import '../values.dart';
import 'cut_reads.dart';
import 'plan_reads.dart';

/// The one read every view is built from: a row per task, and the rows
/// gathered into cards.
mixin TaskReads on CutReads, PlanReads {
  /// Every live task of live works with what the views show, in display
  /// order (work, episode, part, stage, cut). One query: lengths, takes
  /// and timer time are resolved in SQL.
  ///
  /// Unless [includeDone], a submitted task is left out when every task of
  /// its group is submitted too — finished units drop off the views, while
  /// a submitted cut still counts in a part that has open ones ("3/6").
  ///
  /// Tasks handed off to someone else are left out unless
  /// [includeHandedOff]; archived tasks (of live cuts, parts, episodes and
  /// works) unless [includeArchived], marked `archived`.
  List<TaskRow> taskRows({
    int? workId,
    bool includeDone = false,
    bool includeHandedOff = false,
    bool includeArchived = false,
  }) {
    final now = nowMs();
    final rows = db.select(
      '''
WITH open_units AS MATERIALIZED (
  -- (stage, part — or loose episode, or an episode's items) units that
  -- still have work in hand: one pass here instead of a search per
  -- submitted task.
  SELECT DISTINCT t2.stage_id, c2.part_id,
         CASE WHEN c2.part_id IS NULL
              THEN COALESCE(c2.episode_id, i2.episode_id) END AS loose_episode,
         t2.item_id IS NOT NULL AS items
  FROM live_tasks t2 LEFT JOIN cuts c2 ON c2.id = t2.cut_id
  LEFT JOIN items i2 ON i2.id = t2.item_id
  WHERE ?3 = 0 AND t2.status <> 'submitted'
)
SELECT t.id, t.status, t.received_at, t.due_at AS own_due,
       d.due_at AS part_due,
       t.kickoff_at AS own_kickoff, k.kickoff_at AS part_kickoff,
       COALESCE(tr.n, 0) AS own_revs, tr.first AS own_first,
       COALESCE(pr.n, 0) AS part_revs, pr.first AS part_first,
       t.wait_state, t.wait_reason, t.wait_until, t.note,
       pw.part_id IS NOT NULL AS part_waiting, pw.reason AS part_wait_reason,
       pw.until_at AS part_wait_until,
       t.handed_off_at, t.handed_off_note,
       t.archived_at IS NOT NULL AS archived,
       ${sharedHeadSql('c')} AS shared_head,
       s.id AS stage_id, s.name AS stage_name, s.position AS stage_position,
       w.id AS work_id, w.title,
       w.color AS work_color,
       cl.name AS client_name, cl.color AS client_color,
       e.id AS episode_id, e.number AS episode_number,
       c.id AS cut_id, c.number AS cut_number, c.scene, c.length_ms,
       sb.id AS item_id, sb.label AS item_label,
       p.id AS part_id, p.label AS part_label, p.planned_cut_count,
       (SELECT COALESCE(MAX(take), 1) FROM retakes WHERE task_id = t.id)
         AS take,
       t.submitted_at,
       (SELECT group_concat(take || ':' || submitted_at)
          FROM retakes WHERE task_id = t.id AND submitted_at IS NOT NULL)
         AS takes_in,
       (SELECT COALESCE(SUM(MAX(COALESCE(stopped_at, ?1) - started_at, 0)), 0)
         FROM work_intervals WHERE task_id = t.id) AS worked_ms
FROM tasks t
JOIN work_stages s ON s.id = t.stage_id
JOIN works w ON w.id = s.work_id
LEFT JOIN clients cl ON cl.id = w.client_id
LEFT JOIN cuts c ON c.id = t.cut_id
LEFT JOIN items sb ON sb.id = t.item_id
JOIN episodes e ON e.id = COALESCE(c.episode_id, sb.episode_id)
LEFT JOIN parts p ON p.id = c.part_id
LEFT JOIN part_stage_dues d
  ON d.part_id = c.part_id AND d.stage_id = t.stage_id
LEFT JOIN part_stage_kickoffs k
  ON k.part_id = c.part_id AND k.stage_id = t.stage_id
LEFT JOIN (SELECT task_id, COUNT(*) AS n,
                  MIN(CASE WHEN revision = 1 THEN due_at END) AS first
           FROM due_revisions WHERE task_id IS NOT NULL GROUP BY task_id) tr
  ON tr.task_id = t.id
LEFT JOIN (SELECT part_id, stage_id, COUNT(*) AS n,
                  MIN(CASE WHEN revision = 1 THEN due_at END) AS first
           FROM due_revisions WHERE task_id IS NULL
           GROUP BY part_id, stage_id) pr
  ON pr.part_id = c.part_id AND pr.stage_id = t.stage_id
LEFT JOIN part_stage_waits pw
  ON pw.part_id = c.part_id AND pw.stage_id = t.stage_id
WHERE (?2 IS NULL OR w.id = ?2)
  AND (?4 = 1 OR t.handed_off_at IS NULL)
  -- the live_tasks conditions, inlined: these joins are already here
  AND (?5 = 1 OR t.archived_at IS NULL) AND w.archived_at IS NULL
  AND e.archived_at IS NULL
  AND (c.id IS NULL OR c.archived_at IS NULL)
  AND (sb.id IS NULL OR sb.archived_at IS NULL)
  AND (p.id IS NULL OR p.archived_at IS NULL)
  AND (?3 = 1 OR t.status <> 'submitted'
    OR EXISTS (SELECT 1 FROM open_units o
               WHERE o.stage_id = t.stage_id AND o.part_id = c.part_id)
    OR (c.part_id IS NULL AND EXISTS (SELECT 1 FROM open_units o
            WHERE o.stage_id = t.stage_id AND o.part_id IS NULL
              AND o.items = (t.item_id IS NOT NULL)
              AND o.loose_episode = e.id)))
ORDER BY w.id, e.sort_key, e.id, p.sort_key, p.id, s.position, s.id,
         COALESCE(c.sort_key, sb.sort_key), c.id, t.id;''',
      [
        now,
        workId,
        if (includeDone) 1 else 0,
        if (includeHandedOff) 1 else 0,
        if (includeArchived) 1 else 0,
      ],
    );
    final labels = sharedLabels();
    final plans = planSpans();
    final cutStyle = settings.cutStyle;
    final episodeStyle = settings.episodeStyle;
    // Many rows share an episode, and a cut its stages: show each once.
    final shownCuts = <String, String>{};
    final shownEpisodes = <String, String>{};
    String? cut(Object? v, Object? scene) => v == null
        ? null
        : shownCuts.putIfAbsent(
            '$scene|$v',
            () => cutShown(scene as String?, v as String, cutStyle),
          );
    return [
      for (final r in rows)
        if ((
              plans.ofTask(r['id'] as int),
              plans.ofCard(
                part: r['part_id'] as int?,
                episode: r['episode_id'] as int,
                stage: r['stage_id'] as int,
              ),
            )
            case (final ownPlans, final cardPlans))
          TaskRow(
            id: r['id'] as int,
            status: TaskStatus.fromDb(r['status'] as String),
            take: r['take'] as int,
            workId: r['work_id'] as int,
            workTitle: r['title'] as String,
            workColor: r['work_color'] as int?,
            clientName: r['client_name'] as String?,
            clientColor: r['client_color'] as int?,
            episodeId: r['episode_id'] as int,
            episodeNumber: shownEpisodes.putIfAbsent(
              r['episode_number'] as String,
              () => shownNumber(r['episode_number'] as String, episodeStyle),
            ),
            stageId: r['stage_id'] as int,
            stageName: r['stage_name'] as String,
            stagePosition: r['stage_position'] as int,
            cutId: r['cut_id'] as int?,
            cutNumber: cut(r['cut_number'], r['scene']),
            scene: r['scene'] as String?,
            note: r['note'] as String?,
            lengthMs: r['length_ms'] as int?,
            itemId: r['item_id'] as int?,
            itemLabel: r['item_label'] as String?,
            partId: r['part_id'] as int?,
            partLabel: r['part_label'] as String?,
            plannedCutCount: r['planned_cut_count'] as int?,
            receivedAt: utcOrNull(r['received_at']),
            ownDueAt: utcOrNull(r['own_due']),
            partDueAt: utcOrNull(r['part_due']),
            ownPlanStartAt: _firstStart(ownPlans),
            ownPlanEndAt: _lastEnd(ownPlans),
            partPlanStartAt: _firstStart(cardPlans),
            partPlanEndAt: _lastEnd(cardPlans),
            ownPlans: ownPlans,
            cardPlans: cardPlans,
            ownKickoffAt: utcOrNull(r['own_kickoff']),
            sharedHeadCutId: r['shared_head'] as int?,
            sharedLabel: labels[r['shared_head']],
            partKickoffAt: utcOrNull(r['part_kickoff']),
            worked: Duration(milliseconds: r['worked_ms'] as int),
            ownDueRevisions: r['own_revs'] as int,
            partDueRevisions: r['part_revs'] as int,
            ownFirstDueAt: utcOrNull(r['own_first']),
            partFirstDueAt: utcOrNull(r['part_first']),
            ownWaitState: r['wait_state'] as int?,
            ownWaitReason: r['wait_reason'] as String?,
            ownWaitUntil: utcOrNull(r['wait_until']),
            partWaiting: r['part_waiting'] == 1,
            partWaitReason: r['part_wait_reason'] as String?,
            partWaitUntil: utcOrNull(r['part_wait_until']),
            handedOffAt: utcOrNull(r['handed_off_at']),
            handedIn: _handedIn(r['submitted_at'], r['takes_in']),
            handedOffNote: r['handed_off_note'] as String?,
            archived: r['archived'] == 1,
          ),
    ];
  }

  /// Schedule units — part × stage, part-less cuts of an episode × stage,
  /// or the items of an episode × stage — with progress, status and time,
  /// sorted by deadline (none last). Two queries in all, whatever the row
  /// count: the settings read and [taskRows].
  /// Finished units are left out unless [includeDone].
  List<PartGroup> partGroups({
    int? workId,
    bool includeDone = false,
    bool includeHandedOff = false,
    bool includeArchived = false,
  }) => groupRows(
    taskRows(
      workId: workId,
      includeDone: includeDone,
      includeHandedOff: includeHandedOff,
      includeArchived: includeArchived,
    ),
    manualOrder: {
      for (final r in db.select('SELECT group_key, position FROM group_order;'))
        r['group_key'] as String: r['position'] as int,
    },
  );

  /// The other tasks the timer can move to from [taskId]: the live tasks
  /// of the same episode, in display order (each row carries its part).
  List<TaskRow> tasksBeside(int taskId) {
    final rows = taskRows(includeDone: true);
    final me = rows.where((t) => t.id == taskId).firstOrNull;
    if (me == null) return const [];
    return [
      for (final t in rows)
        if (t.episodeId == me.episodeId && t.id != taskId) t,
    ];
  }

  /// Open cuts in hand and on hold, over every live unit — the 「보유」
  /// figure and what waits beside it.
  ({int inHand, int waiting}) holding() => holdingOf(taskRows());

  /// [holding] over [rows] already read.
  @protected
  static ({int inHand, int waiting}) holdingOf(Iterable<TaskRow> rows) {
    var inHand = 0;
    var waiting = 0;
    for (final t in rows) {
      if (!t.status.isOpen) continue;
      if (t.waiting) {
        waiting++;
      } else {
        inHand++;
      }
    }
    return (inHand: inHand, waiting: waiting);
  }

  /// When each take was handed in, take → time: 1 from `submitted_at`,
  /// the rest from `take:ms` pairs joined by commas.
  static Map<int, DateTime> _handedIn(Object? first, Object? takes) => {
    1: ?utcOrNull(first),
    if (takes case final String joined)
      for (final pair in joined.split(','))
        int.parse(pair.split(':').first): utcOf(
          int.parse(pair.split(':').last),
        ),
  };

  static DateTime? _firstStart(List<PlanSpan> spans) =>
      spans.firstOrNull?.start;

  static DateTime? _lastEnd(List<PlanSpan> spans) => spans.fold<DateTime?>(
    null,
    (m, s) => m == null || s.end.isAfter(m) ? s.end : m,
  );
}
