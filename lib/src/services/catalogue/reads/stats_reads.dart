import 'package:meta/meta.dart';

import '../../../models/catalogue.dart';
import '../../../models/stats.dart';
import '../interval_rows.dart';
import '../values.dart';
import 'pace_reads.dart';
import 'task_reads.dart';
import 'timer_reads.dart';

/// The statistics tab: every counted task as a fact, and the figures
/// `computeStats` makes of them.
mixin StatsReads on TaskReads, PaceReads, TimerReads {
  /// The statistics tab for the work days `[from, to)` (local dates),
  /// bucketed by [bucket], narrowed to [clientId] and/or [workId] when
  /// given (timer time on no task then drops out), with [Stats.previous] = the same length just
  /// before and [Stats.stagePaces]. Day start, week start and lane count
  /// come from the settings.
  Stats stats({
    required DateTime from,
    required DateTime to,
    StatsBucket bucket = StatsBucket.week,
    int? clientId,
    int? workId,
  }) {
    from = DateTime(from.year, from.month, from.day);
    to = DateTime(to.year, to.month, to.day);
    final days = to.difference(from).inHours ~/ 24;
    // The facts do not depend on the period: read them once for both.
    final facts = statsFacts(clientId, workId);
    final filtered = clientId != null || workId != null;
    final current = statsOf(facts, from, to, bucket, filtered: filtered);
    current.previous = statsOf(
      facts,
      DateTime(from.year, from.month, from.day - days),
      from,
      bucket,
      filtered: filtered,
    );
    current.stagePaces = stagePaces();
    return current;
  }

  /// The statistics drill-down for the work days `[from, to)` (유저
  /// 2026-11-28): client → work → episode → unit → cut, every node with
  /// the figures of a [StatsSlice] (the root's equal [stats]' total), cut
  /// leaves with their task's details. Narrowed like [stats].
  StatsNode statsTree({
    required DateTime from,
    required DateTime to,
    int? clientId,
    int? workId,
  }) => statsOf(
    statsFacts(clientId, workId),
    DateTime(from.year, from.month, from.day),
    DateTime(to.year, to.month, to.day),
    StatsBucket.month,
    filtered: clientId != null || workId != null,
    tree: true,
  ).tree!;

  /// Every task the statistics count (finished and handed-off ones too),
  /// with its client, for [clientId] / [workId] when given.
  @protected
  List<StatsFact> statsFacts(int? clientId, int? workId) {
    final extra = {
      for (final r in db.select('''
SELECT t.id, t.submitted_at, t.submitted_due_at, w.client_id,
       c.name AS client
FROM live_tasks t
JOIN work_stages s ON s.id = t.stage_id
JOIN works w ON w.id = s.work_id
LEFT JOIN clients c ON c.id = w.client_id;'''))
        r['id'] as int: r,
    };
    return [
      for (final t in taskRows(
        workId: workId,
        includeDone: true,
        includeHandedOff: true,
      ))
        if (extra[t.id] case final x?)
          if (clientId == null || x['client_id'] == clientId)
            StatsFact(
              taskId: t.id,
              stageName: t.stageName,
              workId: t.workId,
              workTitle: t.workTitle,
              groupKey: t.groupKey,
              unitKey: t.unitKey,
              episodeId: t.episodeId,
              episodeLabel: t.episodeNumber,
              partId: t.partId,
              partLabel: t.partLabel,
              cutKey: t.cutId != null ? '${t.cutId}' : 's${t.id}',
              cutLabel: t.unitLabel,
              status: t.status,
              clientId: x['client_id'] as int?,
              clientName: x['client'] as String?,
              clientColor: t.clientColor,
              workColor: t.workColor,
              take: t.take,
              submittedAt: utcOrNull(x['submitted_at']),
              dueAt: t.dueAt,
              submittedDueAt: utcOrNull(x['submitted_due_at']),
              firstDueAt: t.firstDueAt,
              dueExtensions: t.dueExtensions,
              handedOffAt: t.handedOffAt,
              planStartAt: t.planStartAt,
              planEndAt: t.planEndAt,
              worked: t.worked,
            ),
    ];
  }

  @protected
  Stats statsOf(
    List<StatsFact> facts,
    DateTime from,
    DateTime to,
    StatsBucket bucket, {
    required bool filtered,
    bool tree = false,
  }) {
    final dayStart = settings.dayStartMinutes;
    final start = workDayStart(from, dayStart);
    final end = workDayStart(to, dayStart);
    final taskIds = {for (final f in facts) f.taskId};
    final intervals = intervalsTouching(
      db,
      start,
      end,
    ).where((i) => !filtered || taskIds.contains(i.taskId)).toList();
    return computeStats(
      facts: facts,
      intervals: intervals,
      from: from,
      to: to,
      now: clock().toUtc(),
      bucket: bucket,
      dayStartMinutes: dayStart,
      weekStart: settings.weekStart,
      lanes: settings.parallelLanes,
      tree: tree,
    );
  }
}
