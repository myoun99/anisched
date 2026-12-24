import '../values.dart';
import 'schedule_writes.dart';
import 'stage_writes.dart';

/// Work registered: tasks made for cuts and items, one by one, by part,
/// by stage and by role.
mixin TaskWrites on ScheduleWrites, StageWrites {
  /// Adds a task for one stage of a cut or an item (exactly one).
  int addTask(int stageId, {int? cutId, int? itemId, DateTime? dueAt}) {
    db.execute(
      'INSERT INTO tasks (stage_id, cut_id, item_id, received_at, due_at) '
      'VALUES (?, ?, ?, ?, ?);',
      [stageId, cutId, itemId, nowMs(), msOrNull(dueAt)],
    );
    final id = db.lastInsertRowId;
    if (dueAt != null) {
      db.execute(
        'INSERT INTO due_revisions (task_id, revision, due_at, created_at) '
        'VALUES (?, 1, ?, ?);',
        [id, msOf(dueAt), nowMs()],
      );
    }
    defaultKickoff(id);
    return id;
  }

  /// A task's memo (유저 2026-11-29: written as items are registered);
  /// blank or null clears it.
  void setTaskNote(int taskId, String? note) => db.execute(
    'UPDATE tasks SET note = ? WHERE id = ?;',
    [textOrNull(note), taskId],
  );
}
