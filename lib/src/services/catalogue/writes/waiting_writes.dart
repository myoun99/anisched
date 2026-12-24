import '../values.dart';
import 'transactions.dart';

/// Work not moving in the user's hands: on hold (대기), or handed to
/// someone else (빠짐).
mixin WaitingWrites on Transactions {
  /// Puts a part × stage on hold ([waiting]) or takes it off; [reason]
  /// and [until] (expected) are optional. Cuts with their own setting keep
  /// it (see [setTaskWaiting], [followPartWaiting]).
  void setPartWaiting(
    int partId,
    int stageId, {
    required bool waiting,
    String? reason,
    DateTime? until,
  }) {
    if (!waiting) {
      db.execute(
        'DELETE FROM part_stage_waits WHERE part_id = ? AND stage_id = ?;',
        [partId, stageId],
      );
      return;
    }
    db.execute(
      'INSERT INTO part_stage_waits (part_id, stage_id, reason, until_at, '
      'since_at) VALUES (?, ?, ?, ?, ?) ON CONFLICT (part_id, stage_id) '
      'DO UPDATE SET reason = excluded.reason, until_at = excluded.until_at;',
      [partId, stageId, textOrNull(reason), msOrNull(until), nowMs()],
    );
  }

  /// One task's own waiting setting, overriding its part × stage.
  void setTaskWaiting(
    int taskId, {
    required bool waiting,
    String? reason,
    DateTime? until,
  }) =>
      setWaitingMany([taskId], waiting: waiting, reason: reason, until: until);

  /// [setTaskWaiting] for many tasks in one transaction.
  void setWaitingMany(
    Iterable<int> taskIds, {
    required bool waiting,
    String? reason,
    DateTime? until,
  }) => transaction(() {
    final now = nowMs();
    final stmt = db.prepare(
      'UPDATE tasks SET wait_state = ?, wait_reason = ?, wait_until = ?, '
      'wait_since = CASE WHEN ? = 1 THEN COALESCE(wait_since, ?) END '
      'WHERE id = ?;',
    );
    try {
      for (final id in taskIds) {
        final state = waiting ? 1 : 0;
        final why = waiting ? textOrNull(reason) : null;
        final expected = waiting ? msOrNull(until) : null;
        stmt.execute([state, why, expected, state, now, id]);
      }
    } finally {
      stmt.close();
    }
  });

  /// Drops the tasks' own waiting setting: they follow their part × stage.
  void followPartWaiting(Iterable<int> taskIds) => transaction(() {
    for (final id in taskIds) {
      db.execute(
        'UPDATE tasks SET wait_state = NULL, wait_reason = NULL, '
        'wait_until = NULL, wait_since = NULL WHERE id = ?;',
        [id],
      );
    }
  });

  /// Takes [taskIds] off the user's hands — someone else does them now.
  /// They leave the lists, the cuts in hand, the pace and the calendar;
  /// their timer time stays in the statistics. [note] is optional.
  void handOff(Iterable<int> taskIds, {String? note}) => transaction(() {
    final now = nowMs();
    for (final id in taskIds) {
      db.execute(
        'UPDATE tasks SET handed_off_at = COALESCE(handed_off_at, ?), '
        'handed_off_note = ? WHERE id = ?;',
        [now, textOrNull(note), id],
      );
    }
  });

  /// [handOff] for every live task of a part × stage. Answers their ids.
  List<int> handOffPart(int partId, int stageId, {String? note}) =>
      transaction(() {
        final ids = [
          for (final r in db.select(
            'SELECT t.id FROM live_tasks t JOIN cuts c ON c.id = t.cut_id '
            'WHERE c.part_id = ? AND t.stage_id = ?;',
            [partId, stageId],
          ))
            r['id'] as int,
        ];
        handOff(ids, note: note);
        return ids;
      });

  /// Brings handed-off tasks back.
  void undoHandOff(Iterable<int> taskIds) => transaction(() {
    for (final id in taskIds) {
      db.execute(
        'UPDATE tasks SET handed_off_at = NULL, handed_off_note = NULL '
        'WHERE id = ?;',
        [id],
      );
    }
  });
}
