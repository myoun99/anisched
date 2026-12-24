import '../../../models/catalogue.dart';
import '../values.dart';
import 'transactions.dart';

/// How a task goes: its status, when it was handed in, its retakes. A
/// shared (겸용) cut moves whole (유저 2026-11-28).
mixin StatusWrites on Transactions {
  /// Sets [status]. `submitted_at` is when the cut was FIRST handed in —
  /// finished and counted once by pace, totals and statistics
  /// (2026-11-28 유저: 완료와 제출 합침); handing in a retake stamps that
  /// take's row instead.
  ///
  /// A shared (겸용) cut is one cut in progress (유저 2026-11-28): the
  /// status goes to the same stage's task of every live cut in its group.
  void setStatus(int taskId, TaskStatus status) => transaction(() {
    _sharedSiblings(taskId).forEach((id) => _setOneStatus(id, status));
    _setOneStatus(taskId, status);
  });

  /// Moves every task in [taskIds] to [status] in one transaction, with
  /// the same timestamps a single [setStatus] would set.
  void setStatusMany(Iterable<int> taskIds, TaskStatus status) =>
      transaction(() {
        for (final id in taskIds) {
          setStatus(id, status);
        }
      });

  void _setOneStatus(int taskId, TaskStatus status) {
    final now = nowMs();
    final submitted = status == TaskStatus.submitted ? 1 : 0;
    transaction(() {
      if (submitted == 1) {
        // Out of hand: a timer running on it pauses.
        db.execute(
          'UPDATE work_intervals SET stopped_at = MAX(?, started_at) '
          'WHERE stopped_at IS NULL AND task_id = ?;',
          [now, taskId],
        );
        db.execute(
          '''
UPDATE retakes SET submitted_at = ?
WHERE task_id = ? AND submitted_at IS NULL
  AND take = (SELECT MAX(take) FROM retakes WHERE task_id = ?);''',
          [now, taskId, taskId],
        );
      }
      if (submitted == 1) {
        db.execute(
          '''
UPDATE tasks SET submitted_due_at =
  (SELECT due_at FROM task_dues WHERE task_id = tasks.id)
WHERE id = ? AND submitted_at IS NULL;''',
          [taskId],
        );
      }
      db.execute(
        'UPDATE tasks SET status = ?, '
        'submitted_at = CASE WHEN ? THEN COALESCE(submitted_at, ?) '
        'ELSE submitted_at END '
        'WHERE id = ?;',
        [status.dbName, submitted, now, taskId],
      );
    });
  }

  /// Corrects when [taskId] was handed in (유저 2026-12-13): [take] 1
  /// the first hand-in (`submitted_at`, what pace and statistics count),
  /// n retake n's. Moved to the working day [day], its time of day kept
  /// ([movedToWorkDay]). A shared (겸용) cut moves whole, as [setStatus]
  /// does; a take not handed in is left alone.
  void setHandedInDay(int taskId, DateTime day, {int take = 1}) =>
      transaction(() {
        for (final id in [taskId, ..._sharedSiblings(taskId)]) {
          _setOneHandedIn(id, day, take);
        }
      });

  void _setOneHandedIn(int taskId, DateTime day, int take) {
    final (table, where, args) = take == 1
        ? ('tasks', 'id = ?', [taskId])
        : ('retakes', 'task_id = ? AND take = ?', [taskId, take]);
    final rows = db.select(
      'SELECT submitted_at FROM $table WHERE $where;',
      args,
    );
    final was = rows.isEmpty ? null : utcOrNull(rows.first['submitted_at']);
    if (was == null) return;
    final at = movedToWorkDay(was, day, settings.dayStartMinutes);
    db.execute('UPDATE $table SET submitted_at = ? WHERE $where;', [
      msOf(at),
      ...args,
    ]);
  }

  /// Records the next take (2, 3, …) and moves the task to retake.
  ///
  /// A shared (겸용) cut is retaken whole (유저 2026-11-28): every live cut
  /// of its group gets the stage's next take too.
  int requestRetake(int taskId, {DateTime? dueAt}) => transaction(() {
    for (final other in _sharedSiblings(taskId)) {
      _retakeOne(other, dueAt);
    }
    return _retakeOne(taskId, dueAt);
  });

  int _retakeOne(int taskId, DateTime? dueAt) {
    final take =
        db.select(
              'SELECT COALESCE(MAX(take), 1) + 1 AS t FROM retakes '
              'WHERE task_id = ?;',
              [taskId],
            ).first['t']
            as int;
    db
      ..execute(
        'INSERT INTO retakes (task_id, take, received_at, due_at) '
        'VALUES (?, ?, ?, ?);',
        [taskId, take, nowMs(), msOrNull(dueAt)],
      )
      ..execute("UPDATE tasks SET status = 'retake' WHERE id = ?;", [taskId]);
    return take;
  }

  /// The same stage's live tasks on the other live cuts of [taskId]'s
  /// shared (겸용) group; empty for a cut in no group.
  List<int> _sharedSiblings(int taskId) => [
    for (final r in db.select(
      '''
SELECT t2.id FROM tasks t JOIN cuts c ON c.id = t.cut_id
-- live_tasks leaves out the tasks of archived cuts.
JOIN cuts c2
  ON COALESCE(c2.shared_with, c2.id) = COALESCE(c.shared_with, c.id)
JOIN live_tasks t2 ON t2.cut_id = c2.id AND t2.stage_id = t.stage_id
WHERE t.id = ?1 AND t2.id <> ?1;''',
      [taskId],
    ))
      r['id'] as int,
  ];
}
