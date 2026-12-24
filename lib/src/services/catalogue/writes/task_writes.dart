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

  /// Creates a task for [stageId] on every live cut of the part that does
  /// not have one yet, and returns the new task ids.
  List<int> addTasksForPart(int partId, int stageId) => transaction(() {
    final cuts = db.select(
      'SELECT c.id FROM cuts c WHERE c.part_id = ? AND c.archived_at IS NULL '
      'AND NOT EXISTS (SELECT 1 FROM tasks t WHERE t.cut_id = c.id '
      'AND t.stage_id = ? AND t.archived_at IS NULL) ORDER BY c.sort_key, c.id;',
      [partId, stageId],
    );
    if (cuts.isEmpty) return const <int>[];
    // One statement for all cuts; then the part's default kickoff once.
    final now = nowMs();
    final insert = db.prepare(
      'INSERT INTO tasks (stage_id, cut_id, received_at) VALUES (?, ?, ?);',
    );
    final ids = <int>[];
    try {
      for (final c in cuts) {
        insert.execute([stageId, c['id'], now]);
        ids.add(db.lastInsertRowId);
      }
    } finally {
      insert.close();
    }
    defaultKickoff(ids.first);
    return ids;
  });

  /// Registers work by stage — the checkboxes on the registration
  /// screen: each of [stageIds] gets a task on every cut of [partId], or
  /// on each of [cutIds] for cuts outside a part. Cut × stage pairs that
  /// already have a task are skipped. Returns the new task ids.
  List<int> addTasksForStages(
    List<int> stageIds, {
    int? partId,
    List<int> cutIds = const [],
  }) => transaction(() {
    final created = <int>[];
    for (final stage in stageIds) {
      if (partId != null) created.addAll(addTasksForPart(partId, stage));
      for (final cut in cutIds) {
        final has = db.select(
          'SELECT 1 FROM tasks WHERE cut_id = ? AND stage_id = ? '
          'AND archived_at IS NULL;',
          [cut, stage],
        );
        if (has.isEmpty) created.add(addTask(stage, cutId: cut));
      }
    }
    return created;
  });

  /// The work's stage ids for a role — the shortcut that ticks the
  /// role's checkboxes. A stage name the work lacks is added at the end
  /// of its list.
  List<int> roleStageIds(int roleId, int workId) => transaction(() {
    final names = [
      for (final r in db.select(
        'SELECT stage_name FROM role_stages WHERE role_id = ? ORDER BY position;',
        [roleId],
      ))
        r['stage_name'] as String,
    ];
    return [
      for (final name in names)
        stages(workId).where((s) => s.name == name).firstOrNull?.id ??
            addStage(workId, name),
    ];
  });

  /// Registers work by role: [roleStageIds] then [addTasksForStages].
  List<int> applyRole(
    int roleId, {
    required int workId,
    int? partId,
    List<int> cutIds = const [],
  }) => transaction(
    () => addTasksForStages(
      roleStageIds(roleId, workId),
      partId: partId,
      cutIds: cutIds,
    ),
  );

  /// A task's memo (유저 2026-11-29: written as items are registered);
  /// blank or null clears it.
  void setTaskNote(int taskId, String? note) => db.execute(
    'UPDATE tasks SET note = ? WHERE id = ?;',
    [textOrNull(note), taskId],
  );
}
