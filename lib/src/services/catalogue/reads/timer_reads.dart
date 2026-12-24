import '../../../models/work_interval.dart';
import '../catalogue_db.dart';
import '../values.dart';
import '../interval_rows.dart';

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
      'FROM work_intervals WHERE task_id $inJsonIds '
      'GROUP BY task_id;',
      [nowMs(), jsonIds(ids)],
    );
    return {
      for (final r in rows)
        r['task_id'] as int: Duration(milliseconds: r['ms'] as int),
    };
  }

  /// Every timer stretch on [taskId], oldest first (a running one last).
  List<WorkInterval> intervalsOf(int taskId) => intervalsOn(db, taskId);
}
