import 'package:sqlite3/common.dart';

import '../../models/work_interval.dart';
import 'values.dart';

/// The columns [intervalFrom] reads.
const intervalColumns = 'id, started_at, stopped_at, task_id';

/// A timer stretch from its row; one still running has no stop.
WorkInterval intervalFrom(Row r) => WorkInterval(
  id: r['id'] as int,
  start: utcOf(r['started_at'] as int),
  stop: utcOrNull(r['stopped_at']),
  taskId: r['task_id'] as int?,
);

/// The timer stretches that touch `[from, to)`, whole, oldest first, a
/// running one included.
List<WorkInterval> intervalsTouching(
  CommonDatabase db,
  DateTime from,
  DateTime to,
) => [
  for (final r in db.select(
    'SELECT $intervalColumns FROM work_intervals '
    'WHERE started_at < ? AND (stopped_at IS NULL OR stopped_at > ?) '
    'ORDER BY started_at;',
    [msOf(to), msOf(from)],
  ))
    intervalFrom(r),
];

/// The running stretch, or null.
WorkInterval? runningInterval(CommonDatabase db) {
  final rows = db.select(
    'SELECT $intervalColumns FROM work_intervals '
    'WHERE stopped_at IS NULL ORDER BY started_at DESC LIMIT 1;',
  );
  return rows.isEmpty ? null : intervalFrom(rows.first);
}

/// Every stretch on [taskId], oldest first (a running one last).
List<WorkInterval> intervalsOn(CommonDatabase db, int taskId) => [
  for (final r in db.select(
    'SELECT $intervalColumns FROM work_intervals '
    'WHERE task_id = ? ORDER BY started_at, id;',
    [taskId],
  ))
    intervalFrom(r),
];

/// [start]..[end] cut to `[from, to)`; null when nothing is left.
(DateTime, DateTime)? clipSpan(
  DateTime start,
  DateTime end,
  DateTime from,
  DateTime to,
) {
  final a = start.isAfter(from) ? start : from;
  final b = end.isBefore(to) ? end : to;
  return b.isAfter(a) ? (a, b) : null;
}
