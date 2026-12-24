import 'package:meta/meta.dart';

import '../../../models/catalogue.dart';
import '../../../models/progress.dart';
import '../reads/due_reads.dart';
import '../values.dart';
import 'place_writes.dart';

/// The production schedule: kickoffs and deadlines, a part × stage's and
/// a cut's own, with every revision of a deadline (1st, 2nd …).
mixin ScheduleWrites on PlaceWrites, DueReads {
  /// Sets the part's deadline for a stage; its cut tasks follow it unless
  /// they carry their own.
  ///
  /// Corrects the deadline in force (its last revision; the first when
  /// there is none). A new revision — an extension — is [extendDue].
  void setPartDue(int partId, int stageId, DateTime dueAt) =>
      transaction(() => _setCurrentDue(DueTarget.part(partId, stageId), dueAt));

  /// Removes the part's deadline for a stage, every revision; its cuts
  /// keep their own.
  void clearPartDue(int partId, int stageId) => transaction(() {
    holdBeforeDates(worksOfStage, [stageId]);
    _deleteRevisions(DueTarget.part(partId, stageId));
    db.execute(
      'DELETE FROM part_stage_dues WHERE part_id = ? AND stage_id = ?;',
      [partId, stageId],
    );
  });

  /// Sets or clears one task's own production deadline (a cut's override
  /// of its part's).
  ///
  /// Like [setPartDue]: corrects the revision in force; null removes the
  /// task's own deadline, every revision.
  void setTaskDue(int taskId, DateTime? dueAt) => transaction(() {
    holdBeforeDates(worksOfTask, [taskId]);
    final target = DueTarget.task(taskId);
    if (dueAt == null) {
      _deleteRevisions(target);
      _syncDue(target);
    } else {
      _setCurrentDue(target, dueAt);
    }
  });

  /// A new revision of [target]'s deadline (the deadline was extended);
  /// it becomes the deadline in force. Answers its number.
  int extendDue(DueTarget target, DateTime dueAt) => transaction(() {
    holdBeforeDue(target);
    final (where, args) = dueWhere(target);
    final next =
        db
                .select(
                  'SELECT COALESCE(MAX(revision), 0) + 1 AS n '
                  'FROM due_revisions WHERE $where;',
                  args,
                )
                .first['n']
            as int;
    db.execute(
      'INSERT INTO due_revisions (part_id, stage_id, task_id, revision, '
      'due_at, created_at) VALUES (?, ?, ?, ?, ?, ?);',
      [
        target.partId,
        target.stageId,
        target.taskId,
        next,
        msOf(dueAt),
        nowMs(),
      ],
    );
    _syncDue(target);
    return next;
  });

  /// Corrects revision [revision] (e.g. the 1st deadline itself). Throws
  /// [StateError] when there is no such revision.
  void editDueRevision(DueTarget target, int revision, DateTime dueAt) =>
      transaction(() {
        holdBeforeDue(target);
        final (where, args) = dueWhere(target);
        db.execute(
          'UPDATE due_revisions SET due_at = ? WHERE $where AND revision = ?;',
          [msOf(dueAt), ...args, revision],
        );
        if (db.updatedRows == 0) {
          throw StateError('No revision $revision of this deadline.');
        }
        _syncDue(target);
      });

  /// Drops revision [revision]; later ones move down a number. Removing
  /// the only one removes the deadline.
  void removeDueRevision(DueTarget target, int revision) => transaction(() {
    holdBeforeDue(target);
    final (where, args) = dueWhere(target);
    db.execute('DELETE FROM due_revisions WHERE $where AND revision = ?;', [
      ...args,
      revision,
    ]);
    if (db.updatedRows == 0) {
      throw StateError('No revision $revision of this deadline.');
    }
    final later = [
      for (final r in db.select(
        'SELECT revision FROM due_revisions WHERE $where AND revision > ? '
        'ORDER BY revision;',
        [...args, revision],
      ))
        r['revision'] as int,
    ];
    for (final n in later) {
      db.execute(
        'UPDATE due_revisions SET revision = ? WHERE $where AND revision = ?;',
        [n - 1, ...args, n],
      );
    }
    _syncDue(target);
  });

  /// Sets the deadline in force: corrects the last revision, or makes the
  /// first when there is none.
  void _setCurrentDue(DueTarget target, DateTime dueAt) {
    final (where, args) = dueWhere(target);
    final last =
        db
                .select(
                  'SELECT MAX(revision) AS n FROM due_revisions WHERE $where;',
                  args,
                )
                .first['n']
            as int?;
    if (last == null) {
      extendDue(target, dueAt);
    } else {
      editDueRevision(target, last, dueAt);
    }
  }

  void _deleteRevisions(DueTarget target) {
    final (where, args) = dueWhere(target);
    db.execute('DELETE FROM due_revisions WHERE $where;', args);
  }

  /// Copies the last revision into the current-deadline column readers use.
  void _syncDue(DueTarget target) {
    final (where, args) = dueWhere(target);
    final rows = db.select(
      'SELECT due_at FROM due_revisions WHERE $where '
      'ORDER BY revision DESC LIMIT 1;',
      args,
    );
    final due = rows.isEmpty ? null : rows.first['due_at'] as int;
    if (target.taskId != null) {
      db.execute('UPDATE tasks SET due_at = ? WHERE id = ?;', [
        due,
        target.taskId,
      ]);
    } else if (due == null) {
      db.execute(
        'DELETE FROM part_stage_dues WHERE part_id = ? AND stage_id = ?;',
        [target.partId, target.stageId],
      );
    } else {
      db.execute(
        'INSERT INTO part_stage_dues (part_id, stage_id, due_at) '
        'VALUES (?, ?, ?) ON CONFLICT (part_id, stage_id) '
        'DO UPDATE SET due_at = excluded.due_at;',
        [target.partId, target.stageId, due],
      );
    }
  }

  /// Sets or clears (null) when production work began for a part × stage.
  void setPartKickoff(
    int partId,
    int stageId,
    DateTime? kickoffAt,
  ) => transaction(() {
    holdBeforeDates(worksOfStage, [stageId]);
    if (kickoffAt == null) {
      db.execute(
        'DELETE FROM part_stage_kickoffs WHERE part_id = ? AND stage_id = ?;',
        [partId, stageId],
      );
      return;
    }
    db.execute(
      'INSERT INTO part_stage_kickoffs (part_id, stage_id, kickoff_at) '
      'VALUES (?, ?, ?) ON CONFLICT (part_id, stage_id) '
      'DO UPDATE SET kickoff_at = excluded.kickoff_at;',
      [partId, stageId, msOrNull(kickoffAt)],
    );
  });

  /// Sets or clears one task's own kickoff (a cut's override).
  void setTaskKickoff(int taskId, DateTime? kickoffAt) => transaction(() {
    holdBeforeDates(worksOfTask, [taskId]);
    db.execute('UPDATE tasks SET kickoff_at = ? WHERE id = ?;', [
      msOrNull(kickoffAt),
      taskId,
    ]);
  });

  /// Writes a part × stage's production schedule — kickoff and deadline —
  /// in one transaction, as a timeline bar dropped after a drag. A null
  /// clears that end.
  void setPartSchedule(
    int partId,
    int stageId, {
    required DateTime? kickoffAt,
    required DateTime? dueAt,
  }) => transaction(() {
    if (kickoffAt != null && dueAt != null && dueAt.isBefore(kickoffAt)) {
      throw ArgumentError('A deadline cannot come before the kickoff.');
    }
    setPartKickoff(partId, stageId, kickoffAt);
    if (dueAt == null) {
      clearPartDue(partId, stageId);
    } else {
      setPartDue(partId, stageId, dueAt);
    }
  });

  /// A new task's production kickoff defaults to the day it was entered:
  /// on its part × stage when the cut is in a part (unless the part
  /// already has one), else on the task itself.
  @protected
  void defaultKickoff(int taskId) {
    final day = dayRange(clock(), settings.dayStartMinutes).start;
    final at = msOf(DateTime(day.year, day.month, day.day));
    db
      ..execute(
        '''
INSERT OR IGNORE INTO part_stage_kickoffs (part_id, stage_id, kickoff_at)
SELECT c.part_id, t.stage_id, ? FROM tasks t JOIN cuts c ON c.id = t.cut_id
WHERE t.id = ? AND c.part_id IS NOT NULL;''',
        [at, taskId],
      )
      ..execute(
        '''
UPDATE tasks SET kickoff_at = ? WHERE id = ? AND kickoff_at IS NULL
  AND NOT EXISTS (SELECT 1 FROM cuts c WHERE c.id = tasks.cut_id
                  AND c.part_id IS NOT NULL);''',
        [at, taskId],
      );
  }
}
