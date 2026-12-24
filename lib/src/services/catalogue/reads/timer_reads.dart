import '../../../models/catalogue.dart';
import '../../../models/work_interval.dart';
import '../catalogue_db.dart';
import '../interval_rows.dart';
import '../values.dart';

/// The work timer's record: what runs, and the time per task and day.
/// (`WorkTimerStore` writes it.)
mixin TimerReads on CatalogueDb {
  /// The running timer, if any.
  WorkInterval? runningTimer() => runningInterval(db);

  /// The task the timer was last pointed at (유저 2026-11-28: the same cut
  /// after a relaunch, kept in the document), or null when none was, or
  /// it has since gone — deleted, handed off, or submitted.
  int? timerTarget() {
    final id = settings.timerTargetId;
    if (id == null) return null;
    final live = db.select(
      'SELECT 1 FROM live_tasks WHERE id = ? AND handed_off_at IS NULL '
      "AND status <> 'submitted';",
      [id],
    );
    return live.isEmpty ? null : id;
  }

  /// All timer time on each of [taskIds] as of now, a running timer
  /// included. Tasks with no time are absent.
  Map<int, Duration> workedOn(Iterable<int> taskIds) {
    final ids = taskIds.toSet();
    if (ids.isEmpty) return const {};
    final rows = db.select(
      'SELECT task_id, SUM(MAX(COALESCE(stopped_at, ?) - started_at, 0)) AS ms '
      'FROM work_intervals WHERE task_id IN (${List.filled(ids.length, '?').join(',')}) '
      'GROUP BY task_id;',
      [nowMs(), ...ids],
    );
    return {
      for (final r in rows)
        r['task_id'] as int: Duration(milliseconds: r['ms'] as int),
    };
  }

  /// Every timer stretch on [taskId], oldest first (a running one last).
  List<WorkInterval> intervalsOf(int taskId) => intervalsOn(db, taskId);

  /// Timer time per working day for the week holding [weekOf] (today when
  /// null), starting on the week-start setting, days cut at the day-start
  /// setting. A running timer counts up to now.
  List<({DateTime day, Duration worked})> weekHours({DateTime? weekOf}) {
    final now = clock();
    final dayStart = settings.dayStartMinutes;
    final anchor = dayRange(weekOf ?? now, dayStart).start;
    final back = (anchor.weekday - settings.weekStart) % 7;
    final first = DateTime(anchor.year, anchor.month, anchor.day - back);
    final days = [
      for (var i = 0; i < 7; i++)
        DateTime(first.year, first.month, first.day + i),
    ];
    DateTime startOf(DateTime d) => workDayStart(d, dayStart);
    final from = startOf(days.first);
    final to = startOf(
      DateTime(days.last.year, days.last.month, days.last.day + 1),
    );
    final spans = intervalsTouching(db, from, to);
    return [
      for (final d in days)
        (
          day: d,
          worked: totalElapsed(
            spans,
            now.toUtc(),
            from: startOf(d).toUtc(),
            to: startOf(DateTime(d.year, d.month, d.day + 1)).toUtc(),
          ),
        ),
    ];
  }

  /// The timer stretches of the working day holding [day] (today when
  /// null), clipped to it, oldest first, with the work they were on.
  List<({DateTime start, DateTime end, bool running, int? workId, int? taskId})>
  dayIntervals({DateTime? day}) {
    final now = clock().toUtc();
    final range = dayRange(day ?? clock(), settings.dayStartMinutes);
    final from = range.start.toUtc();
    final to = range.end.toUtc();
    final rows = db.select(
      '''
SELECT i.started_at, i.stopped_at, i.task_id, s.work_id
FROM work_intervals i
LEFT JOIN tasks t ON t.id = i.task_id
LEFT JOIN work_stages s ON s.id = t.stage_id
WHERE i.started_at < ? AND (i.stopped_at IS NULL OR i.stopped_at > ?)
ORDER BY i.started_at;''',
      [msOf(to), msOf(from)],
    );
    return [
      for (final r in rows)
        if (clipSpan(
              utcOf(r['started_at'] as int),
              r['stopped_at'] == null ? now : utcOf(r['stopped_at'] as int),
              from,
              to,
            )
            case (final s, final e))
          (
            start: s,
            end: e,
            running: r['stopped_at'] == null,
            workId: r['work_id'] as int?,
            taskId: r['task_id'] as int?,
          ),
    ];
  }
}
